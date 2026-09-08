defmodule EhSurveys.Erasure.Tombstone do
  @moduledoc """
  What remains after an erasure: that a record existed, which definition it was
  made against, its digest, and why it is gone.

  It carries **no answers, no ink and no bytes**, and a test asserts that
  rather than trusting it. What it does carry is the digest, and that is the
  deliberate part: it is what ties the fact of prior existence to the record it
  refers to — so an audit that lists digests still balances after an erasure —
  and a digest is not usefully personal data.

  A `:plain` record has no digest, so the tombstone of one records the fact and
  the reference and nothing more. That is not a gap: there was never anything
  to prove about those bytes, because there were no bytes.
  """

  alias EhSurveys.Submission

  @enforce_keys [
    :definition_slug,
    :definition_version,
    :assurance,
    :submitted_at,
    :erased_at,
    :ground
  ]

  defstruct [
    :submission_id,
    :definition_slug,
    :definition_version,
    :assurance,
    :digest,
    :submitted_at,
    :received_at,
    :erased_at,
    :ground
  ]

  @type t :: %__MODULE__{
          submission_id: String.t() | nil,
          definition_slug: String.t(),
          definition_version: pos_integer(),
          assurance: atom(),
          digest: String.t() | nil,
          submitted_at: DateTime.t(),
          received_at: DateTime.t() | nil,
          erased_at: DateTime.t(),
          ground: String.t()
        }

  @doc """
  Builds the tombstone of a record.

  Not part of the public flow: `EhSurveys.Erasure.erase/2` decides whether an
  erasure may proceed, and calls this when it may.
  """
  @spec of(Submission.t(), String.t(), DateTime.t()) :: t()
  def of(submission, ground, erased_at) do
    %__MODULE__{
      submission_id: Submission.id(submission),
      definition_slug: Submission.definition_slug(submission),
      definition_version: Submission.definition_version(submission),
      assurance: Submission.assurance(submission),
      digest: Submission.digest(submission),
      submitted_at: Submission.submitted_at(submission),
      received_at: Submission.received_at(submission),
      erased_at: erased_at,
      ground: ground
    }
  end
end
