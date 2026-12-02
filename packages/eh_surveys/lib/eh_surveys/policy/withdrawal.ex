defmodule EhSurveys.Policy.Withdrawal do
  @moduledoc """
  A withdrawal of a sealed record: a new record, because the old one cannot
  change.

  From `:sealed` up, altering a submission would break the digest that is the
  reason it exists — so a withdrawal references the record and its digest
  rather than editing it. The original stays exactly as it was and keeps
  verifying; what is new is a statement that it was withdrawn.

  It carries the digest for the same reason a tombstone does: it is what ties
  this statement to that record beyond the identifier, and a digest is not
  usefully personal data. It carries **no answers**.

  Its shape is decided here, and **no `EhSurveys.Store` callback persists
  it**: `EhSurveys.Store.withdraw_submission/2` is the `:plain` half and
  refuses a sealed record. Keeping it is the host's, and so is handing it back
  to `EhSurveys.Policy.review/3`, because the record it names does not know.
  `guides/an-event-log-host.md` shows both.
  """

  alias EhSurveys.Submission

  @enforce_keys [:submission_id, :definition_slug, :definition_version, :ground, :withdrawn_at]

  defstruct [
    :submission_id,
    :definition_slug,
    :definition_version,
    :digest,
    :ground,
    :withdrawn_at
  ]

  @type t :: %__MODULE__{
          submission_id: String.t() | nil,
          definition_slug: String.t(),
          definition_version: pos_integer(),
          digest: String.t() | nil,
          ground: String.t(),
          withdrawn_at: DateTime.t()
        }

  @doc """
  Builds a withdrawal of a record.

  Not part of the public flow: `EhSurveys.Policy.withdraw/2` decides whether a
  withdrawal is a new record or a state change, and calls this when it is the
  former.
  """
  @spec of(Submission.t(), String.t(), DateTime.t()) :: t()
  def of(submission, ground, withdrawn_at) do
    %__MODULE__{
      submission_id: Submission.id(submission),
      definition_slug: Submission.definition_slug(submission),
      definition_version: Submission.definition_version(submission),
      digest: Submission.digest(submission),
      ground: ground,
      withdrawn_at: withdrawn_at
    }
  end
end
