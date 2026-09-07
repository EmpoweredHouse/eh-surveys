defmodule EhSurveys do
  @moduledoc """
  Surveys and forms: versioned definitions, answer-driven branching, and an
  optional tier of evidentiary guarantees on top.

  Pre-alpha. Definitions and the assurance ladder exist —
  `EhSurveys.Definition`, `EhSurveys.Assurance`, `EhSurveys.Gate`,
  `EhSurveys.Config`. Nothing that produces a record does: the canonical
  encoding and the flow evaluator are specified and frozen, and not yet
  implemented.

  The specifications this package must satisfy were written first, and live
  outside it:

    * `spec/canon-v1.md` — the canonical byte encoding, frozen on publication
    * `spec/flow-v1.md` — branching graph semantics and path recording
    * `spec/vectors/` — the conformance corpus, executed by this suite and by
      the JavaScript client's suite against the same fixtures

  See `IMPLEMENTATION.md` at the repository root for the current milestone.
  """

  @doc """
  The version of this package.

  ## Examples

      iex> is_binary(EhSurveys.version())
      true

  """
  @spec version() :: String.t()
  def version, do: Application.spec(:eh_surveys, :vsn) |> to_string()
end
