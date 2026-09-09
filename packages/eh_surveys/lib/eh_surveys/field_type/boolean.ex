defmodule EhSurveys.FieldType.Boolean do
  @moduledoc """
  A yes-or-no question. The answer is `true` or `false` (`spec/canon-v1.md`
  §6.4).

  It accepts booleans and the two strings that are unambiguously their names.
  Everything else a medium might deliver — "y", "yeah", a tapped button's
  payload — is that medium's `EhSurveys.Channel.normalize/2` to translate,
  which is what keeps *N* types and *M* media at *N + M*.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> FieldType.cast(%FieldType.Boolean{}, "true")
      {:ok, true}

      iex> alias EhSurveys.FieldType
      iex> FieldType.cast(%FieldType.Boolean{}, "yes")
      {:error, {"is not true or false", []}}

  """

  defstruct []

  @type t :: %__MODULE__{}

  @doc "Builds the type from `questions.config`, which this type does not use."
  @spec from_config(map()) :: {:ok, t()}
  def from_config(_config), do: {:ok, %__MODULE__{}}

  defimpl EhSurveys.FieldType do
    def guard_operators(_field), do: %{eq: [:boolean], ne: [:boolean]}

    def config(_field), do: %{}

    def name(_field), do: "boolean"
    def solicits_answer?(_field), do: true
    def options(_field), do: nil

    def cast(_field, value) when is_boolean(value), do: {:ok, value}
    def cast(_field, "true"), do: {:ok, true}
    def cast(_field, "false"), do: {:ok, false}
    def cast(_field, _raw), do: {:error, {"is not true or false", []}}

    def canonical_value(_field, value) when is_boolean(value), do: value
  end
end
