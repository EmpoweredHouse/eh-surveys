defmodule EhSurveys.Erasure.Tombstone do
  @moduledoc """
  What remains after an erasure: that a record existed, which definition it was
  made against, its digest, and why it is gone.

  It carries **no answers, no ink and no bytes**, and a test asserts that
  rather than trusting it.

  ## Every tombstone this library writes has a `nil` digest

  Only a `:plain` record is erased here (ADR 0022), and a `:plain` record has
  no digest — so the tombstone of one records the fact, the reference and the
  ground, and nothing more. That is not a gap: there was never anything to
  prove about those bytes, because there were no bytes.

  The member is not vestigial. It is what a host writes when it has determined
  that an erasure right prevails over the evidential ground and carries the
  deletion out with the database owner's authority, which is the third move
  `EhSurveys.Erasure` documents: the digest is what ties the fact of prior
  existence to the record it refers to, so an audit that lists digests still
  balances afterwards.

  ## A digest is pseudonymous, not anonymous

  Said plainly, because this documentation used to claim that a digest "is not
  usefully personal data" and that is too strong. A hash of personal data is
  treated as pseudonymisation rather than anonymisation: it is reproducible, so
  a holder of a candidate record can confirm a guess against it, and data stays
  personal while it can be attributed using information held elsewhere. A
  tombstone is a small, defensible residue — not nothing. Its `ground` is
  free text the library stores verbatim and never interprets, so a host writes
  a reason there and not a person's circumstances.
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

  `EhSurveys.Erasure.erase/2` decides whether an erasure may proceed and calls
  this when it may, which is the ordinary path. It is public for the other one:
  a host erasing a sealed record with its own database authority, having made
  the determination the library will not make, writes this shape.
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
