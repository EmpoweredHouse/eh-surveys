defmodule EhSurveys.FieldType.Statement do
  @moduledoc """
  Text shown to the respondent that asks for nothing.

  It solicits no answer, so it never appears in `answers` (`spec/canon-v1.md`
  §6.4.2), and `presented` is the only outcome it may carry on the path
  (§6.6.0). Its text is the question's `label`, and any secondary text is the
  `hint` — both travel into the record, which is the point: a statement is
  usually the part of a consent form that has to be provable.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> FieldType.solicits_answer?(%FieldType.Statement{})
      false

      iex> alias EhSurveys.FieldType
      iex> FieldType.cast(%FieldType.Statement{}, "anything")
      {:error, {"%{type} solicits no answer", [type: "statement"]}}

  """

  defstruct []

  @type t :: %__MODULE__{}

  @doc "Builds the type from `questions.config`, which this type does not use."
  @spec from_config(map()) :: {:ok, t()}
  def from_config(_config), do: {:ok, %__MODULE__{}}

  defimpl EhSurveys.FieldType do
    def guard_operators(_field), do: %{}

    # The raise is the point: reaching it means a caller ignored
    # `solicits_answer?/1`, and Dialyzer noting that the function only ever
    # raises is agreement rather than a finding.
    @dialyzer {:nowarn_function, canonical_value: 2}

    def config(_field), do: %{}

    def name(_field), do: "statement"
    def solicits_answer?(_field), do: false
    def options(_field), do: nil

    def cast(_field, _raw), do: {:error, {"%{type} solicits no answer", [type: "statement"]}}

    def canonical_value(_field, _value) do
      raise ArgumentError,
            "statement solicits no answer; canon-v1 §6.4.2 forbids it in `answers`"
    end
  end
end
