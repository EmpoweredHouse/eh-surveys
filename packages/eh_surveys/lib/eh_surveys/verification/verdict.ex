defmodule EhSurveys.Verification.Verdict do
  @moduledoc """
  What a verification found about one record: two answers, kept apart.

  `canon-v1` §8.2 and `docs/design.md` §2.3 turn on the difference, so this
  struct refuses to collapse it.

    * `seal` answers **do the stored bytes still hash to the stored digest?**
      It reads the bytes and the digest and nothing else — not the projection,
      not the definition, not another table. A record whose bytes were replaced
      fails here.
    * `projection` answers **do the normalised rows still encode to those
      bytes?** That is a different question with a different failure: the
      queryable rows drifting away from the record. It is
      `EhSurveys.Submission.load/1`'s answer, reached through an ordinary read.

  Collapsing them gives a false "fine" exactly when somebody replaced the bytes
  and left the tables alone — and a false "broken" when a release meets a canon
  version it cannot encode. Reported separately, a disagreement says *what*
  disagreed, which is most of the diagnosis.

  ## The seal answers

    * `:ok` — the digest verifies against the stored bytes.
    * `:not_sealed` — a `:plain` record. There are no bytes and no digest, and
      that is what `:plain` promises. Not a failure.
    * `:unknown_algorithm` — the record names a digest algorithm this release
      cannot compute. §7.5 makes adding one additive, so an older release will
      meet one; calling that corruption would start an incident over a record
      that is fine.
    * `:incomplete` — the level and the bytes disagree: a record above `:plain`
      missing its bytes or its digest, or a `:plain` one carrying either.
      Neither is a record this library produced.
    * `:digest_mismatch` — the bytes do not hash to the digest beside them.
      This is the one that means the record is broken.

  ## The projection answers

    * `:ok` — the rows rebuild into a record and re-encode to the stored bytes.
    * `:not_checked` — the record names a canon version this release cannot
      encode, so there is nothing this release could compare. The seal answer
      still stands: hashing bytes needs no encoder.
    * `:gone` — the record was listed and was not there to read. An erasure or
      a correction landing during the sweep, not a defect.
    * `{:disagrees, errors}` — the rows no longer describe the record, carrying
      the changeset-shaped errors `EhSurveys.Submission.load/1` produced. The
      errors name **members**, never answer values.

  ## `ok?/1` is the only summary

  Two answers do not reduce to one boolean without losing which one failed, so
  `ok?/1` is deliberately the whole of the reduction and everything else reads
  the members.
  """

  alias EhSurveys.Assurance
  alias EhSurveys.Store

  @enforce_keys [:id, :assurance, :seal, :projection]

  defstruct [:id, :assurance, :seal, :projection]

  @typedoc "Whether the stored bytes still hash to the stored digest."
  @type seal :: :ok | :not_sealed | :unknown_algorithm | :incomplete | :digest_mismatch

  @typedoc "Whether the stored rows still encode to the stored bytes."
  @type projection :: :ok | :not_checked | :gone | {:disagrees, [Store.validation_error()]}

  @type t :: %__MODULE__{
          id: String.t(),
          assurance: Assurance.level(),
          seal: seal(),
          projection: projection()
        }

  @doc """
  Whether this record needs nobody's attention.

  `:not_sealed`, `:unknown_algorithm` and `:not_checked` are **not** failures:
  the first is what `:plain` promises, and the other two are this release
  saying honestly that it cannot answer. A sweep that counted them as failures
  would go red the day a `canon-v2` record was written by a newer node.

  ## Examples

      iex> alias EhSurveys.Verification.Verdict
      iex> Verdict.ok?(%Verdict{id: "s1", assurance: :plain, seal: :not_sealed, projection: :ok})
      true

      iex> alias EhSurveys.Verification.Verdict
      iex> Verdict.ok?(%Verdict{id: "s1", assurance: :sealed, seal: :digest_mismatch, projection: :ok})
      false

  """
  @spec ok?(t()) :: boolean()
  def ok?(%__MODULE__{seal: seal, projection: projection}) do
    seal in [:ok, :not_sealed, :unknown_algorithm] and projection in [:ok, :not_checked, :gone]
  end
end
