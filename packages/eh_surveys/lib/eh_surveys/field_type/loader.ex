defmodule EhSurveys.FieldType.Loader do
  @moduledoc """
  Turning a stored row back into a field-type struct.

  This is the one unavoidable registry in the design, and it exists for a
  reason that dispatch cannot solve: a definition arrives from a database as
  **data**. `"select_one"` and a `config` map have to become a struct before
  any protocol can dispatch on anything. Everything after that point is
  protocol dispatch with no table in the middle.

  A host adds a type by implementing this behaviour — one callback — and
  passing its module to `load/2`. It does not register anything with the
  library, and the library holds no mutable state.

  ## The built-in names are reserved

  `load/2` consults the fifteen specified types first, and a host loader is
  asked only about names they do not claim. A stored record names its type
  forever, so if a host could shadow `"text"`, the meaning of an existing
  record would depend on which host happened to read it. Reserving the names
  costs a host nothing: a new type gets a new name.

  ## Examples

      iex> EhSurveys.FieldType.Loader.load(%{"type" => "boolean", "config" => %{}})
      {:ok, %EhSurveys.FieldType.Boolean{}}

      iex> EhSurveys.FieldType.Loader.load(%{"type" => "carrier_pigeon", "config" => %{}})
      {:error, {"unknown field type %{type}", [type: "carrier_pigeon"]}}

  """

  alias EhSurveys.FieldType

  @built_in %{
    "attachment" => FieldType.Attachment,
    "boolean" => FieldType.Boolean,
    "consent" => FieldType.Consent,
    "date" => FieldType.Date,
    "grid" => FieldType.Grid,
    "long_text" => FieldType.LongText,
    "number" => FieldType.Number,
    "ranking" => FieldType.Ranking,
    "scale" => FieldType.Scale,
    "select_many" => FieldType.SelectMany,
    "select_one" => FieldType.SelectOne,
    "signature" => FieldType.Signature,
    "statement" => FieldType.Statement,
    "text" => FieldType.Text,
    "time" => FieldType.Time
  }

  # `canon-v1` §6.4.2: a statement solicits nothing and a signature's geometry
  # is recorded in `ink`, so neither contributes a member to `answers`.
  @value_less ~w(signature statement)

  # Where a stored type's option rows belong in its configuration. Keyed by
  # name rather than by struct because reconstruction has no struct yet: rows
  # arrive from a table, and the configuration has to be assembled before
  # anything can be loaded from it. The eleven types with no options declare
  # the empty map, which is a different answer from `:unknown` — it says the
  # type is known and owns no option group.
  @option_keys %{
    "attachment" => %{},
    "boolean" => %{},
    "consent" => %{},
    "date" => %{},
    "grid" => %{choice: "columns", row: "rows"},
    "long_text" => %{},
    "number" => %{},
    "ranking" => %{choice: "options"},
    "scale" => %{},
    "select_many" => %{choice: "options"},
    "select_one" => %{choice: "options"},
    "signature" => %{},
    "statement" => %{},
    "text" => %{},
    "time" => %{}
  }

  @typedoc """
  What a loader answers: the struct, `:unknown` when the name is not its
  business, or the reason a configuration it does recognise is malformed.
  """
  @type result :: {:ok, struct()} | :unknown | {:error, {String.t(), keyword()}}

  @typedoc """
  Which configuration key each normalised option group is read back from.
  `:choice` is the choice set a respondent picks from, and `:row` is the set of
  things being asked about — a grid's rows. Those are the only two groups
  `question_options` can hold, so a type declaring a third would not be
  storable.
  """
  @type option_keys :: %{optional(:choice) => String.t(), optional(:row) => String.t()}

  @doc """
  Builds a field type from a stored row: `%{"type" => name, "config" => map}`.

  Answer `:unknown` for a name this loader does not own, so that the next
  loader is asked. Answering with an error instead would stop the chain and
  claim a name that is not yours.
  """
  @callback from_row(map()) :: result()

  @doc """
  Where this loader's types keep their option groups, or `:unknown` for a name
  it does not own.

  Optional. A loader that does not implement it keeps its options inside
  `questions.config`, which round-trips and needs no library change; declaring
  the groups instead normalises them into `question_options` rows, so a
  selection can be projected and an option a definition never offered cannot be
  recorded against it.
  """
  @callback option_keys(String.t()) :: option_keys() | :unknown

  @optional_callbacks option_keys: 1

  @doc """
  The fifteen specified type names, sorted.

  ## Examples

      iex> "select_many" in EhSurveys.FieldType.Loader.built_in()
      true

  """
  @spec built_in() :: [String.t()]
  def built_in, do: Map.keys(@built_in) |> Enum.sort()

  @doc """
  Where a stored type keeps its option groups, consulting the built-in names
  first and then each host loader that declares any.

  `:unknown` means no loader claimed the name, and a caller normalising rows
  then leaves the type's options in its configuration.

  ## Examples

      iex> EhSurveys.FieldType.Loader.option_keys("grid")
      {:ok, %{choice: "columns", row: "rows"}}

      iex> EhSurveys.FieldType.Loader.option_keys("number")
      {:ok, %{}}

      iex> EhSurveys.FieldType.Loader.option_keys("carrier_pigeon")
      :unknown

  """
  @spec option_keys(String.t(), [module()]) :: {:ok, option_keys()} | :unknown
  def option_keys(name, loaders \\ [])

  def option_keys(name, loaders) when is_binary(name) do
    case Map.fetch(@option_keys, name) do
      {:ok, keys} -> {:ok, keys}
      :error -> ask_option_keys(loaders, name)
    end
  end

  defp ask_option_keys([], _name), do: :unknown

  defp ask_option_keys([loader | rest], name) do
    if Code.ensure_loaded?(loader) and function_exported?(loader, :option_keys, 1) do
      case loader.option_keys(name) do
        keys when is_map(keys) -> {:ok, keys}
        :unknown -> ask_option_keys(rest, name)
      end
    else
      ask_option_keys(rest, name)
    end
  end

  @doc "Resolves a built-in type's guard declaration without requiring a question configuration."
  @spec guard_operators(term()) :: {:ok, map()} | :unknown
  def guard_operators(name) do
    case Map.fetch(@built_in, name) do
      {:ok, module} -> {:ok, FieldType.guard_operators(struct(module))}
      :error -> :unknown
    end
  end

  @doc """
  Whether a type **name** contributes a value to `answers` at all.

  The same question `EhSurveys.FieldType.solicits_answer?/1` answers about a
  struct, asked of the name a stored row carries. It exists because a flow
  graph works in names — `EhSurveys.Flow.Node` holds one so that a guard can be
  checked against `flow-v1` §4.3.1 — and pruning at completion needs the answer
  before anything has been loaded into a struct (`canon-v1` §6.4.2).

  A name this registry does not own is assumed to solicit a value, because a
  host type that solicits nothing is the rare case and the record it would
  produce is caught by `EhSurveys.Submission.complete/2` either way. The two
  answers are asserted to agree for all fifteen built-in types by a test.

  ## Examples

      iex> EhSurveys.FieldType.Loader.solicits_value?("signature")
      false

      iex> EhSurveys.FieldType.Loader.solicits_value?("select_many")
      true

  """
  @spec solicits_value?(String.t()) :: boolean()
  def solicits_value?(name) when is_binary(name), do: name not in @value_less

  @doc """
  Loads a field type from a stored row, consulting the built-in types first and
  then each host loader in order.

  Fails with the name it could not place and the names it knows, because the
  realistic cause is a typo or a host loader that was not passed in — and an
  error saying only "unknown type" leaves the reader to guess which.
  """
  @spec load(map(), [module()]) :: {:ok, struct()} | {:error, {String.t(), keyword()}}
  def load(row, loaders \\ [])

  def load(%{"type" => type} = row, loaders) when is_binary(type) do
    case Map.fetch(@built_in, type) do
      {:ok, module} -> module.from_config(config(row))
      :error -> ask(loaders, row, type)
    end
  end

  def load(_row, _loaders) do
    {:error, {"a stored field type is %{shape}", [shape: ~s(%{"type" => name, "config" => map})]}}
  end

  defp ask([], _row, type) do
    {:error, {"unknown field type %{type}", [type: type]}}
  end

  defp ask([loader | rest], row, type) do
    case loader.from_row(row) do
      {:ok, field} -> {:ok, field}
      {:error, error} -> {:error, error}
      :unknown -> ask(rest, row, type)
    end
  end

  defp config(row) do
    case Map.get(row, "config") do
      config when is_map(config) -> config
      _absent -> %{}
    end
  end
end
