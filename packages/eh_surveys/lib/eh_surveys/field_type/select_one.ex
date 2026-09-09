defmodule EhSurveys.FieldType.SelectOne do
  @moduledoc """
  One choice from a list. The answer is the chosen option's `value`
  (`spec/canon-v1.md` §6.4), a string.

  The value is recorded, and the **labels travel with it** into the payload
  (§6.5.2): a record that said `"opt_2"` and nothing else would be unprovable
  the moment somebody re-worded the option. Presentation order is part of the
  record too (§6.5.3): options retain the order supplied by the author.
  The library does not randomize questions or options.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> {:ok, select} = FieldType.SelectOne.from_config(%{"options" => [
      ...>   %{"value" => "yes", "label" => "Yes"},
      ...>   %{"value" => "no", "label" => "No"}
      ...> ]})
      iex> FieldType.cast(select, "no")
      {:ok, "no"}

      iex> alias EhSurveys.FieldType
      iex> {:ok, select} = FieldType.SelectOne.from_config(%{"options" => [
      ...>   %{"value" => "yes", "label" => "Yes"}
      ...> ]})
      iex> FieldType.cast(select, "maybe")
      {:error, {"is not one of the options", []}}

  """

  alias EhSurveys.FieldType.Option

  @enforce_keys [:options]

  defstruct [:options]

  @type t :: %__MODULE__{options: [Option.t()]}

  @doc "Builds the type from `questions.config`: `options`."
  @spec from_config(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def from_config(config) do
    with {:ok, options} <- Option.list(Map.get(config, "options")) do
      {:ok, %__MODULE__{options: options}}
    end
  end

  defimpl EhSurveys.FieldType do
    def guard_operators(_field),
      do: %{eq: [:string], ne: [:string], in: [:string], not_in: [:string]}

    alias EhSurveys.FieldType.Config
    alias EhSurveys.FieldType.Option

    def config(field), do: %{"options" => Config.options(field.options)}

    def name(_field), do: "select_one"
    def solicits_answer?(_field), do: true
    def options(field), do: field.options

    def cast(field, value) when is_binary(value) do
      if value in Option.values(field.options) do
        {:ok, value}
      else
        {:error, {"is not one of the options", []}}
      end
    end

    def cast(_field, _raw), do: {:error, {"is not one of the options", []}}

    def canonical_value(_field, value) when is_binary(value), do: value
  end
end
