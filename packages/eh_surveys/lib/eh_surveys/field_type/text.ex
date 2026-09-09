defmodule EhSurveys.FieldType.Text do
  @moduledoc """
  A single line of free text. The answer is a string (`spec/canon-v1.md` §6.4).

  Configuration is `min_length`, `max_length` — both in graphemes — and
  `pattern`, the **source** of a regular expression the whole value must match.
  The source rather than a compiled `Regex`, because a definition is stored,
  hashed and compared and a compiled pattern is a reference into the running
  virtual machine; `EhSurveys.Validator.pattern/2` says the rest. Options go
  inside the source: `(?i)abc`.

  The value is stored exactly as it arrived: no trimming, no case folding, no
  normalisation. Altering a respondent's text before recording it would make
  the record say something the respondent did not write. Unicode normalisation
  to NFC is applied at **encoding** time (§3.4.2), where it is a property of
  the byte format rather than an edit to the content.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> {:ok, text} = FieldType.Text.from_config(%{"max_length" => 8})
      iex> FieldType.cast(text, "hello")
      {:ok, "hello"}

      iex> alias EhSurveys.FieldType
      iex> {:ok, text} = FieldType.Text.from_config(%{"max_length" => 3})
      iex> FieldType.cast(text, "hello")
      {:error, {"is longer than %{max} characters", [max: 3]}}

  """

  alias EhSurveys.FieldType.Config

  defstruct min_length: nil, max_length: nil, pattern: nil

  @type t :: %__MODULE__{
          min_length: non_neg_integer() | nil,
          max_length: pos_integer() | nil,
          pattern: String.t() | nil
        }

  @doc """
  Builds the type from `questions.config`: `min_length`, `max_length`,
  `pattern`.
  """
  @spec from_config(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def from_config(config) do
    with {:ok, min} <- Config.integer(config, "min_length"),
         {:ok, max} <- Config.integer(config, "max_length"),
         {:ok, pattern} <- Config.pattern(config, "pattern"),
         :ok <- Config.ordered(min, max, "min_length", "max_length") do
      {:ok, %__MODULE__{min_length: min, max_length: max, pattern: pattern}}
    end
  end

  defimpl EhSurveys.FieldType do
    def guard_operators(_field),
      do: %{eq: [:string], ne: [:string], in: [:string], not_in: [:string]}

    alias EhSurveys.Validator

    def config(field) do
      Config.pack([
        {"min_length", field.min_length},
        {"max_length", field.max_length},
        {"pattern", field.pattern}
      ])
    end

    def name(_field), do: "text"
    def solicits_answer?(_field), do: true
    def options(_field), do: nil

    def cast(field, value) when is_binary(value) do
      with :ok <- Validator.length(value, min: field.min_length, max: field.max_length),
           :ok <- Validator.pattern(value, field.pattern) do
        {:ok, value}
      end
    end

    def cast(_field, _raw), do: {:error, {"is not text", []}}

    def canonical_value(_field, value) when is_binary(value), do: value
  end
end
