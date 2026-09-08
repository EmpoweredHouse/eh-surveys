defmodule EhSurveys.Canonical.V1 do
  @moduledoc """
  The `canon-v1` byte encoding: one spelling per value, so a digest means
  something.

  This module implements `spec/canon-v1.md`, which is frozen. The conformance
  corpus in `spec/vectors/` is the arbiter, not this code: if the two disagree,
  the implementation is wrong until an ADR proves otherwise.

  ## Two entry points, and why

  `encode/1` encodes a value — §3 scalars and §4 containers.
  `encode_payload/1` additionally enforces §6, the fifteen-member payload
  shape, and is the only way to produce the bytes of a record.

  `encode/1` **refuses** an object carrying a `canon` member and points at
  `encode_payload/1`. That is deliberate: the difference between the two is
  every validation in §6, and the failure mode of a single lenient entry point
  is a payload that encodes cleanly while violating the biconditional in §6.4.2
  — bytes that verify against their own digest and misstate what was asked.

  ## Both functions raise

  §2.4: every rejection in the specification is a hard error, never a warning
  and never a coercion. `EhSurveys.Canonical.Error` names the clause.

  ## Iodata, flattened once

  Encoding runs over nested structure on every completion, so it builds iodata
  and never intermediate binaries. Flatten once, at the edge:
  `value |> encode() |> IO.iodata_to_binary()`.

  ## The three places a platform library would have been wrong

  Each is a clause that exists because a runtime got it wrong, and each is
  implemented the long way here.

  **Integers render their own digits** (§3.2.4 and its note). A default
  number-to-string function emits `1e+21` in at least one major runtime, and
  exponential notation is not a valid encoding of any value. Elixir's would not,
  but "the platform happens to be fine" is not what the clause asks for.

  **Decimals go through an exact rational, never a float multiplication**
  (§3.3.2 through §3.3.5). A float is exactly `mantissa × 2^exponent`, and the
  IEEE bits give both, so `|x| × 10⁴` is computed as an exact fraction and
  rounded half away from zero with integer division. `abs(x) * 10_000` would
  have been wrong in both directions: it overflows for a large input, and for
  `0.00005` it lands on the wrong side of the half that §3.3.4 exists to pin
  down.

  **A `select_many` answer is sorted here** (§6.4.1), not merely checked. The
  vector for that clause hands the encoder an unsorted array and expects sorted
  bytes, because selection order carries no meaning and two encodings of one
  answer would otherwise digest differently. `ranking` is never sorted: its
  order *is* the answer, and the pair is normative.

  **Object keys sort by UTF-8 bytes** (§4.1.3), which is what comparing Elixir
  binaries does. §4.1.4 names the hazard this avoids: a UTF-16 code-unit sort
  disagrees for any key above U+FFFF, and one major runtime sorts that way by
  default.
  """

  import Bitwise

  alias EhSurveys.Canonical.Error
  alias EhSurveys.Key

  @canon "canon-v1"

  @max_magnitude 9_007_199_254_740_991

  @scale 10_000

  @members ~w(answers assurance canon channel device_ref flow identity_method
              ink operator_ref path questions signer_role subject_ref
              submitted_at template)

  @question_members ~w(gate hint label options type)

  @ink_members ~w(h strokes w)

  @path_members ~w(edge outcome question)

  @assurance_levels ~w(plain sealed signed timestamped qualified)

  @gates ~w(optional required blocking)

  @outcomes ~w(answered skipped refused presented)

  @silent_types ~w(statement signature)

  @escapes %{
    ?" => ~S(\"),
    ?\\ => ~S(\\),
    ?\b => ~S(\b),
    ?\t => ~S(\t),
    ?\n => ~S(\n),
    ?\f => ~S(\f),
    ?\r => ~S(\r)
  }

  @doc """
  The version this module implements, as it appears in a payload's `canon`
  member (§6.3).

  ## Examples

      iex> EhSurveys.Canonical.V1.canon_version()
      "canon-v1"

  """
  @spec canon_version() :: String.t()
  def canon_version, do: @canon

  @doc """
  The largest magnitude any number may have: 2⁵³−1, per §3.2.5.

  ## Examples

      iex> EhSurveys.Canonical.V1.max_magnitude()
      9_007_199_254_740_991

  """
  @spec max_magnitude() :: pos_integer()
  def max_magnitude, do: @max_magnitude

  @doc """
  The scale every decimal is carried at: 4, per §3.3.1.

  ## Examples

      iex> EhSurveys.Canonical.V1.scale()
      10_000

  """
  @spec scale() :: pos_integer()
  def scale, do: @scale

  @doc """
  Encodes a value as iodata, per §3 and §4.

  Raises `EhSurveys.Canonical.Error` on anything the specification refuses.

  ## Examples

      iex> EhSurveys.Canonical.V1.encode(0.42) |> IO.iodata_to_binary()
      "0.42"

      iex> EhSurveys.Canonical.V1.encode(%{"b" => 1, "a" => [true, nil]})
      ...> |> IO.iodata_to_binary()
      ~S({"a":[true,null],"b":1})

      iex> EhSurveys.Canonical.V1.encode(-0.00005) |> IO.iodata_to_binary()
      "-0.0001"

  """
  @spec encode(term()) :: iodata()
  def encode(value)

  def encode(%{} = object) when not is_struct(object) do
    if Map.has_key?(object, "canon") do
      Error.raise!(
        "6.1",
        "this object carries a `canon` member, so it is a payload: " <>
          "encode_payload/1 enforces §6, and encode/1 does not"
      )
    end

    encode_object(object)
  end

  def encode(value), do: encode_value(value)

  @doc """
  Encodes a payload as iodata, enforcing §6 first.

  The fifteen members are total (§6.1.1): every one is always present, and an
  unset value is explicitly `null` rather than absent. A missing member, an
  extra member, a key outside §5.1, an answer that is not on the path with
  outcome `answered` (§6.4.2), a key appearing twice on the path (§6.6.5), an
  ink coordinate outside 0 to 1 (§6.7.1) and a timestamp that is not exactly
  `YYYY-MM-DDTHH:MM:SS.sssZ` (§6.8) are each rejected.

  ## Examples

      iex> payload = %{
      ...>   "answers" => %{"allergy" => true},
      ...>   "assurance" => "sealed",
      ...>   "canon" => "canon-v1",
      ...>   "channel" => "kiosk",
      ...>   "device_ref" => nil,
      ...>   "flow" => "flow-v1",
      ...>   "identity_method" => "session",
      ...>   "ink" => %{},
      ...>   "operator_ref" => nil,
      ...>   "path" => [%{"edge" => 0, "outcome" => "answered", "question" => "allergy"}],
      ...>   "questions" => %{
      ...>     "allergy" => %{"gate" => "required", "hint" => nil,
      ...>       "label" => "Any drug allergies?", "options" => nil, "type" => "boolean"}
      ...>   },
      ...>   "signer_role" => nil,
      ...>   "subject_ref" => nil,
      ...>   "submitted_at" => "2026-09-07T11:02:04.318Z",
      ...>   "template" => %{"slug" => "intake", "version" => 3}
      ...> }
      iex> EhSurveys.Canonical.V1.encode_payload(payload)
      ...> |> IO.iodata_to_binary()
      ...> |> String.starts_with?(~S({"answers":{"allergy":true},"assurance":"sealed"))
      true

  """
  @spec encode_payload(map()) :: iolist()
  def encode_payload(payload) when is_map(payload) and not is_struct(payload) do
    payload
    |> validate_payload()
    |> encode_object()
  end

  def encode_payload(_other) do
    Error.raise!("6.1", "a payload is a single object")
  end

  # --- §6, the payload shape -------------------------------------------------

  defp validate_payload(payload) do
    keys = Map.keys(payload)

    case {@members -- keys, keys -- @members} do
      {[], []} ->
        :ok

      {missing, []} ->
        Error.raise!("6.1.1", "the payload is missing #{inspect(missing)}; absence is not null")

      {[], unexpected} ->
        Error.raise!("4.1.6", "the payload carries unspecified member(s) #{inspect(unexpected)}")

      {missing, unexpected} ->
        # Both halves, because the likeliest cause of both at once is a renamed
        # member, and the missing half is the one that says what to do.
        Error.raise!(
          "4.1.6",
          "the payload carries unspecified member(s) #{inspect(unexpected)} " <>
            "and is missing #{inspect(missing)} — a renamed member?"
        )
    end

    questions = fetch_object(payload, "questions", "6.5")
    path = fetch_list(payload, "path", "6.6")
    answers = fetch_object(payload, "answers", "6.4")
    ink = fetch_object(payload, "ink", "6.7")

    validate_version(payload)
    validate_enum(payload, "assurance", @assurance_levels, "6.2")
    validate_string(payload, "channel", "6.2.1")
    validate_string(payload, "identity_method", "6.1")
    validate_nullable_string(payload, "signer_role", "6.1")
    validate_nullable_string(payload, "subject_ref", "6.1")
    validate_nullable_string(payload, "operator_ref", "6.1")
    validate_nullable_string(payload, "device_ref", "6.1")
    validate_submitted_at(payload)
    validate_template(payload)
    validate_questions(questions)
    steps = validate_path(path, questions)
    validate_answers(answers, steps, questions)
    validate_ink(ink, steps, questions)

    %{payload | "answers" => canonicalise_answers(answers, questions)}
  end

  # §6.4.1, and it is the encoder's job rather than the producer's: the
  # conformance vector for this clause hands over an unsorted `select_many` and
  # expects sorted bytes. §4.2.2's "canonicalisation happens before encoding"
  # means before the bytes are emitted, not before the encoder is called.
  #
  # `ranking` is deliberately untouched, because its order *is* the answer, and
  # a `grid` is left as given: §6.5 carries no member saying whether a grid's
  # rows are single- or multi-valued, so the encoder cannot tell, and the field
  # type sorted the row when it produced the value.
  defp canonicalise_answers(answers, questions) do
    Map.new(answers, fn {key, value} ->
      case {questions[key]["type"], value} do
        {"select_many", values} when is_list(values) -> {key, Enum.sort(values)}
        _other -> {key, value}
      end
    end)
  end

  defp validate_version(payload) do
    case Map.fetch!(payload, "canon") do
      @canon -> :ok
      other -> Error.raise!("6.3", "canon is #{inspect(other)}, not #{inspect(@canon)}")
    end

    validate_string(payload, "flow", "6.3")
  end

  defp validate_submitted_at(payload) do
    value = Map.fetch!(payload, "submitted_at")

    with true <- is_binary(value),
         <<date::binary-10, "T", time::binary-8, ".", millis::binary-3, "Z">> <- value,
         {:ok, _date} <- Date.from_iso8601(date),
         {:ok, _time} <- Time.from_iso8601(time),
         true <- digits_only?(millis) do
      :ok
    else
      _other ->
        Error.raise!(
          "6.8",
          "submitted_at is #{inspect(value)}, not YYYY-MM-DDTHH:MM:SS.sssZ — " <>
            "exactly three fractional digits, always UTC, always the literal Z"
        )
    end
  end

  defp validate_template(payload) do
    template = fetch_object(payload, "template", "6.9")

    case Map.keys(template) do
      ["slug", "version"] -> :ok
      other -> Error.raise!("6.9", "template carries #{inspect(other)}, not slug and version")
    end

    unless Key.valid?(template["slug"]) do
      Error.raise!("6.9", "template slug #{inspect(template["slug"])} must match #{Key.pattern()}")
    end

    unless is_integer(template["version"]) and template["version"] > 0 do
      Error.raise!("6.9", "template version must be a positive integer")
    end
  end

  defp validate_questions(questions) do
    Enum.each(questions, fn {key, question} ->
      validate_key(key, "6.5")

      unless is_map(question) and Enum.sort(Map.keys(question)) == @question_members do
        Error.raise!("6.5", "question #{inspect(key)} must carry #{inspect(@question_members)}")
      end

      unless question["gate"] in @gates do
        Error.raise!("6.5", "question #{inspect(key)} has gate #{inspect(question["gate"])}")
      end

      unless is_binary(question["label"]) do
        Error.raise!("6.5.1", "question #{inspect(key)} must carry the label as text")
      end

      unless is_nil(question["hint"]) or is_binary(question["hint"]) do
        Error.raise!("6.5", "question #{inspect(key)} hint must be a string or null")
      end

      unless is_binary(question["type"]) do
        Error.raise!("6.5", "question #{inspect(key)} type must be a string")
      end

      validate_options(key, question["options"])
    end)
  end

  defp validate_options(_key, nil), do: :ok

  defp validate_options(key, options) when is_list(options) do
    Enum.each(options, fn option ->
      unless is_map(option) and Enum.sort(Map.keys(option)) == ["label", "value"] and
               is_binary(option["label"]) and is_binary(option["value"]) do
        Error.raise!("6.5.2", "an option of #{inspect(key)} must carry a label and a value")
      end
    end)
  end

  defp validate_options(key, _other) do
    Error.raise!("6.5.4", "options of #{inspect(key)} must be an array or null")
  end

  defp validate_path(path, questions) do
    steps =
      Enum.map(path, fn step ->
        unless is_map(step) and Enum.sort(Map.keys(step)) == @path_members do
          Error.raise!("6.6", "a path step must carry #{inspect(@path_members)}")
        end

        key = step["question"]
        validate_key(key, "6.6")

        unless Map.has_key?(questions, key) do
          Error.raise!("6.5", "path node #{inspect(key)} is absent from questions")
        end

        unless is_integer(step["edge"]) and step["edge"] >= 0 do
          Error.raise!("6.6.1", "the edge of #{inspect(key)} must be a non-negative integer")
        end

        unless step["outcome"] in @outcomes do
          Error.raise!("6.6.0", "#{inspect(key)} has outcome #{inspect(step["outcome"])}")
        end

        type = questions[key]["type"]

        if type == "statement" and step["outcome"] != "presented" do
          Error.raise!("6.6.0", "a statement carries only presented; #{inspect(key)} does not")
        end

        step
      end)

    keys = Enum.map(steps, & &1["question"])

    case keys -- Enum.uniq(keys) do
      [] -> steps
      [key | _rest] -> Error.raise!("6.6.5", "#{inspect(key)} appears twice on the path")
    end
  end

  defp validate_answers(answers, steps, questions) do
    expected =
      for step <- steps,
          step["outcome"] == "answered",
          questions[step["question"]]["type"] not in @silent_types,
          into: MapSet.new(),
          do: step["question"]

    given = MapSet.new(Map.keys(answers))

    unless MapSet.equal?(given, expected) do
      Error.raise!(
        "6.4.2",
        "answers and the answered path steps are a biconditional: " <>
          "answers has #{inspect(Enum.sort(MapSet.to_list(given)))}, " <>
          "the path implies #{inspect(Enum.sort(MapSet.to_list(expected)))}"
      )
    end

    Enum.each(answers, fn {key, value} ->
      validate_key(key, "6.4")
      validate_answer(questions[key]["type"], key, value)
    end)
  end

  # §6.4 defines a grid answer as an object mapping a **row key (§5.1)** to a
  # value, and §5.3 requires a payload carrying a key outside §5.1 to be
  # rejected. The row keys become member names in the bytes, so this is the one
  # place they can be checked when the payload arrived from elsewhere — §9.3
  # has a receiving server re-encode a payload nothing of ours produced.
  defp validate_answer("grid", key, rows) when is_map(rows) do
    Enum.each(rows, fn {row, _value} ->
      unless Key.valid?(row) do
        Error.raise!(
          "6.4",
          "row #{inspect(row)} of #{inspect(key)} is not a key: §5.1 requires #{Key.pattern()}"
        )
      end
    end)
  end

  defp validate_answer("grid", key, other) do
    Error.raise!(
      "6.4",
      "a grid answer is an object of rows, and #{inspect(key)} carries #{inspect(other)}"
    )
  end

  defp validate_answer(_type, _key, _value), do: :ok

  defp validate_ink(ink, steps, questions) do
    expected =
      for step <- steps,
          step["outcome"] == "answered",
          questions[step["question"]]["type"] == "signature",
          into: MapSet.new(),
          do: step["question"]

    unless MapSet.equal?(MapSet.new(Map.keys(ink)), expected) do
      Error.raise!(
        "6.6.4",
        "ink and the answered signature steps are a biconditional: " <>
          "ink has #{inspect(Enum.sort(Map.keys(ink)))}, " <>
          "the path implies #{inspect(Enum.sort(MapSet.to_list(expected)))}"
      )
    end

    Enum.each(ink, fn {key, captured} ->
      validate_key(key, "6.7")

      unless is_map(captured) and Enum.sort(Map.keys(captured)) == @ink_members do
        Error.raise!("6.7", "ink #{inspect(key)} must carry #{inspect(@ink_members)}")
      end

      unless is_integer(captured["w"]) and is_integer(captured["h"]) do
        Error.raise!("6.7.3", "ink #{inspect(key)} must carry integer surface dimensions")
      end

      validate_strokes(key, captured["strokes"])
    end)
  end

  defp validate_strokes(key, strokes) when is_list(strokes) do
    Enum.each(strokes, fn stroke ->
      unless is_list(stroke) do
        Error.raise!("6.7", "a stroke of #{inspect(key)} must be an array of points")
      end

      Enum.each(stroke, fn
        [x, y] when is_number(x) and is_number(y) ->
          if x < 0 or x > 1 or y < 0 or y > 1 do
            Error.raise!(
              "6.7.1",
              "ink #{inspect(key)} has a coordinate outside 0 to 1: #{inspect([x, y])}"
            )
          end

        other ->
          Error.raise!("6.7", "a point of #{inspect(key)} is #{inspect(other)}, not [x, y]")
      end)
    end)
  end

  defp validate_strokes(key, _strokes) do
    Error.raise!("6.7", "strokes of #{inspect(key)} must be an array")
  end

  defp validate_key(key, clause) do
    unless Key.valid?(key) do
      Error.raise!(
        clause,
        "#{inspect(key)} is not a key: §5.1 requires #{Key.pattern()}, and §5.3 " <>
          "requires a payload carrying anything else to be rejected"
      )
    end
  end

  defp validate_enum(payload, member, permitted, clause) do
    value = Map.fetch!(payload, member)

    unless value in permitted do
      Error.raise!(clause, "#{member} is #{inspect(value)}, not one of #{inspect(permitted)}")
    end
  end

  defp validate_string(payload, member, clause) do
    unless is_binary(Map.fetch!(payload, member)) do
      Error.raise!(clause, "#{member} must be a string, and is never null")
    end
  end

  defp validate_nullable_string(payload, member, clause) do
    case Map.fetch!(payload, member) do
      value when is_binary(value) or is_nil(value) -> :ok
      other -> Error.raise!(clause, "#{member} is #{inspect(other)}, not a string or null")
    end
  end

  defp fetch_object(payload, member, clause) do
    case Map.fetch!(payload, member) do
      value when is_map(value) and not is_struct(value) -> value
      other -> Error.raise!(clause, "#{member} must be an object, and is #{inspect(other)}")
    end
  end

  defp fetch_list(payload, member, clause) do
    case Map.fetch!(payload, member) do
      value when is_list(value) -> value
      other -> Error.raise!(clause, "#{member} must be an array, and is #{inspect(other)}")
    end
  end

  defp digits_only?(binary) do
    binary |> :binary.bin_to_list() |> Enum.all?(&(&1 in ?0..?9))
  end

  # --- §3 and §4, values ----------------------------------------------------

  defp encode_value(nil), do: "null"
  defp encode_value(true), do: "true"
  defp encode_value(false), do: "false"
  defp encode_value(value) when is_integer(value), do: encode_integer(value)
  defp encode_value(value) when is_float(value), do: encode_decimal(value)
  defp encode_value(value) when is_binary(value), do: encode_string(value)
  defp encode_value(value) when is_list(value), do: encode_array(value)

  defp encode_value(%{} = value) when not is_struct(value), do: encode_object(value)

  defp encode_value(value) do
    Error.raise!("2.4", "#{inspect(value)} has no encoding under this specification")
  end

  # §4.1: members ordered by the UTF-8 bytes of their NFC-normalised keys, and
  # §4.1.5: duplicates rejected. Two keys that differ only in normalisation are
  # the reachable duplicate in this representation — a map cannot hold the same
  # key twice, but it can hold "é" composed and "é" decomposed.
  defp encode_object(object) do
    members =
      object
      |> Enum.map(fn {key, value} -> {normalise_key(key), value} end)
      |> Enum.sort_by(&elem(&1, 0))

    reject_duplicate_keys(members)

    [
      ?{,
      members
      |> Enum.map(fn {key, value} -> [encode_string(key), ?:, encode_value(value)] end)
      |> Enum.intersperse(?,),
      ?}
    ]
  end

  defp normalise_key(key) when is_binary(key), do: nfc(key)

  defp normalise_key(key) do
    Error.raise!("4.1.2", "an object key must be a string, and #{inspect(key)} is not")
  end

  defp reject_duplicate_keys(members) do
    members
    |> Enum.map(&elem(&1, 0))
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.each(fn
      [same, same] -> Error.raise!("4.1.5", "#{inspect(same)} appears twice after §3.4.2 NFC")
      [_a, _b] -> :ok
    end)
  end

  defp encode_array(values) do
    [?[, values |> Enum.map(&encode_value/1) |> Enum.intersperse(?,), ?]]
  end

  # §3.2. The digits are rendered here rather than by a platform function: the
  # note under §3.2.4 records that one major runtime renders 10²¹ as `1e+21`,
  # and the clause asks an implementation to render digits itself rather than
  # to rely on a function that happens to behave.
  defp encode_integer(value) when value < 0 do
    magnitude(-value, "3.2.5")
    [?-, digits(-value)]
  end

  defp encode_integer(value) do
    magnitude(value, "3.2.5")
    digits(value)
  end

  defp digits(0), do: ["0"]
  defp digits(value), do: digits(value, [])

  defp digits(0, acc), do: acc
  defp digits(value, acc), do: digits(div(value, 10), [?0 + rem(value, 10) | acc])

  defp magnitude(value, _clause) when value <= @max_magnitude, do: value

  defp magnitude(value, clause) do
    Error.raise!(
      clause,
      "#{value} exceeds #{@max_magnitude}, the largest integer every implementation " <>
        "represents exactly; an encoding that depends on a numeric type is not canonical"
    )
  end

  # §3.3. `m` is obtained by exact rational arithmetic on the float's own bits,
  # never by `abs(x) * 10_000`: that multiplication overflows for a large input
  # and lands on the wrong side of the half for 0.00005, which is the case
  # §3.3.4 exists to pin down.
  defp encode_decimal(value) do
    m = numerator(value)
    magnitude(abs(m), "3.3.10")

    n = abs(m)
    whole = div(n, @scale)
    fraction = rem(n, @scale) |> fraction_digits() |> strip_trailing_zeros()

    sign = if m < 0 and n != 0, do: [?-], else: []

    case fraction do
      [] -> [sign, digits(whole)]
      some -> [sign, digits(whole), ?., some]
    end
  end

  defp numerator(value) do
    {sign, num, den} = rational(value)
    n = num * @scale

    # Half away from zero on a positive rational: floor((2n + d) / 2d).
    sign * div(2 * n + den, 2 * den)
  end

  defp rational(value) do
    <<sign::1, exponent::11, fraction::52>> = <<value::float>>
    sign = if sign == 1, do: -1, else: 1

    # No clause for exponent 2047: Erlang has no infinity and no NaN. Arithmetic
    # raises rather than producing one, and a binary pattern match refuses to
    # construct one, so a float reaching here is finite by construction.
    case exponent do
      # Subnormal, and zero: the value is fraction × 2⁻¹⁰⁷⁴.
      0 ->
        {sign, fraction, 1 <<< 1074}

      _normal ->
        mantissa = fraction + (1 <<< 52)
        power = exponent - 1075

        if power >= 0 do
          {sign, mantissa <<< power, 1}
        else
          {sign, mantissa, 1 <<< -power}
        end
    end
  end

  defp fraction_digits(remainder) do
    3..0//-1
    |> Enum.map(fn place -> ?0 + rem(div(remainder, Integer.pow(10, place)), 10) end)
  end

  defp strip_trailing_zeros(digits) do
    digits |> Enum.reverse() |> Enum.drop_while(&(&1 == ?0)) |> Enum.reverse()
  end

  # §3.4. NFC first (§3.4.2), then exactly the escapes §3.4.4 and §3.4.5 name
  # and no others (§3.4.6): the solidus is not escaped, U+007F is not escaped,
  # U+2028 and U+2029 are not escaped, and no non-ASCII character is escaped.
  # The validity check comes *before* normalisation, and the order is the whole
  # point: `:unicode.characters_to_nfc_binary/1` fails on invalid UTF-8 too, so
  # normalising first would report §3.4.2 for what is a §3.4.3 rejection — and
  # would leave the §3.4.3 branch unreachable, which is how coverage found it.
  defp encode_string(value) do
    unless String.valid?(value) do
      Error.raise!(
        "3.4.3",
        "this string is not valid UTF-8; an unpaired surrogate has no UTF-8 form"
      )
    end

    [?", escape(nfc(value), []), ?"]
  end

  defp escape(<<>>, acc), do: Enum.reverse(acc)

  defp escape(<<char::utf8, rest::binary>>, acc) when char < 0x20 do
    escape(rest, [escape_control(char) | acc])
  end

  defp escape(<<char::utf8, rest::binary>>, acc) when char == ?" or char == ?\\ do
    escape(rest, [Map.fetch!(@escapes, char) | acc])
  end

  defp escape(<<char::utf8, rest::binary>>, acc) do
    escape(rest, [<<char::utf8>> | acc])
  end

  defp escape_control(char) do
    case Map.fetch(@escapes, char) do
      {:ok, escape} -> escape
      :error -> ["\\u00", hex(div(char, 16)), hex(rem(char, 16))]
    end
  end

  defp hex(digit) when digit < 10, do: ?0 + digit
  defp hex(digit), do: ?a + digit - 10

  defp nfc(value) do
    case :unicode.characters_to_nfc_binary(value) do
      normalised when is_binary(normalised) ->
        normalised

      _error ->
        Error.raise!("3.4.2", "#{inspect(value)} cannot be normalised to NFC")
    end
  end
end
