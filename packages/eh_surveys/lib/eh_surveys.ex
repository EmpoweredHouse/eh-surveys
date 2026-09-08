defmodule EhSurveys do
  @moduledoc """
  Surveys and forms: versioned definitions, answer-driven branching, and an
  optional tier of evidentiary guarantees on top.

  Pre-alpha, and pure: structs and functions, no database, no processes, no
  I/O. A record can be produced and verified — `EhSurveys.Definition`,
  `EhSurveys.Draft`, `EhSurveys.Flow`, `EhSurveys.Submission`,
  `EhSurveys.Canonical.V1`, `EhSurveys.Integrity` — and both frozen
  specifications are satisfied by their conformance corpus. Storing a record,
  authorising a fill and rendering one are not here yet.

  The specifications this package must satisfy were written first, and live
  outside it:

    * `spec/canon-v1.md` — the canonical byte encoding, frozen on publication
    * `spec/flow-v1.md` — branching graph semantics and path recording
    * `spec/vectors/` — the conformance corpus, executed by this suite and by
      the JavaScript client's suite against the same fixtures

  See `IMPLEMENTATION.md` at the repository root for the current milestone.
  """

  # Read at compile time rather than from the application environment:
  # `Application.spec/2` answers `nil` for an application that has not been
  # loaded — inside a release before it starts, or from an escript — and
  # `to_string(nil)` is an empty string, which is the least useful thing a
  # version function can return to somebody filing a bug report.
  @version Mix.Project.config()[:version]

  @doc """
  The version of this package, as compiled.

  ## Examples

      iex> EhSurveys.version() =~ ~r/^\\d+\\.\\d+\\.\\d+/
      true

  """
  @spec version() :: String.t()
  def version, do: @version
end
