defmodule EhSurveys.Web.Query do
  @moduledoc """
  A query string, read into the filters `EhSurveys.Results` takes.

  Everything a request can carry is a string, and this is the one place that
  becomes a version, a moment, a state or a typed comparison. It reads and
  refuses; it never guesses. A parameter this module does not know is a
  **validation error**, for the same reason `EhSurveys.Store.Filters` refuses an
  unknown filter: a misspelt parameter that is silently dropped widens the
  read, and the answer is a plausible page of the wrong rows.

  Nothing here raises. A request is data (`EhSurveys.Web.Router`), so a version
  of `"one"` and a date of `"yesterday"` are `422`s rather than exceptions.

  An error names the **parameter** rather than the filter it would have become,
  as a string: `"limit"`, not `:limit`. A client can only act on the thing it
  sent, and the two coincide only because the names were chosen to.

  ## The parameters

    * `version` — a positive integer.
    * `submitted_from`, `submitted_until` — ISO 8601 moments, and the range is
      half-open: `>=` the first and `<` the second.
    * `state` — `complete` or `withdrawn`. Matched against the two rather than
      turned into an atom, because this package creates no atom from a request.
    * `subject_ref` — a host reference. **An empty value asks for the records
      that carry none**, which is the anonymous case: `?subject_ref=` is
      distinguishable from an absent parameter, and it means the same thing as
      `subject_ref: nil` in Elixir. A sentinel word would have been worse,
      because any word a host might also use as a reference collides with it.
    * `include` — `current` (the default) or `superseded`.
    * `keys` — a comma-separated list of question keys, for the answer and
      tally reads.
    * `limit` — the page size, up to `EhSurveys.Store.Filters.max_limit/0`.
    * `after_submitted_at`, `after_id`, `after_question` — the cursor a
      previous page's `next` returned, member by member and each prefixed with
      `after_`. Three parameters rather than one opaque token, so a client can
      see where it is and a host can resume an export from a value it logged.
      The first two are required together, and an **empty** one is missing
      rather than absent: a half-read cursor would answer the first page to a
      request that asked for the third.
    * `answer[]` — a typed condition, and the only parameter with a grammar.

  ## A condition is `key:op:type:value`

      ?answer[]=age:gte:number:18
      ?answer[]=consent:eq:boolean:true
      ?answer[]=full_name:eq:text:Ada Lovelace
      ?answer[]=seen_on:lt:date:2026-01-01

  Four parts, split on the first three colons, so a value may contain as many
  as it likes; a question key and an operator cannot contain one at all.

  **The type is written rather than inferred.** `18` is a different question of
  a `number` key and a `text` key, and a reader guessing from the digits would
  answer the other one silently — which is precisely the failure
  `EhSurveys.Store.Filters` refuses to make in Elixir, where the caller's own
  term carries the type.

  Repeat the parameter for several conditions, which are combined with `and`.
  A single `?answer=...` is read too, since one condition repeated once is the
  ordinary case.

  ## What a query string deliberately cannot carry

  **`scope`.** A scope is an opaque host map (design §2.2) and encoding one
  into a query string would be a second serialisation format for it, invented
  here. Every read through the router is scoped by the grant instead, which is
  where `EhSurveys.Store.Filters` puts the decision — and it means no client
  can widen a read by editing a URL. ADR 0019 requires the routes to add no
  capability the Elixir API lacks and does not require the reverse; ADR 0023
  says so in as many words.
  """

  alias EhSurveys.Store.Filters

  @typedoc "The filters, or every reason the query string is not a set of them."
  @type outcome :: {:ok, keyword()} | {:error, [Filters.error()]}

  @states [:complete, :withdrawn]
  @includes [:current, :superseded]

  @readers %{
    "version" => :version,
    "submitted_from" => :submitted_from,
    "submitted_until" => :submitted_until,
    "state" => :state,
    "subject_ref" => :subject_ref,
    "include" => :include,
    "keys" => :keys,
    "limit" => :limit,
    "answer" => :answers,
    "after_submitted_at" => :after,
    "after_id" => :after,
    "after_question" => :after
  }

  @doc """
  Every parameter a read route accepts.

  ## Examples

      iex> EhSurveys.Web.Query.parameters() |> Enum.take(3)
      ["after_id", "after_question", "after_submitted_at"]

  """
  @spec parameters() :: [String.t()]
  def parameters, do: @readers |> Map.keys() |> Enum.sort()

  @doc """
  Reads a request's query parameters into filters.

  ## Examples

      iex> EhSurveys.Web.Query.read(%{"limit" => "5", "include" => "superseded"})
      {:ok, [include: :superseded, limit: 5]}

      iex> EhSurveys.Web.Query.read(%{"limit" => "none"})
      {:error,
       [{"limit", {"is %{given}, and a page size is a positive integer", [given: "none"]}}]}

      iex> EhSurveys.Web.Query.read(%{"answer" => "age:gte:number:18"})
      {:ok, [answers: [{"age", :gte, 18}]]}

  """
  @spec read(map()) :: outcome()
  def read(params) when is_map(params) do
    with :ok <- unknown(params) do
      collect(params)
    end
  end

  # --- reading ------------------------------------------------------------------

  defp unknown(params) do
    case params |> Map.keys() |> Enum.reject(&Map.has_key?(@readers, &1)) |> Enum.sort() do
      [] ->
        :ok

      unknown ->
        {:error,
         Enum.map(unknown, fn name ->
           {name, {"is not a filter; a read accepts %{parameters}", [parameters: parameters()]}}
         end)}
    end
  end

  defp collect(params) do
    {filters, errors} =
      Enum.reduce(readers(), {[], []}, fn reader, {filters, errors} ->
        case reader.(params) do
          :absent -> {filters, errors}
          {:ok, filter} -> {[filter | filters], errors}
          {:error, more} -> {filters, errors ++ more}
        end
      end)

    if errors == [], do: {:ok, Enum.sort(filters)}, else: {:error, errors}
  end

  defp readers do
    [
      &version(&1),
      &moment(&1, "submitted_from", :submitted_from),
      &moment(&1, "submitted_until", :submitted_until),
      &state(&1),
      &subject_ref(&1),
      &include(&1),
      &keys(&1),
      &limit(&1),
      &conditions(&1),
      &cursor(&1)
    ]
  end

  defp version(params) do
    with {:ok, given} <- present(params, "version") do
      case Integer.parse(given) do
        {version, ""} when version > 0 ->
          {:ok, {:version, version}}

        _not_a_version ->
          error("version", "is %{given}, and a version is a positive integer", given)
      end
    end
  end

  defp moment(params, name, filter) do
    with {:ok, given} <- present(params, name) do
      case DateTime.from_iso8601(given) do
        {:ok, at, _offset} -> {:ok, {filter, at}}
        {:error, _reason} -> error(name, "is %{given}, and a bound is an ISO 8601 moment", given)
      end
    end
  end

  # Matched against the library's own list rather than converted, because this
  # package creates no atom from a request body or a query string.
  defp state(params) do
    with {:ok, given} <- present(params, "state") do
      member(given, @states, "state", :state)
    end
  end

  # An empty value is the anonymous request rather than a malformed one; the
  # module documentation says why a sentinel word would be worse.
  defp subject_ref(params) do
    case Map.fetch(params, "subject_ref") do
      :error -> :absent
      {:ok, ""} -> {:ok, {:subject_ref, nil}}
      {:ok, ref} when is_binary(ref) -> {:ok, {:subject_ref, ref}}
      {:ok, given} -> error("subject_ref", "is %{given}, and a reference is a string", given)
    end
  end

  defp include(params) do
    with {:ok, given} <- present(params, "include") do
      member(given, @includes, "include", :include)
    end
  end

  defp keys(params) do
    with {:ok, given} <- present(params, "keys") do
      {:ok, {:keys, given |> String.split(",", trim: true) |> Enum.map(&String.trim/1)}}
    end
  end

  defp limit(params) do
    with {:ok, given} <- present(params, "limit") do
      case Integer.parse(given) do
        {limit, ""} ->
          {:ok, {:limit, limit}}

        _not_a_limit ->
          error("limit", "is %{given}, and a page size is a positive integer", given)
      end
    end
  end

  defp conditions(params) do
    case Map.fetch(params, "answer") do
      :error -> :absent
      {:ok, given} when is_binary(given) -> read_conditions([given])
      {:ok, given} when is_list(given) -> read_conditions(given)
      {:ok, given} -> error("answer", "is %{given}, and a condition is a string", given)
    end
  end

  defp read_conditions(given) do
    {read, errors} =
      Enum.reduce(given, {[], []}, fn one, {read, errors} ->
        case condition(one) do
          {:ok, condition} -> {[condition | read], errors}
          {:error, error} -> {read, errors ++ error}
        end
      end)

    if errors == [], do: {:ok, {:answers, Enum.reverse(read)}}, else: {:error, errors}
  end

  defp condition(given) when is_binary(given) do
    case String.split(given, ":", parts: 4) do
      [key, op, type, value] -> triple(given, key, op, type, value)
      _incomplete -> malformed(given)
    end
  end

  defp condition(given), do: malformed(given)

  defp triple(given, key, op, type, value) do
    with {:ok, operator} <- operator(given, op),
         {:ok, typed} <- typed(given, type, value) do
      {:ok, {key, operator, typed}}
    end
  end

  defp operator(given, op) do
    case Enum.find(Filters.operators(), &(Atom.to_string(&1) == op)) do
      nil ->
        error(
          "answer",
          "reads %{given}, and its operator is one of %{operators}",
          given,
          operators: Filters.operators()
        )

      operator ->
        {:ok, operator}
    end
  end

  # The four written types, and each is parsed rather than guessed. A value
  # that will not parse as the type it names is a malformed request and not a
  # condition that matches nothing.
  defp typed(_given, "text", value), do: {:ok, value}

  defp typed(given, "number", value) do
    case number(value) do
      {:ok, number} -> {:ok, number}
      :error -> error("answer", "reads %{given}, and its value is not a number", given)
    end
  end

  defp typed(given, "boolean", value) do
    case value do
      "true" -> {:ok, true}
      "false" -> {:ok, false}
      _other -> error("answer", "reads %{given}, and its value is not true or false", given)
    end
  end

  defp typed(given, "date", value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:ok, date}
      {:error, _reason} -> error("answer", "reads %{given}, and its value is not a date", given)
    end
  end

  defp typed(given, _type, _value) do
    error(
      "answer",
      "reads %{given}, and its type is one of %{types}",
      given,
      types: Filters.value_types()
    )
  end

  defp number(value) do
    case Integer.parse(value) do
      {integer, ""} -> {:ok, integer}
      _not_an_integer -> decimal(value)
    end
  end

  defp decimal(value) do
    case Float.parse(value) do
      {float, ""} -> {:ok, float}
      _not_a_number -> :error
    end
  end

  # The three members travel as three parameters, so a partial cursor is a
  # malformed request rather than a page that silently starts at the beginning.
  #
  # "Partial" counts an **empty** member, and that is the whole reason this is
  # not a presence check: everywhere else here an empty parameter is an absent
  # one, because a client rendering optional form fields sends them empty. A
  # cursor read that way would answer the first page to a request that asked
  # for the third, so a client looping on `next` would loop forever over page
  # one, with a 200 every time.
  defp cursor(params) do
    given =
      params
      |> Map.take(["after_submitted_at", "after_id", "after_question"])
      |> Map.reject(fn {_name, value} -> value == "" end)

    cond do
      given == %{} ->
        :absent

      not (Map.has_key?(given, "after_submitted_at") and Map.has_key?(given, "after_id")) ->
        {:error,
         [
           {"after_id",
            {"and after_submitted_at are both required by a cursor, and %{given} was sent",
             [given: given |> Map.keys() |> Enum.sort()]}}
         ]}

      true ->
        read_cursor(given)
    end
  end

  defp read_cursor(given) do
    case moment(given, "after_submitted_at", :after) do
      {:ok, {_filter, at}} ->
        cursor = %{submitted_at: at, id: Map.fetch!(given, "after_id")}

        case Map.fetch(given, "after_question") do
          :error -> {:ok, {:after, cursor}}
          {:ok, key} -> {:ok, {:after, Map.put(cursor, :question_key, key)}}
        end

      {:error, errors} ->
        {:error, errors}
    end
  end

  defp present(params, name) do
    case Map.fetch(params, name) do
      :error -> :absent
      {:ok, ""} -> :absent
      {:ok, given} when is_binary(given) -> {:ok, given}
      {:ok, given} -> error(name, "is %{given}, and a filter is one value", given)
    end
  end

  defp member(given, permitted, name, filter) do
    case Enum.find(permitted, &(Atom.to_string(&1) == given)) do
      nil -> error(name, "is %{given}, and must be one of %{options}", given, options: permitted)
      value -> {:ok, {filter, value}}
    end
  end

  defp error(name, message, given, values \\ []) do
    {:error, [{name, {message, Keyword.put(values, :given, inspect_given(given))}}]}
  end

  defp inspect_given(given) when is_binary(given), do: given
  defp inspect_given(given), do: inspect(given)

  defp malformed(given) do
    error("answer", "reads %{given}, and a condition is key:operator:type:value", given)
  end
end
