defmodule EhSurveys.FieldType.Scale do
  @moduledoc """
  A rating on a bounded integer range. The answer is an integer
  (`spec/canon-v1.md` §6.4).

  Configuration is `min`, `max`, and optionally `min_label` and `max_label` —
  the words at the ends, which are what make a 1 mean something. Those labels
  are part of what the respondent saw; they reach the record through the
  question's `hint` or the surrounding text rather than through `options`,
  because a scale has no options (§6.5.4).

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> {:ok, scale} = FieldType.Scale.from_config(%{"min" => 1, "max" => 5})
      iex> FieldType.cast(scale, 4)
      {:ok, 4}

      iex> alias EhSurveys.FieldType
      iex> {:ok, scale} = FieldType.Scale.from_config(%{"min" => 1, "max" => 5})
      iex> FieldType.cast(scale, 4.5)
      {:error, {"is not a whole number", []}}

  """

  alias EhSurveys.FieldType.Config

  defstruct min: 1, max: 5, min_label: nil, max_label: nil

  @type t :: %__MODULE__{
          min: integer(),
          max: integer(),
          min_label: String.t() | nil,
          max_label: String.t() | nil
        }

  @doc """
  Builds the type from `questions.config`: `min`, `max`, `min_label`,
  `max_label`. The bounds default to 1 and 5.
  """
  @spec from_config(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def from_config(config) do
    with {:ok, min} <- Config.integer(config, "min"),
         {:ok, max} <- Config.integer(config, "max"),
         {:ok, min_label} <- Config.string(config, "min_label"),
         {:ok, max_label} <- Config.string(config, "max_label"),
         min = min || 1,
         max = max || 5,
         :ok <- Config.ordered(min, max, "min", "max") do
      {:ok, %__MODULE__{min: min, max: max, min_label: min_label, max_label: max_label}}
    end
  end

  defimpl EhSurveys.FieldType do
    def guard_operators(_field),
      do: %{
        eq: [:integer],
        ne: [:integer],
        lt: [:integer],
        lte: [:integer],
        gt: [:integer],
        gte: [:integer],
        in: [:integer],
        not_in: [:integer]
      }

    alias EhSurveys.Validator

    def config(field) do
      Config.pack([
        {"min", field.min},
        {"max", field.max},
        {"min_label", field.min_label},
        {"max_label", field.max_label}
      ])
    end

    def name(_field), do: "scale"
    def solicits_answer?(_field), do: true
    def options(_field), do: nil

    def cast(field, value) when is_integer(value) do
      case Validator.range(value, min: field.min, max: field.max) do
        :ok -> {:ok, value}
        {:error, error} -> {:error, error}
      end
    end

    def cast(_field, value) when is_number(value), do: {:error, {"is not a whole number", []}}
    def cast(_field, _raw), do: {:error, {"is not a number", []}}

    def canonical_value(_field, value) when is_integer(value), do: value
  end
end
