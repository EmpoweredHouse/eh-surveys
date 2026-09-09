defmodule EhSurveys.FieldType.Signature do
  @moduledoc """
  A handwritten signature. It produces no entry in `answers`: the geometry goes
  to `ink` (`spec/canon-v1.md` §6.4.2, §6.7), keyed by the same question key.

  What is captured is **geometry only** — normalised coordinate pairs, plus the
  integer dimensions of the surface so the aspect ratio can be reproduced. No
  pressure, no per-sample timing, no velocity, no tilt: the dispute those data
  would answer is not the dispute that occurs, and collecting them to identify
  a person raises a data-protection question with no offsetting benefit
  (§6.7.4). Capturing and reducing the geometry arrives with `M12`.

  A signature question is what a definition needs at `:signed` and above. What
  it does *not* establish is who drew it — that is the host's identity process,
  recorded as `identity_method`.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> FieldType.solicits_answer?(%FieldType.Signature{})
      false

      iex> alias EhSurveys.FieldType
      iex> FieldType.cast(%FieldType.Signature{}, "scribble")
      {:error, {"%{type} solicits no answer", [type: "signature"]}}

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

    def name(_field), do: "signature"
    def solicits_answer?(_field), do: false
    def options(_field), do: nil

    def cast(_field, _raw), do: {:error, {"%{type} solicits no answer", [type: "signature"]}}

    def canonical_value(_field, _value) do
      raise ArgumentError,
            "signature has no answer value; its geometry is in `ink`, canon-v1 §6.7"
    end
  end
end
