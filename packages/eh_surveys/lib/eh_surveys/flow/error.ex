defmodule EhSurveys.Flow.Error do
  @moduledoc """
  The one condition in `spec/flow-v1.md` that must be raised rather than
  returned: §5.3.4.

  A guard whose literal cannot be compared with the answer it references is
  rejected when the graph is compiled (§4.3.1), so by the time a guard is
  evaluated the comparison is defined. If one is encountered anyway the clause
  is explicit: an implementation **MUST** raise, and **MUST NOT** return
  `unknown` or `false`. Either of those would silently produce a path, and a
  path nobody can reproduce is the failure this specification exists to
  prevent.

  It is therefore not a validation failure of the caller's data — every input
  a caller supplies is checked and answered with `{:error, errors}` — but a
  broken invariant, which is what an exception is for. `EhSurveys.Flow` says so
  on every function that can reach it.

  The clause is part of the message for the reason `EhSurveys.Canonical.Error`
  gives: a message naming the rule sends a reader to the rule.
  """

  defexception [:message, :clause]

  @type t :: %__MODULE__{message: String.t(), clause: String.t()}

  @doc """
  Raises with a clause reference and a description.

  ## Examples

      iex> EhSurveys.Flow.Error.raise!("5.3.4", ~s(gte against "yes" is undefined))
      ** (EhSurveys.Flow.Error) flow-v1 §5.3.4: gte against "yes" is undefined

  """
  @spec raise!(String.t(), String.t()) :: no_return()
  def raise!(clause, description) do
    raise __MODULE__,
      clause: clause,
      message: "flow-v1 §#{clause}: #{description}"
  end
end
