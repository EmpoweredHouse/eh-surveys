defmodule EhSurveys.Store.Filters do
  @moduledoc """
  What a read selects: columns, an ordering, and one page of it.

  `docs/design.md` §2.7 says **filters are columns, not a query language**, and
  this module is that sentence as a struct. A caller hands
  `EhSurveys.Results` a keyword list; this normalises it into the shape both
  store implementations interpret, so that two adapters cannot disagree about
  what a filter meant. A host needing more than these columns writes SQL
  against the tables it can see — a query language in a library is a second
  database with a worse optimiser.

  Nothing here reads a definition, a record or a store. It is the request,
  checked.

  ## The columns

    * `:version` — one published version of the slug.
    * `:submitted_from` and `:submitted_until` — a half-open range over
      `submitted_at`: `>=` the first and `<` the second. Half-open so that
      consecutive ranges tile without overlapping, which is what a monthly
      report needs.
    * `:state` — `:complete` or `:withdrawn`. **Absent means both.** A
      withdrawn record is still a record of what happened, and hiding one by
      default would be the same silent wrongness as counting a correction
      twice, in the other direction. Every row carries its state.
    * `:subject_ref` — a host reference, or `nil` for the records that carry
      none. Absent and `nil` are different requests, so the key's presence is
      what decides: `subject_ref: nil` asks for anonymous records.
    * `:scope` — see "Scope is the grant's" below.
    * `:keys` — which question keys an answer page or a tally reports on.
      Absent means all of them. This selects *columns*, never respondents.
    * `:answers` — typed conditions over the generated columns, and these
      select **respondents**: a read filtered by `{"consent", :eq, true}`
      returns the records of everybody who consented, whatever the read is a
      read of. Conjunctive, and see `t:condition/0` for what one is.
    * `:include` — `:current` (the default) or `:superseded`. §2.7's
      consequential decision, and `EhSurveys.Results` documents it.
    * `:limit` and `:after` — one page. See "Paging" below.

  ## Scope is the grant's, and an unscoped read says so out loud

  Cross-scope isolation is a filter on a query (ADR 0015), and this is the
  query, so this is where it is applied:

    * a grant **carrying** a scope fixes it. Every read under that grant is
      restricted to records whose scope equals it, whole-map, and a `:scope`
      filter is refused rather than intersected — a caller cannot widen what
      the host narrowed, and a filter silently ignored is how a cross-tenant
      read happens.
    * a grant carrying **no** scope reads the records that carry none, which is
      `nil == nil` and not a special case. Fail closed (`CLAUDE.md`): a grant
      that names no scope is not a grant to read every scope.
    * `scope: :any` reads across every scope, and is available **only** to an
      unscoped grant. It is the one widening in this module, it has to be
      written by hand, and it therefore appears in the host's own diff.

  Equality is over the encoded bytes `EhSurveys.Store.Scope` produces, which is
  what makes two equal maps one scope (design §2.2). Arbitrary host keys are
  not a query language here either: there is no "scope contains" filter.

  ## Paging

  Keyset, ascending, `:after` exclusive — the pattern `EhSurveys.Store`'s
  sweeps established, for the reason they established it: a page that resumes
  from a value survives a run that stopped halfway, and a cursor whose validity
  depends on an open transaction is not a shape a contract can carry
  (ADR 0023).

  The order is `submitted_at` then `id` for a submission page, and
  `submitted_at`, `submission_id` then `question_key` for an answer page. Both
  are total — `id` is a primary key and `(id, question_key)` identifies an
  answer — so a page boundary can never split or repeat a row.

  `:limit` defaults to `default_limit/0` and cannot exceed `max_limit/0`. A
  larger one is a validation error rather than a silent clamp: a caller that
  asked for ten thousand rows and received a thousand would read them as all
  of them.

  **Whose ascending, and whose comparison, is the store's.** PostgreSQL orders
  `id` and compares a `:text` value by the database collation; an in-memory
  store does both by Erlang term comparison. They agree on lower-case
  alphanumerics and need not agree on mixed case or punctuation. Each store is
  consistent with itself — the same comparison orders a page and resumes it —
  so paging is sound either way; what a host must not assume is that two
  implementations order one page identically. `EhSurveys.Store` says the same
  from the contract's side.
  """

  alias EhSurveys.Grant
  alias EhSurveys.Key
  alias EhSurveys.Store.Scope

  @value_types [:text, :number, :boolean, :date]

  @default_limit 100
  @max_limit 1000

  @operators [:eq, :ne, :lt, :lte, :gt, :gte]
  @states [:complete, :withdrawn]
  @includes [:current, :superseded]

  # The generated columns of `eh_surveys_answers`, and the question types each
  # one is generated for. This list is the schema's `CASE` expressions read
  # back into Elixir, and it is here rather than in the PostgreSQL adapter
  # because an in-memory store has to answer a typed filter the same way.
  @number_types ~w(number scale)
  @boolean_types ~w(boolean consent)
  @date_types ~w(date)

  @typedoc "How a typed condition compares. Six, and no others: a filter is a column and an operator."
  @type op :: :eq | :ne | :lt | :lte | :gt | :gte

  @typedoc """
  Which generated column a condition reads, and therefore how its value is
  typed: `:text` is `value_text`, `:number` is `value_number` (a `number` or
  `scale` answer), `:boolean` is `value_bool` (a `boolean` or `consent`
  answer) and `:date` is `value_date`.

  The caller says which rather than the library guessing from the value,
  because `18` and `"18"` are a different question of a `number` and a `text`
  key, and a guess would answer the other one silently.
  """
  @type value_type :: :text | :number | :boolean | :date

  @typedoc """
  One condition over one question key.

  **A condition never matches an answer whose column is absent**, and that
  includes `:ne`. A `text` answer has no `value_number`, and a question that
  was skipped has no answer row at all, so
  `{"age", :ne, 40}` selects the records that answered `age` with something
  other than 40 — not the records that did not answer it. That is SQL's
  three-valued comparison, and it is stated here because reading it the other
  way is the classic way to get a report wrong.
  """
  @type condition :: %{key: String.t(), op: op(), type: value_type(), value: term()}

  @typedoc """
  Where a page resumes, exclusive. `:question_key` is present for an answer
  page and absent for a submission page.
  """
  @type cursor :: %{
          required(:submitted_at) => DateTime.t(),
          required(:id) => String.t(),
          optional(:question_key) => String.t()
        }

  @typedoc "How a scope restricts a read. See the module documentation."
  @type scope :: :any | {:is, binary() | nil}

  @typedoc """
  Which read the filters are for. The three differ only in which filters can
  mean anything for them; see `permitted/1`.
  """
  @type read :: :submissions | :answers | :tally

  @typedoc "An error, in the shape the rest of the library uses."
  @type error :: {atom() | String.t(), {String.t(), keyword()}}

  @type t :: %__MODULE__{
          slug: String.t(),
          version: pos_integer() | nil,
          submitted_from: DateTime.t() | nil,
          submitted_until: DateTime.t() | nil,
          state: :complete | :withdrawn | nil,
          subject_ref: {:is, String.t() | nil} | nil,
          scope: scope(),
          keys: [String.t()] | nil,
          answers: [condition()],
          include: :current | :superseded,
          limit: pos_integer(),
          after: cursor() | nil
        }

  defstruct [
    :slug,
    :version,
    :submitted_from,
    :submitted_until,
    :state,
    :subject_ref,
    :keys,
    :after,
    scope: {:is, nil},
    answers: [],
    include: :current,
    limit: @default_limit
  ]

  @columns [
    :version,
    :submitted_from,
    :submitted_until,
    :state,
    :subject_ref,
    :scope,
    :answers,
    :include
  ]

  # Which filters each read accepts, and the differences are not arbitrary:
  # `:keys` chooses which question keys are reported on, and a page of records
  # reports on none; `:limit` and `:after` are one page, and a tally counts
  # every matching record rather than a page of them. A filter that cannot mean
  # anything for a read is refused there rather than accepted and ignored.
  @permitted %{
    submissions: @columns ++ [:limit, :after],
    answers: @columns ++ [:keys, :limit, :after],
    tally: @columns ++ [:keys]
  }

  @reads [:submissions, :answers, :tally]

  @doc """
  The page size a read uses when the caller names none.

  ## Examples

      iex> EhSurveys.Store.Filters.default_limit()
      100

  """
  @spec default_limit() :: pos_integer()
  def default_limit, do: @default_limit

  @doc """
  The largest page a read will answer with.

  ## Examples

      iex> EhSurveys.Store.Filters.max_limit()
      1000

  """
  @spec max_limit() :: pos_integer()
  def max_limit, do: @max_limit

  @doc """
  The three reads filters are normalised for.

  ## Examples

      iex> EhSurveys.Store.Filters.reads()
      [:submissions, :answers, :tally]

  """
  @spec reads() :: [read()]
  def reads, do: @reads

  @doc """
  Every filter one read accepts.

  ## Examples

      iex> EhSurveys.Store.Filters.permitted(:tally)
      [:version, :submitted_from, :submitted_until, :state, :subject_ref, :scope,
       :answers, :include, :keys]

      iex> EhSurveys.Store.Filters.permitted(:submissions)
      [:version, :submitted_from, :submitted_until, :state, :subject_ref, :scope,
       :answers, :include, :limit, :after]

  """
  @spec permitted(read()) :: [atom()]
  def permitted(read) when read in @reads, do: Map.fetch!(@permitted, read)

  @doc """
  The comparisons a typed condition may use.

  ## Examples

      iex> EhSurveys.Store.Filters.operators()
      [:eq, :ne, :lt, :lte, :gt, :gte]

  """
  @spec operators() :: [op()]
  def operators, do: @operators

  @doc """
  The generated columns a condition may read.

  ## Examples

      iex> EhSurveys.Store.Filters.value_types()
      [:text, :number, :boolean, :date]

  """
  @spec value_types() :: [value_type()]
  def value_types, do: @value_types

  @doc """
  Normalises a caller's filters against the grant that authorised the read.

  Returns the struct a store is handed, or every reason it is not one. Nothing
  raises: a malformed filter is a value the caller sent, and design §2.7's
  whole point is that a host does not have to get a query right to get an
  answer.

  ## Examples

      iex> {:ok, grant} = EhSurveys.Grant.new(identity_method: "staff_sso")
      iex> {:ok, filters} = EhSurveys.Store.Filters.new("intake", [limit: 10], grant, :submissions)
      iex> {filters.slug, filters.limit, filters.include, filters.scope}
      {"intake", 10, :current, {:is, nil}}

      iex> {:ok, grant} = EhSurveys.Grant.new(identity_method: "staff_sso")
      iex> EhSurveys.Store.Filters.new("intake", [include: :everything], grant, :answers)
      {:error,
       [include: {"must be one of %{options}",
        [options: [:current, :superseded], given: ":everything"]}]}

      iex> {:ok, grant} = EhSurveys.Grant.new(identity_method: "staff_sso")
      iex> EhSurveys.Store.Filters.new("intake", [limit: 10], grant, :tally)
      {:error,
       [limit: {"is not a filter of a %{read}; it accepts %{permitted}",
        [read: :tally,
         permitted: [:version, :submitted_from, :submitted_until, :state, :subject_ref,
          :scope, :answers, :include, :keys]]}]}

  """
  @spec new(String.t(), keyword(), Grant.t(), read()) :: {:ok, t()} | {:error, [error()]}
  def new(slug, filters, %Grant{} = grant, read) when read in @reads do
    with {:ok, filters} <- keyword(read, filters),
         :ok <- unknown(read, filters),
         {:ok, slug} <- slug(slug) do
      collect(%__MODULE__{slug: slug}, filters, grant)
    end
  end

  @doc """
  How a scope restricts a read, from the grant and whatever the caller asked
  for.

  Public because `EhSurveys.Results.submission/2` names one record rather than
  a page and so has no filters to carry it, and the rule must be the same one.
  See the module documentation for what the three answers mean.

  ## Examples

      iex> {:ok, grant} = EhSurveys.Grant.new(identity_method: "sso", scope: %{"tenant" => "acme"})
      iex> {:ok, scope} = EhSurveys.Store.Filters.scope(grant, [])
      iex> scope == {:is, elem(EhSurveys.Store.Scope.encode(%{"tenant" => "acme"}), 1)}
      true

      iex> {:ok, grant} = EhSurveys.Grant.new(identity_method: "sso", scope: %{"tenant" => "acme"})
      iex> EhSurveys.Store.Filters.scope(grant, scope: :any)
      {:error,
       [scope: {"is fixed by the grant, which is scoped, and a read cannot widen it", []}]}

      iex> {:ok, grant} = EhSurveys.Grant.new(identity_method: "sso")
      iex> EhSurveys.Store.Filters.scope(grant, scope: :any)
      {:ok, :any}

  """
  @spec scope(Grant.t(), keyword()) :: {:ok, scope()} | {:error, [error()]}
  def scope(%Grant{scope: granted}, given) when not is_nil(granted) do
    if Keyword.has_key?(given, :scope) do
      {:error, [scope: {"is fixed by the grant, which is scoped, and a read cannot widen it", []}]}
    else
      encoded(granted)
    end
  end

  def scope(%Grant{}, given) do
    case Keyword.fetch(given, :scope) do
      :error ->
        {:ok, {:is, nil}}

      {:ok, :any} ->
        {:ok, :any}

      {:ok, nil} ->
        {:ok, {:is, nil}}

      {:ok, asked} when is_map(asked) and not is_struct(asked) ->
        encoded(asked)

      {:ok, other} ->
        {:error,
         [scope: {"is %{given}, and a scope is a map, nil or :any", [given: inspect(other)]}]}
    end
  end

  @doc """
  Whether a scope resolved by `scope/2` reaches one record's own scope.

  The other half of the rule, for the two callers that hold one record rather
  than a page: `EhSurveys.Results.submission/2` and
  `EhSurveys.Evidence.export/2`. A page needs none of this — a row the scope
  does not cover is simply not selected — but a named record has to be compared
  after it is read, and the two call sites must not each carry their own
  reading of ADR 0024.

  The comparison is over the encoded bytes `EhSurveys.Store.Scope` produces,
  because that is what a page's filter compares and one rule is better than two
  that agree today.

  Three answers, and the middle one is the one that matters.
  `:out_of_scope` is what a caller turns into `{:error, :not_found}`, never
  into a refusal: saying "it exists, but not for you" is the disclosure the
  isolation exists to prevent. `{:error, errors}` is a record whose stored
  scope will not encode at all, which is a defect in the row rather than an
  answer about the reader.

  ## Examples

      iex> alias EhSurveys.Store.Filters
      iex> {:ok, encoded} = EhSurveys.Store.Scope.encode(%{"tenant" => "acme"})
      iex> Filters.in_scope(%{"tenant" => "acme"}, {:is, encoded})
      :ok

      iex> alias EhSurveys.Store.Filters
      iex> {:ok, encoded} = EhSurveys.Store.Scope.encode(%{"tenant" => "acme"})
      iex> Filters.in_scope(%{"tenant" => "beta"}, {:is, encoded})
      :out_of_scope

      iex> alias EhSurveys.Store.Filters
      iex> Filters.in_scope(nil, {:is, nil})
      :ok

      iex> alias EhSurveys.Store.Filters
      iex> Filters.in_scope(%{"tenant" => "acme"}, :any)
      :ok

  """
  @spec in_scope(map() | nil, scope()) :: :ok | :out_of_scope | {:error, [error()]}
  def in_scope(_stored, :any), do: :ok

  def in_scope(stored, {:is, wanted}) do
    case Scope.encode(stored) do
      {:ok, ^wanted} -> :ok
      {:ok, _other} -> :out_of_scope
      {:error, error} -> {:error, [scope: error]}
    end
  end

  @doc """
  Whether one stored answer satisfies one condition.

  The in-memory half of what the generated columns of `eh_surveys_answers` do
  in SQL, and it is here so that both are one rule: a store built on something
  other than PostgreSQL has no `value_number`, and a conformance suite that
  could not compare the two would not be testing the filter.

  `question_type` is the stored type name and `value` the stored value, as
  `EhSurveys.Store.Submission` writes them.

  ## Examples

      iex> alias EhSurveys.Store.Filters
      iex> Filters.matches?(%{key: "age", op: :gte, type: :number, value: 18}, "number", 21)
      true

      iex> alias EhSurveys.Store.Filters
      iex> Filters.matches?(%{key: "name", op: :ne, type: :text, value: "Ann"}, "number", 21)
      false

  """
  @spec matches?(condition(), String.t(), term()) :: boolean()
  def matches?(%{op: op, type: type, value: wanted}, question_type, value) do
    case column(question_type, value, type) do
      {:ok, stored} -> compare(op, stored, wanted)
      :absent -> false
    end
  end

  @doc """
  The generated column a condition reads, for one stored answer, or `:absent`
  when the schema would have left it null.

  ## Examples

      iex> EhSurveys.Store.Filters.column("scale", 4, :number)
      {:ok, 4}

      iex> EhSurveys.Store.Filters.column("text", "4", :number)
      :absent

      iex> EhSurveys.Store.Filters.column("date", "2026-01-31", :date)
      {:ok, ~D[2026-01-31]}

  """
  @spec column(String.t(), term(), value_type()) :: {:ok, term()} | :absent
  def column(_question_type, value, :text) when is_binary(value), do: {:ok, value}

  def column(question_type, value, :number)
      when is_number(value) and question_type in @number_types,
      do: {:ok, value}

  def column(question_type, value, :boolean)
      when is_boolean(value) and question_type in @boolean_types,
      do: {:ok, value}

  def column(question_type, value, :date) when is_binary(value) and question_type in @date_types do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:ok, date}
      {:error, _reason} -> :absent
    end
  end

  def column(_question_type, _value, _type), do: :absent

  # --- reading the filters -----------------------------------------------------

  defp collect(%__MODULE__{} = filters, given, grant) do
    readers = [
      &version(&1, &2),
      &moment(&1, &2, :submitted_from),
      &moment(&1, &2, :submitted_until),
      &state(&1, &2),
      &subject_ref(&1, &2),
      &scope(&1, &2, grant),
      &keys(&1, &2),
      &conditions(&1, &2),
      &include(&1, &2),
      &limit(&1, &2),
      &cursor(&1, &2)
    ]

    {filters, errors} =
      Enum.reduce(readers, {filters, []}, fn reader, {filters, errors} ->
        case reader.(filters, given) do
          {:ok, filters} -> {filters, errors}
          {:error, more} -> {filters, errors ++ more}
        end
      end)

    case errors ++ ordered(filters) do
      [] -> {:ok, filters}
      errors -> {:error, errors}
    end
  end

  # Checked after both ends are read, because "the range runs forwards" is a
  # fact about the pair: reported against either end alone it would name a
  # filter that is fine on its own. An empty half-open range is refused rather
  # than answered with nothing, because a reader who wrote the bounds the wrong
  # way round gets a plausible zero.
  defp ordered(%__MODULE__{
         submitted_from: %DateTime{} = from,
         submitted_until: %DateTime{} = until
       }) do
    if DateTime.compare(from, until) == :lt do
      []
    else
      [
        submitted_until: {"is not after submitted_from, so the range selects nothing", []}
      ]
    end
  end

  defp ordered(%__MODULE__{}), do: []

  defp keyword(read, filters) when is_list(filters) do
    if Keyword.keyword?(filters) do
      {:ok, filters}
    else
      {:error, [filters: {"is a keyword list of %{permitted}", [permitted: permitted(read)]}]}
    end
  end

  defp keyword(read, filters) when is_map(filters) and not is_struct(filters) do
    keyword(read, Enum.map(filters, fn {key, value} -> {key, value} end))
  end

  defp keyword(_read, other) do
    {:error, [filters: {"is %{given}, and filters are a keyword list", [given: inspect(other)]}]}
  end

  # Refused rather than ignored. A misspelt filter that is silently dropped
  # widens the read, and the reader has no way to notice: the answer is a
  # plausible page of the wrong rows.
  defp unknown(read, given) do
    permitted = permitted(read)

    case Enum.reject(Keyword.keys(given), &(&1 in permitted)) do
      [] ->
        :ok

      unknown ->
        {:error,
         Enum.map(unknown, fn key ->
           {key,
            {"is not a filter of a %{read}; it accepts %{permitted}",
             [read: read, permitted: permitted]}}
         end)}
    end
  end

  defp slug(slug) when is_binary(slug) do
    if Key.valid?(slug) do
      {:ok, slug}
    else
      {:error, [slug: {"must match %{pattern}", [pattern: Key.pattern()]}]}
    end
  end

  defp slug(other) do
    {:error,
     [slug: {"is %{given}, and a definition is named by its slug", [given: inspect(other)]}]}
  end

  defp version(filters, given) do
    case Keyword.fetch(given, :version) do
      :error ->
        {:ok, filters}

      {:ok, nil} ->
        {:ok, filters}

      {:ok, version} when is_integer(version) and version > 0 ->
        {:ok, %{filters | version: version}}

      {:ok, other} ->
        {:error,
         [version: {"is %{given}, and a version is a positive integer", [given: inspect(other)]}]}
    end
  end

  defp moment(filters, given, key) do
    case Keyword.fetch(given, key) do
      :error ->
        {:ok, filters}

      {:ok, nil} ->
        {:ok, filters}

      {:ok, %DateTime{} = at} ->
        {:ok, Map.put(filters, key, at)}

      {:ok, other} ->
        {:error, [{key, {"is %{given}, and a bound is a DateTime", [given: inspect(other)]}}]}
    end
  end

  defp state(filters, given) do
    case Keyword.fetch(given, :state) do
      :error -> {:ok, filters}
      {:ok, nil} -> {:ok, filters}
      {:ok, state} when state in @states -> {:ok, %{filters | state: state}}
      {:ok, other} -> {:error, [state: member(other, @states)]}
    end
  end

  # `nil` is a request rather than an omission: it asks for the records that
  # carry no subject, which is what an anonymous fill produces.
  defp subject_ref(filters, given) do
    case Keyword.fetch(given, :subject_ref) do
      :error ->
        {:ok, filters}

      {:ok, nil} ->
        {:ok, %{filters | subject_ref: {:is, nil}}}

      {:ok, ref} when is_binary(ref) and ref != "" ->
        {:ok, %{filters | subject_ref: {:is, ref}}}

      {:ok, other} ->
        {:error,
         [subject_ref: {"is %{given}, and a reference is a string or nil", [given: inspect(other)]}]}
    end
  end

  defp scope(filters, given, grant) do
    with {:ok, scope} <- scope(grant, given) do
      {:ok, %{filters | scope: scope}}
    end
  end

  defp keys(filters, given) do
    case Keyword.fetch(given, :keys) do
      :error ->
        {:ok, filters}

      {:ok, nil} ->
        {:ok, filters}

      {:ok, keys} when is_list(keys) and keys != [] ->
        if Enum.all?(keys, &Key.valid?/1) do
          {:ok, %{filters | keys: Enum.uniq(keys)}}
        else
          {:error, [keys: {"must all match %{pattern}", [pattern: Key.pattern()]}]}
        end

      {:ok, other} ->
        {:error,
         [
           keys:
             {"is %{given}, and keys are a non-empty list of question keys",
              [given: inspect(other)]}
         ]}
    end
  end

  defp conditions(filters, given) do
    case Keyword.fetch(given, :answers) do
      :error ->
        {:ok, filters}

      {:ok, nil} ->
        {:ok, filters}

      {:ok, list} when is_list(list) ->
        case Enum.reduce(list, {[], []}, &condition/2) do
          {read, []} -> {:ok, %{filters | answers: Enum.reverse(read)}}
          {_read, errors} -> {:error, Enum.reverse(errors)}
        end

      {:ok, other} ->
        {:error, [answers: {"is %{given}, and conditions are a list", [given: inspect(other)]}]}
    end
  end

  defp condition({key, op, value}, {read, errors}) do
    with :ok <- condition_key(key),
         :ok <- condition_op(op),
         {:ok, type} <- condition_type(op, value) do
      {[%{key: key, op: op, type: type, value: value} | read], errors}
    else
      {:error, error} -> {read, [error | errors]}
    end
  end

  defp condition(other, {read, errors}) do
    {read,
     [
       {:answers,
        {"has %{given}, and a condition is {question key, operator, value}",
         [given: inspect(other)]}}
       | errors
     ]}
  end

  defp condition_key(key) do
    if is_binary(key) and Key.valid?(key) do
      :ok
    else
      {:error, {:answers, {"names %{given}, which is not a question key", [given: inspect(key)]}}}
    end
  end

  defp condition_op(op) do
    if op in @operators do
      :ok
    else
      {:error,
       {:answers,
        {"compares with %{given}, and the operators are %{operators}",
         [given: inspect(op), operators: @operators]}}}
    end
  end

  # The value's own type says which generated column the condition reads, and
  # the two orderings a `boolean` has no useful answer for are refused rather
  # than answered: `value_bool > false` is a comparison PostgreSQL will make
  # and nobody means.
  defp condition_type(op, value) do
    cond do
      is_binary(value) ->
        {:ok, :text}

      is_number(value) ->
        {:ok, :number}

      is_boolean(value) and op in [:eq, :ne] ->
        {:ok, :boolean}

      is_boolean(value) ->
        {:error,
         {:answers, {"compares a boolean with %{op}, and a boolean is equal or not", [op: op]}}}

      match?(%Date{}, value) ->
        {:ok, :date}

      true ->
        {:error,
         {:answers,
          {"compares against %{given}, and a value is a string, a number, a boolean or a Date",
           [given: inspect(value)]}}}
    end
  end

  defp include(filters, given) do
    case Keyword.fetch(given, :include) do
      :error -> {:ok, filters}
      {:ok, nil} -> {:ok, filters}
      {:ok, include} when include in @includes -> {:ok, %{filters | include: include}}
      {:ok, other} -> {:error, [include: member(other, @includes)]}
    end
  end

  defp limit(filters, given) do
    case Keyword.fetch(given, :limit) do
      :error ->
        {:ok, filters}

      {:ok, nil} ->
        {:ok, filters}

      {:ok, limit} when is_integer(limit) and limit > 0 and limit <= @max_limit ->
        {:ok, %{filters | limit: limit}}

      {:ok, other} ->
        {:error,
         [
           limit:
             {"is %{given}, and a page holds between 1 and %{max} rows",
              [given: inspect(other), max: @max_limit]}
         ]}
    end
  end

  defp cursor(filters, given) do
    case Keyword.fetch(given, :after) do
      :error ->
        {:ok, filters}

      {:ok, nil} ->
        {:ok, filters}

      {:ok, cursor} when is_map(cursor) and not is_struct(cursor) ->
        read_cursor(filters, cursor)

      {:ok, other} ->
        {:error,
         [
           after:
             {"is %{given}, and a cursor is the %{member} of a page",
              [given: inspect(other), member: "next"]}
         ]}
    end
  end

  defp read_cursor(filters, cursor) do
    with {:ok, at} <- cursor_moment(cursor),
         {:ok, id} <- cursor_id(cursor),
         {:ok, key} <- cursor_key(cursor) do
      {:ok, %{filters | after: put_cursor_key(%{submitted_at: at, id: id}, key)}}
    end
  end

  defp put_cursor_key(cursor, nil), do: cursor
  defp put_cursor_key(cursor, key), do: Map.put(cursor, :question_key, key)

  defp cursor_moment(cursor) do
    case Map.get(cursor, :submitted_at) do
      %DateTime{} = at ->
        {:ok, at}

      other ->
        {:error,
         [
           after:
             {"carries %{given} as submitted_at, and a cursor's is a DateTime",
              [given: inspect(other)]}
         ]}
    end
  end

  defp cursor_id(cursor) do
    case Map.get(cursor, :id) do
      id when is_binary(id) and id != "" ->
        {:ok, id}

      other ->
        {:error,
         [
           after:
             {"carries %{given} as id, and a cursor's is the identifier of a row",
              [given: inspect(other)]}
         ]}
    end
  end

  defp cursor_key(cursor) do
    case Map.fetch(cursor, :question_key) do
      :error ->
        {:ok, nil}

      {:ok, key} when is_binary(key) ->
        if Key.valid?(key), do: {:ok, key}, else: bad_cursor_key(key)

      {:ok, other} ->
        bad_cursor_key(other)
    end
  end

  defp bad_cursor_key(given) do
    {:error,
     [
       after:
         {"carries %{given} as question_key, which is not a question key", [given: inspect(given)]}
     ]}
  end

  defp member(given, options) do
    {"must be one of %{options}", [options: options, given: inspect(given)]}
  end

  defp encoded(scope) do
    case Scope.encode(scope) do
      {:ok, bytes} -> {:ok, {:is, bytes}}
      {:error, {message, values}} -> {:error, [scope: {message, values}]}
    end
  end

  defp compare(:eq, stored, wanted), do: equal?(stored, wanted)
  defp compare(:ne, stored, wanted), do: not equal?(stored, wanted)
  defp compare(:lt, stored, wanted), do: order(stored, wanted) == :lt
  defp compare(:lte, stored, wanted), do: order(stored, wanted) in [:lt, :eq]
  defp compare(:gt, stored, wanted), do: order(stored, wanted) == :gt
  defp compare(:gte, stored, wanted), do: order(stored, wanted) in [:gt, :eq]

  # `1` and `1.0` are one number to PostgreSQL's `numeric` column and two terms
  # to Erlang's `==`, so the comparison is numeric where the column is.
  defp equal?(%Date{} = stored, %Date{} = wanted), do: Date.compare(stored, wanted) == :eq
  defp equal?(stored, wanted) when is_number(stored) and is_number(wanted), do: stored == wanted
  defp equal?(stored, wanted), do: stored === wanted

  defp order(%Date{} = stored, %Date{} = wanted), do: Date.compare(stored, wanted)

  defp order(stored, wanted) do
    cond do
      stored < wanted -> :lt
      stored > wanted -> :gt
      true -> :eq
    end
  end
end
