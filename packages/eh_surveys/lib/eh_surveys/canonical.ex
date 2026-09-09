defmodule EhSurveys.Canonical do
  @moduledoc """
  Which canonical encodings this release implements.

  One function, and it exists so that "can this release encode a record naming
  `canon-v2`?" has exactly one answer. `EhSurveys.Submission.load/1` asks it
  before re-encoding a stored projection, and `EhSurveys.Verification` asks it
  before reporting whether the rows and the bytes agree; two comparisons
  against `EhSurveys.Canonical.V1.canon_version/0` would be two places for that
  to drift.

  The specifications are frozen and a change is a new version with its own
  module and its own vector set (`CLAUDE.md`), so this list grows by a module
  being added and never by an existing one changing.

  ## Meeting a version from the future is not an error

  `canon-v1` §7.5 obliges an implementation meeting a digest algorithm it
  cannot compute to say so rather than to call the record broken, and §11.3
  obliges it to apply the version a record names. The same reading applies to
  the encoder: a record written by a newer node under a later canon version
  **loads**, its digest is still verified against its stored bytes — hashing
  needs no encoder — and the question of whether its rows still re-encode to
  those bytes is left unanswered rather than answered wrongly.

  Answering it wrongly is the failure this module prevents. Re-encoding a
  `canon-v2` projection with the `canon-v1` encoder produces different bytes,
  and reporting that as "the projection and the record disagree" would raise an
  incident about a record that is fine, during exactly the upgrade when nobody
  needs one.
  """

  alias EhSurveys.Canonical.V1

  @versions [V1.canon_version()]

  @doc """
  Every canonical encoding this release can produce.

  ## Examples

      iex> EhSurveys.Canonical.versions()
      ["canon-v1"]

  """
  @spec versions() :: [String.t()]
  def versions, do: @versions

  @doc """
  Whether this release can encode the version a record names.

  ## Examples

      iex> EhSurveys.Canonical.encodable?("canon-v1")
      true

      iex> EhSurveys.Canonical.encodable?("canon-v2")
      false

      iex> EhSurveys.Canonical.encodable?(nil)
      false

  """
  @spec encodable?(String.t() | nil) :: boolean()
  def encodable?(version), do: version in @versions
end
