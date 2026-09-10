defmodule EhSurveys.Question do
  @moduledoc """
  One question: what is asked, how strongly it is required, and the field type
  that decides what an answer may be.

  Everything a question has regardless of its type is here — `key`, `label`,
  `hint`, `gate` — and they are columns. Everything type-specific is inside
  `type`, the struct that implements `EhSurveys.FieldType`, and that is what
  `questions.config` stores. The split is the reason a host can add a field
  type without a library migration.

  ## What reaches the record

  All four of them, plus the type's options, per `spec/canon-v1.md` §6.5.
  `hint` is in the payload deliberately (§6.5.2): guidance text can be
  load-bearing in a dispute, and a question whose guidance changed between
  versions would otherwise be unprovable. A description shown next to a
  question **is** the hint — there is no sixth payload member, and adding one
  would be a new canon version rather than a new column.

  `section` is the counter-example that proves the rule rather than an
  exception to it. It is a column, it is inside the definition's checksum, and
  it is **not** in the payload: it names which `EhSurveys.Section` this
  question shares a page with, and how many questions a screen showed at once
  is not part of what happened (§10.2). Text the respondent read belongs in the
  hint or in a `statement` node — `EhSurveys.Section` says why at length,
  because a heading put in a section is a heading absent from the record.

  ## Required is the gate

  There is no separate `required` flag. `EhSurveys.Gate` says it once:
  `:optional`, `:required`, or `:blocking` when the fill cannot advance without
  an answer. A boolean beside the gate would permit `optional` and `required`
  at the same time, which means nothing and would have to be either validated
  away or given an invented meaning.

  ## Examples

      iex> alias EhSurveys.{FieldType, Question}
      iex> {:ok, question} = Question.new(%{
      ...>   key: "consent_given",
      ...>   label: "Do you consent to the procedure?",
      ...>   hint: "You may withdraw at any time.",
      ...>   gate: :blocking,
      ...>   type: %FieldType.Consent{}
      ...> })
      iex> Question.cast(question, true)
      {:ok, true}

      iex> alias EhSurveys.{FieldType, Question}
      iex> Question.new(%{key: "Consent", label: "?", gate: :optional, type: %FieldType.Consent{}})
      {:error, [key: {"must match %{pattern}", [pattern: "^[a-z][a-z0-9_]{0,63}$"]}]}

  """

  alias EhSurveys.FieldType
  alias EhSurveys.Gate
  alias EhSurveys.Key

  @enforce_keys [:key, :label, :gate, :type]

  defstruct [:key, :label, :gate, :type, hint: nil, section: nil]

  @type t :: %__MODULE__{
          key: String.t(),
          label: String.t(),
          hint: String.t() | nil,
          gate: Gate.t(),
          type: struct(),
          section: non_neg_integer() | nil
        }

  @type error :: {atom(), {String.t(), keyword()}}

  @doc """
  Builds a question, validating what a definition would refuse to publish.

  Raises `ArgumentError` when an enforced key is missing: a question with no
  key, no label, no gate or no type is not an incomplete question, it is not a
  question.
  """
  @spec new(keyword() | map()) :: {:ok, t()} | {:error, [error()]}
  def new(attrs) do
    question = struct!(__MODULE__, attrs)

    errors =
      Enum.concat([
        validate_key(question),
        validate_label(question),
        validate_hint(question),
        validate_gate(question),
        validate_type(question),
        validate_section(question)
      ])

    case errors do
      [] -> {:ok, question}
      errors -> {:error, errors}
    end
  end

  @doc """
  Casts a raw answer through this question's field type.

  ## Examples

      iex> alias EhSurveys.{FieldType, Question}
      iex> {:ok, question} = Question.new(%{
      ...>   key: "age", label: "Age", gate: :required, type: %FieldType.Number{max: 120}})
      iex> Question.cast(question, 130)
      {:error, {"is above %{max}", [max: 120]}}

  """
  @spec cast(t(), term()) :: FieldType.cast_result()
  def cast(%__MODULE__{} = question, raw), do: FieldType.cast(question.type, raw)

  @doc """
  The value in the shape `spec/canon-v1.md` §6.4 requires.

  ## Examples

      iex> alias EhSurveys.{FieldType, Question}
      iex> {:ok, question} = Question.new(%{
      ...>   key: "seen_at", label: "Seen at", gate: :optional, type: %FieldType.Date{}})
      iex> {:ok, value} = Question.cast(question, "2026-09-07")
      iex> Question.canonical_value(question, value)
      "2026-09-07"

  """
  @spec canonical_value(t(), term()) :: term()
  def canonical_value(%__MODULE__{} = question, value),
    do: FieldType.canonical_value(question.type, value)

  @doc """
  Whether this question contributes a value to `answers` at all.

  False for `statement` and `signature`, per `canon-v1` §6.4.2.

  ## Examples

      iex> alias EhSurveys.{FieldType, Question}
      iex> {:ok, question} = Question.new(%{
      ...>   key: "terms", label: "Terms", gate: :optional, type: %FieldType.Statement{}})
      iex> EhSurveys.Question.solicits_answer?(question)
      false

  """
  @spec solicits_answer?(t()) :: boolean()
  def solicits_answer?(%__MODULE__{} = question), do: FieldType.solicits_answer?(question.type)

  @doc """
  The stable type name, as stored and as written into the payload.

  ## Examples

      iex> alias EhSurveys.{FieldType, Question}
      iex> {:ok, question} = Question.new(%{
      ...>   key: "note", label: "Note", gate: :optional, type: %FieldType.LongText{}})
      iex> Question.type_name(question)
      "long_text"

  """
  @spec type_name(t()) :: String.t()
  def type_name(%__MODULE__{} = question), do: FieldType.name(question.type)

  @doc """
  The options in presentation order, or `nil` for a type without any
  (`canon-v1` §6.5.4).
  """
  @spec options(t()) :: [FieldType.Option.t()] | nil
  def options(%__MODULE__{} = question), do: FieldType.options(question.type)

  @doc """
  What the respondent saw, in the shape `canon-v1` §6.5 spells: the five
  members a record carries for a question, with string keys.

  This is the §6.5 projection and there is deliberately **one** of it.
  `EhSurveys.Submission` writes it into a record's `questions` snapshot, and
  `EhSurveys.Delta` compares two versions of a key by it — so *what the
  respondent saw* and *whether this is the same question* are one definition
  rather than two implementations of one spec clause. Two copies would drift,
  and the day they did every test would still pass, because both sides would
  have to be wrong together to be noticed.

  **`config` is not here, because it is not in the payload.** `type` is the
  type's name; a field type's configuration is one of the five permitted
  `jsonb` locations and reaches no record. So two versions of a key can have
  identical snapshots and different validation — a `min_length` that rose, a
  `max` that fell — which is why `EhSurveys.Delta` casts the previous answer as
  a second and separate check. `section` is not here either, for the reason
  above: which questions shared a screen is not part of what happened.

  ## Examples

      iex> alias EhSurveys.{FieldType, Question}
      iex> {:ok, question} = Question.new(%{
      ...>   key: "agree", label: "Do you agree?", hint: "You may decline.",
      ...>   gate: :blocking, type: %FieldType.Consent{}})
      iex> Question.snapshot(question)
      %{"gate" => "blocking", "hint" => "You may decline.",
        "label" => "Do you agree?", "options" => nil, "type" => "consent"}

  """
  @spec snapshot(t()) :: %{optional(String.t()) => term()}
  def snapshot(%__MODULE__{} = question) do
    %{
      "gate" => Atom.to_string(question.gate),
      "hint" => question.hint,
      "label" => question.label,
      "options" => snapshot_options(question),
      "type" => type_name(question)
    }
  end

  defp snapshot_options(%__MODULE__{} = question) do
    case options(question) do
      nil -> nil
      options -> Enum.map(options, &%{"label" => &1.label, "value" => &1.value})
    end
  end

  defp validate_key(%__MODULE__{key: key}) do
    if Key.valid?(key) do
      []
    else
      [key: {"must match %{pattern}", [pattern: Key.pattern()]}]
    end
  end

  defp validate_label(%__MODULE__{label: label}) do
    if is_binary(label) and label != "" do
      []
    else
      [label: {"must be text the respondent can read", []}]
    end
  end

  defp validate_hint(%__MODULE__{hint: hint}) do
    if is_nil(hint) or (is_binary(hint) and hint != "") do
      []
    else
      [hint: {"must be text, or absent", []}]
    end
  end

  # The ordinal of a section this module cannot see: whether the definition
  # declares that many sections is `EhSurveys.Flow.Analysis`'s to answer, the
  # same way `entry` naming a question it declares is. What is checked here is
  # that the value is an ordinal at all.
  defp validate_section(%__MODULE__{section: nil}), do: []

  defp validate_section(%__MODULE__{section: position})
       when is_integer(position) and position >= 0,
       do: []

  defp validate_section(%__MODULE__{}) do
    [section: {"must be the ordinal of a section of this definition, or absent", []}]
  end

  defp validate_gate(%__MODULE__{gate: gate}) do
    if Gate.gate?(gate) do
      []
    else
      [gate: {"must be one of %{gates}", [gates: Gate.gates()]}]
    end
  end

  defp validate_type(%__MODULE__{type: type}) do
    if is_struct(type) and not is_nil(FieldType.impl_for(type)) do
      with :ok <- EhSurveys.Flow.GuardSupport.validate(FieldType.guard_operators(type)),
           {:ok, _} <-
             EhSurveys.Flow.GuardSupport.resolve(
               FieldType.name(type),
               FieldType.guard_operators(type)
             ) do
        []
      else
        {:error, error} -> [guard_operators: error]
      end
    else
      [type: {"must be a struct implementing %{protocol}", [protocol: FieldType]}]
    end
  end
end
