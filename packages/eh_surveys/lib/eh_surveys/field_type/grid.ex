defmodule EhSurveys.FieldType.Grid do
  @moduledoc """
  The same set of choices asked of several rows. The answer is an object
  mapping a **row key** — a key per `spec/canon-v1.md` §5.1 — to a
  `select_one` or a `select_many` value (§6.4).

  Configuration is `rows`, `columns` and `mode`. Rows are options whose values
  are keys, because they become member names in the payload and member names
  are ordered and compared as bytes (§4.1.3); columns are ordinary options.
  `mode` is `select_one` or `select_many`, and in `select_many` each row's
  values are sorted for the reason in `EhSurveys.FieldType.SelectMany`.

  Only answered rows appear. A row a respondent left alone is absent rather
  than null, which is what keeps "not answered" distinct from "answered with
  nothing" — the same distinction the path draws for whole questions.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> {:ok, grid} = FieldType.Grid.from_config(%{
      ...>   "rows" => [%{"value" => "morning", "label" => "Morning"}],
      ...>   "columns" => [%{"value" => "yes", "label" => "Yes"}]
      ...> })
      iex> FieldType.cast(grid, %{"morning" => "yes"})
      {:ok, %{"morning" => "yes"}}

      iex> alias EhSurveys.FieldType
      iex> {:ok, grid} = FieldType.Grid.from_config(%{
      ...>   "rows" => [%{"value" => "morning", "label" => "Morning"}],
      ...>   "columns" => [%{"value" => "yes", "label" => "Yes"}]
      ...> })
      iex> FieldType.cast(grid, %{"evening" => "yes"})
      {:error, {"%{row} is not a row", [row: "evening"]}}

  """

  alias EhSurveys.FieldType.Option
  alias EhSurveys.Key

  @modes [:select_one, :select_many]

  @enforce_keys [:rows, :columns]

  defstruct rows: nil, columns: nil, mode: :select_one

  @type mode :: :select_one | :select_many

  @type t :: %__MODULE__{rows: [Option.t()], columns: [Option.t()], mode: mode()}

  @doc "The two modes a grid may be asked in."
  @spec modes() :: [mode()]
  def modes, do: @modes

  @doc "Builds the type from `questions.config`: `rows`, `columns`, `mode`."
  @spec from_config(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def from_config(config) do
    with {:ok, rows} <- Option.list(Map.get(config, "rows")),
         :ok <- row_keys(rows),
         {:ok, columns} <- Option.list(Map.get(config, "columns")),
         {:ok, mode} <- mode(Map.get(config, "mode")) do
      {:ok, %__MODULE__{rows: rows, columns: columns, mode: mode}}
    end
  end

  defp row_keys(rows) do
    case Enum.reject(Option.values(rows), &Key.valid?/1) do
      [] ->
        :ok

      [value | _rest] ->
        {:error, {"row %{value} must match %{pattern}", [value: value, pattern: Key.pattern()]}}
    end
  end

  defp mode(nil), do: {:ok, :select_one}
  defp mode("select_one"), do: {:ok, :select_one}
  defp mode("select_many"), do: {:ok, :select_many}
  defp mode(:select_one), do: {:ok, :select_one}
  defp mode(:select_many), do: {:ok, :select_many}
  defp mode(_other), do: {:error, {"mode must be one of %{modes}", [modes: @modes]}}

  defimpl EhSurveys.FieldType do
    def guard_operators(_field), do: %{contains: [:string]}

    alias EhSurveys.FieldType.Config
    alias EhSurveys.FieldType.Option

    def config(field) do
      %{
        "rows" => Config.options(field.rows),
        "columns" => Config.options(field.columns),
        "mode" => Atom.to_string(field.mode)
      }
    end

    def name(_field), do: "grid"
    def solicits_answer?(_field), do: true

    # The columns are what the respondent chose from; the rows are what was
    # asked. §6.5's `options` is the choice set, so it is the columns.
    def options(field), do: field.columns

    def cast(field, value) when is_map(value) and not is_struct(value) do
      rows = Option.values(field.rows)
      columns = Option.values(field.columns)

      Enum.reduce_while(value, {:ok, %{}}, fn {row, answer}, {:ok, acc} ->
        case cast_row(row, answer, rows, columns, field.mode) do
          {:ok, cast} -> {:cont, {:ok, Map.put(acc, row, cast)}}
          {:error, error} -> {:halt, {:error, error}}
        end
      end)
    end

    def cast(_field, _raw), do: {:error, {"is not a grid of answers", []}}

    # Each row of a `select_many` grid is sorted for the reason `select_many`
    # itself is: the order of a set of selections carries no meaning, so two
    # encodings of one answer would otherwise digest differently. A
    # `select_one` grid holds one value per row and is already canonical.
    def canonical_value(%{mode: :select_many}, value) when is_map(value) do
      Map.new(value, fn {row, values} -> {row, Enum.sort(values)} end)
    end

    def canonical_value(_field, value) when is_map(value), do: value

    defp cast_row(row, answer, rows, columns, mode) do
      if row in rows do
        cast_answer(answer, columns, mode)
      else
        {:error, {"%{row} is not a row", [row: row]}}
      end
    end

    defp cast_answer(answer, columns, :select_one) when is_binary(answer) do
      if answer in columns do
        {:ok, answer}
      else
        {:error, {"%{value} is not a column", [value: answer]}}
      end
    end

    defp cast_answer(answers, columns, :select_many) when is_list(answers) do
      cond do
        not Enum.all?(answers, &(is_binary(&1) and &1 in columns)) ->
          {:error, {"selects something that is not a column", []}}

        answers -- Enum.uniq(answers) != [] ->
          {:error, {"selects a column twice", []}}

        true ->
          {:ok, answers}
      end
    end

    defp cast_answer(_answer, _columns, mode) do
      {:error,
       {"a %{mode} row takes %{shape}",
        [mode: mode, shape: if(mode == :select_one, do: "one value", else: "a list of values")]}}
    end
  end
end
