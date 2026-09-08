defmodule EhSurveys.Canonical.Error do
  @moduledoc """
  A rejection by the canonical encoder, naming the clause it enforces.

  `spec/canon-v1.md` §2.4: every rejection in that document is a hard error,
  never a warning and never a coercion. An encoder that quietly approximated an
  input it could not represent would produce bytes nobody can verify, so this
  is raised rather than returned.

  The clause is part of the message on purpose. "not encodable" sends a reader
  to the source; "§3.2.5: 9007199254740992 exceeds the largest exactly
  representable integer" sends them to the rule.
  """

  defexception [:message, :clause]

  @type t :: %__MODULE__{message: String.t(), clause: String.t()}

  @doc """
  Raises with a clause reference and a description.

  ## Examples

      iex> EhSurveys.Canonical.Error.raise!("3.2.5", "9007199254740992 exceeds the bound")
      ** (EhSurveys.Canonical.Error) canon-v1 §3.2.5: 9007199254740992 exceeds the bound

  """
  @spec raise!(String.t(), String.t()) :: no_return()
  def raise!(clause, description) do
    raise __MODULE__,
      clause: clause,
      message: "canon-v1 §#{clause}: #{description}"
  end
end
