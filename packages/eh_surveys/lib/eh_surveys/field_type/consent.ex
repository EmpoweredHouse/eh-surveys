defmodule EhSurveys.FieldType.Consent do
  @moduledoc """
  A consent: the same `true` or `false` as a boolean (`spec/canon-v1.md` §6.4),
  and a different thing to have in a record.

  It is a separate type rather than a boolean with a label because the record
  says what it was. A reader six years later can tell "did you understand the
  procedure" from "do you consent to it", and a query for consents does not
  have to guess from wording.

  Declining is a legitimate answer and produces `false`. What makes a consent
  compulsory is its gate — `:blocking` — not this type.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> FieldType.cast(%FieldType.Consent{}, false)
      {:ok, false}

      iex> alias EhSurveys.FieldType
      iex> FieldType.cast(%FieldType.Consent{}, "accepted")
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

    def name(_field), do: "consent"
    def solicits_answer?(_field), do: true
    def options(_field), do: nil

    def cast(_field, value) when is_boolean(value), do: {:ok, value}
    def cast(_field, "true"), do: {:ok, true}
    def cast(_field, "false"), do: {:ok, false}
    def cast(_field, _raw), do: {:error, {"is not true or false", []}}

    def canonical_value(_field, value) when is_boolean(value), do: value
  end
end
