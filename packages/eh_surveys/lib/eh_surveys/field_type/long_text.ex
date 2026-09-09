defmodule EhSurveys.FieldType.LongText do
  @moduledoc """
  Free text over several lines. The answer is a string (`spec/canon-v1.md`
  §6.4), and the difference from `EhSurveys.FieldType.Text` is presentational —
  a textarea rather than an input — which is why it is a distinct type name in
  the record rather than a flag in `config`.

  Configuration is `min_length` and `max_length`, in graphemes. There is no
  `pattern`: a rule that a paragraph must match a regular expression end to end
  is a rule that will be wrong, and a host that genuinely wants one adds its
  own type.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> {:ok, long} = FieldType.LongText.from_config(%{"min_length" => 10})
      iex> FieldType.cast(long, "a sentence that is long enough")
      {:ok, "a sentence that is long enough"}

      iex> alias EhSurveys.FieldType
      iex> {:ok, long} = FieldType.LongText.from_config(%{"min_length" => 10})
      iex> FieldType.cast(long, "too short")
      {:error, {"is shorter than %{min} characters", [min: 10]}}

  """

  alias EhSurveys.FieldType.Config

  defstruct min_length: nil, max_length: nil

  @type t :: %__MODULE__{min_length: non_neg_integer() | nil, max_length: pos_integer() | nil}

  @doc "Builds the type from `questions.config`: `min_length`, `max_length`."
  @spec from_config(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def from_config(config) do
    with {:ok, min} <- Config.integer(config, "min_length"),
         {:ok, max} <- Config.integer(config, "max_length"),
         :ok <- Config.ordered(min, max, "min_length", "max_length") do
      {:ok, %__MODULE__{min_length: min, max_length: max}}
    end
  end

  defimpl EhSurveys.FieldType do
    def guard_operators(_field),
      do: %{eq: [:string], ne: [:string], in: [:string], not_in: [:string]}

    alias EhSurveys.Validator

    def config(field) do
      Config.pack([{"min_length", field.min_length}, {"max_length", field.max_length}])
    end

    def name(_field), do: "long_text"
    def solicits_answer?(_field), do: true
    def options(_field), do: nil

    def cast(field, value) when is_binary(value) do
      case Validator.length(value, min: field.min_length, max: field.max_length) do
        :ok -> {:ok, value}
        {:error, error} -> {:error, error}
      end
    end

    def cast(_field, _raw), do: {:error, {"is not text", []}}

    def canonical_value(_field, value) when is_binary(value), do: value
  end
end
