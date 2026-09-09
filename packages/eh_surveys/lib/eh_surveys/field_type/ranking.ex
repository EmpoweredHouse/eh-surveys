defmodule EhSurveys.FieldType.Ranking do
  @moduledoc """
  Options put in order. The answer is an array of values **in the respondent's
  order**, which is never sorted (`spec/canon-v1.md` §6.4.1).

  This is the mirror image of `EhSurveys.FieldType.SelectMany`, and the pair is
  normative: there, order carries no meaning and must be sorted away; here,
  order *is* the answer and sorting it would destroy the record. Applying
  either rule to the other type is a defect the conformance corpus catches.

  Configuration is `options` and `top_n`. With `top_n` unset a ranking must
  order every option; with `top_n` set the respondent ranks that many, which is
  what a "pick your top three, in order" question is.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> {:ok, ranking} = FieldType.Ranking.from_config(%{"options" => [
      ...>   %{"value" => "cost", "label" => "Cost"},
      ...>   %{"value" => "speed", "label" => "Speed"}
      ...> ]})
      iex> {:ok, value} = FieldType.cast(ranking, ["speed", "cost"])
      iex> FieldType.canonical_value(ranking, value)
      ["speed", "cost"]

      iex> alias EhSurveys.FieldType
      iex> {:ok, ranking} = FieldType.Ranking.from_config(%{"options" => [
      ...>   %{"value" => "cost", "label" => "Cost"},
      ...>   %{"value" => "speed", "label" => "Speed"}
      ...> ]})
      iex> FieldType.cast(ranking, ["speed"])
      {:error, {"must rank all %{count} options", [count: 2]}}

  """

  alias EhSurveys.FieldType.Config
  alias EhSurveys.FieldType.Option

  @enforce_keys [:options]

  defstruct options: nil, top_n: nil

  @type t :: %__MODULE__{options: [Option.t()], top_n: pos_integer() | nil}

  @doc "Builds the type from `questions.config`: `options`, `top_n`."
  @spec from_config(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def from_config(config) do
    with {:ok, options} <- Option.list(Map.get(config, "options")),
         {:ok, top_n} <- Config.integer(config, "top_n"),
         :ok <- within_options(top_n, options) do
      {:ok, %__MODULE__{options: options, top_n: top_n}}
    end
  end

  defp within_options(nil, _options), do: :ok

  defp within_options(top_n, options) when top_n > 0 and top_n <= length(options), do: :ok

  defp within_options(_top_n, options) do
    {:error, {"top_n must be between 1 and %{count}", [count: length(options)]}}
  end

  defimpl EhSurveys.FieldType do
    def guard_operators(_field), do: %{contains: [:string]}

    alias EhSurveys.FieldType.Option

    def config(field) do
      Config.pack([{"options", Config.options(field.options)}, {"top_n", field.top_n}])
    end

    def name(_field), do: "ranking"
    def solicits_answer?(_field), do: true
    def options(field), do: field.options

    def cast(field, values) when is_list(values) do
      known = Option.values(field.options)

      with :ok <- all_known(values, known),
           :ok <- no_duplicates(values),
           :ok <- counted(values, field, known) do
        {:ok, values}
      end
    end

    def cast(_field, _raw), do: {:error, {"is not a ranking", []}}

    # Never sorted. The order is the answer.
    def canonical_value(_field, values) when is_list(values), do: values

    defp all_known(values, known) do
      if Enum.all?(values, &(is_binary(&1) and &1 in known)) do
        :ok
      else
        {:error, {"ranks something that is not an option", []}}
      end
    end

    defp no_duplicates(values) do
      case values -- Enum.uniq(values) do
        [] -> :ok
        [value | _rest] -> {:error, {"ranks %{value} twice", [value: value]}}
      end
    end

    defp counted(values, %{top_n: nil}, known) do
      if length(values) == length(known) do
        :ok
      else
        {:error, {"must rank all %{count} options", [count: length(known)]}}
      end
    end

    defp counted(values, %{top_n: top_n}, _known) do
      if length(values) == top_n do
        :ok
      else
        {:error, {"must rank exactly %{count} options", [count: top_n]}}
      end
    end
  end
end
