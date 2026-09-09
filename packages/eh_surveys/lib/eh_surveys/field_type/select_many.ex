defmodule EhSurveys.FieldType.SelectMany do
  @moduledoc """
  Any number of choices from a list. The answer is an array of the chosen
  options' values, **sorted** (`spec/canon-v1.md` §6.4.1).

  The sort is normative and it is the reason this type and
  `EhSurveys.FieldType.Ranking` cannot share an implementation. Selection order
  carries no meaning, so two encodings of the same answer would otherwise
  produce two different digests — the same answer, unequal proofs. Sorting is
  by **byte order** of the values (§4.1.3), never a locale-aware comparison.

  A respondent's own order is not lost by accident; it is discarded on purpose,
  because it is not part of the answer. Where order *is* the answer, the type
  is `ranking`.

  Configuration is `options`, `min_selected` and `max_selected`.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> {:ok, select} = FieldType.SelectMany.from_config(%{"options" => [
      ...>   %{"value" => "cough", "label" => "Cough"},
      ...>   %{"value" => "ache", "label" => "Ache"},
      ...>   %{"value" => "fever", "label" => "Fever"}
      ...> ]})
      iex> {:ok, value} = FieldType.cast(select, ["fever", "ache"])
      iex> FieldType.canonical_value(select, value)
      ["ache", "fever"]

      iex> alias EhSurveys.FieldType
      iex> {:ok, select} = FieldType.SelectMany.from_config(%{
      ...>   "options" => [%{"value" => "a", "label" => "A"}],
      ...>   "min_selected" => 1
      ...> })
      iex> FieldType.cast(select, [])
      {:error, {"needs at least %{min} selected", [min: 1]}}

  """

  alias EhSurveys.FieldType.Config
  alias EhSurveys.FieldType.Option

  @enforce_keys [:options]

  defstruct options: nil, min_selected: nil, max_selected: nil

  @type t :: %__MODULE__{
          options: [Option.t()],
          min_selected: non_neg_integer() | nil,
          max_selected: pos_integer() | nil
        }

  @doc """
  Builds the type from `questions.config`: `options`, `min_selected`,
  `max_selected`.

  Both counts are checked against the number of options, the same way
  `EhSurveys.FieldType.Ranking` checks `top_n`. A `min_selected` above the
  option count is a question no answer can satisfy, and the respondent should
  not be the one who discovers that.
  """
  @spec from_config(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def from_config(config) do
    with {:ok, options} <- Option.list(Map.get(config, "options")),
         {:ok, min} <- Config.integer(config, "min_selected"),
         {:ok, max} <- Config.integer(config, "max_selected"),
         :ok <- Config.ordered(min, max, "min_selected", "max_selected"),
         :ok <- within_options("min_selected", min, 0, options),
         :ok <- within_options("max_selected", max, 1, options) do
      {:ok, %__MODULE__{options: options, min_selected: min, max_selected: max}}
    end
  end

  defp within_options(_key, nil, _floor, _options), do: :ok

  defp within_options(key, count, floor, options) do
    if count >= floor and count <= length(options) do
      :ok
    else
      {:error,
       {"%{key} must be between %{floor} and %{count}",
        [key: key, floor: floor, count: length(options)]}}
    end
  end

  defimpl EhSurveys.FieldType do
    def guard_operators(_field), do: %{contains: [:string]}

    alias EhSurveys.FieldType.Option

    def config(field) do
      Config.pack([
        {"options", Config.options(field.options)},
        {"min_selected", field.min_selected},
        {"max_selected", field.max_selected}
      ])
    end

    def name(_field), do: "select_many"
    def solicits_answer?(_field), do: true
    def options(field), do: field.options

    def cast(field, values) when is_list(values) do
      known = Option.values(field.options)

      with :ok <- all_strings(values),
           :ok <- no_duplicates(values),
           :ok <- all_known(values, known),
           :ok <- counted(values, field) do
        {:ok, values}
      end
    end

    def cast(_field, _raw), do: {:error, {"is not a list of options", []}}

    # Sorted here rather than at encoding time, so that everything downstream —
    # a digest, a comparison between two fills, a delta — sees one order.
    def canonical_value(_field, values) when is_list(values), do: Enum.sort(values)

    defp all_strings(values) do
      if Enum.all?(values, &is_binary/1) do
        :ok
      else
        {:error, {"is not a list of options", []}}
      end
    end

    defp no_duplicates(values) do
      case values -- Enum.uniq(values) do
        [] -> :ok
        [value | _rest] -> {:error, {"selects %{value} twice", [value: value]}}
      end
    end

    defp all_known(values, known) do
      case Enum.reject(values, &(&1 in known)) do
        [] -> :ok
        [value | _rest] -> {:error, {"%{value} is not one of the options", [value: value]}}
      end
    end

    defp counted(values, field) do
      count = length(values)

      cond do
        is_integer(field.min_selected) and count < field.min_selected ->
          {:error, {"needs at least %{min} selected", [min: field.min_selected]}}

        is_integer(field.max_selected) and count > field.max_selected ->
          {:error, {"allows at most %{max} selected", [max: field.max_selected]}}

        true ->
          :ok
      end
    end
  end
end
