defmodule EhSurveys.Store.Erasure do
  @moduledoc """
  The store's half of an erasure: the tombstone as a row, and the rule every
  implementation has to apply before it deletes anything.

  `EhSurveys.Erasure` decides; this is what a store needs in order to carry the
  decision out without trusting it. The rule lives here rather than in each
  adapter for the reason `EhSurveys.Store.Submission` maps rows here: two
  implementations that both check the sealed-record rule are two places it can
  be got wrong, and the conformance suite would then be asserting a property of
  whichever one it happened to run against.

  ## Why the store checks at all

  `EhSurveys.Store` is unguarded by design and every function on it is callable
  directly. `EhSurveys.Erasure.execute/2` refuses a sealed record and an
  unlapsed retention with a message naming the level and the date; a caller
  that went straight to `erase_submission/3` would meet neither. So the store
  refuses independently, as a conflict — the outcome a store has for "the state
  I am in does not permit this write".

  The two refusals are not the same kind of no, and they answer differently
  even though both are conflicts. `:sealed_record` never lapses. `:retained`
  lapses on a date, and the date is `EhSurveys.Erasure`'s to report, which is
  why the operation decides as well as the store.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Erasure
  alias EhSurveys.Erasure.Tombstone
  alias EhSurveys.Store
  alias EhSurveys.Store.Normalize
  alias EhSurveys.Submission

  @typedoc """
  A tombstone as columns. Every member is a column and none of them is
  `jsonb`: a tombstone is the smallest row in the schema and there is nothing
  about it a database has no reason to understand.
  """
  @type row :: %{
          submission_id: String.t(),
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
  Whether this record may be erased, given its definition and the tombstone
  proposed for it.

  Three questions, in the order a store should ask them.

    * the record is `:plain`, or `{:conflict, :sealed_record}` (ADR 0022);
    * any statutory retention has lapsed by the tombstone's `erased_at`, or
      `{:conflict, :retained}`;
    * the tombstone **describes this record** — same id, definition, level,
      digest and moment of completion — or a validation error. A store writing
      a tombstone it was handed is writing an assertion about a record it is
      deleting, and it is the last party in a position to check that the
      assertion is true.

  The `ground` and the `erased_at` are the caller's and are not checked against
  anything: they are what the caller is asserting, and there is nothing stored
  to compare them to.
  """
  @spec check(Submission.t(), Definition.t(), Tombstone.t()) :: :ok | {:error, Store.error()}
  def check(record, %Definition{} = definition, %Tombstone{} = tombstone) do
    with :ok <- unsealed(record),
         :ok <- lapsed(definition, record, tombstone) do
      describes(record, tombstone)
    end
  end

  @doc """
  A tombstone as a row, with its moments normalised the way every other mapper
  normalises them.
  """
  @spec to_row(Tombstone.t()) :: {:ok, row()} | {:error, [Normalize.error()]}
  def to_row(%Tombstone{} = tombstone) do
    with {:ok, submitted_at} <- Normalize.moment(tombstone.submitted_at, :submitted_at),
         {:ok, received_at} <- Normalize.moment(tombstone.received_at, :received_at),
         {:ok, erased_at} <- Normalize.moment(tombstone.erased_at, :erased_at) do
      {:ok,
       %{
         submission_id: tombstone.submission_id,
         definition_slug: tombstone.definition_slug,
         definition_version: tombstone.definition_version,
         assurance: tombstone.assurance,
         digest: tombstone.digest,
         submitted_at: submitted_at,
         received_at: received_at,
         erased_at: erased_at,
         ground: tombstone.ground
       }}
    end
  end

  @doc """
  A row as a tombstone.

  The level goes through `EhSurveys.Store.Normalize.member/3`, so a column
  holding something that is not a level is a validation error rather than an
  atom this release has never heard of.
  """
  @spec from_row(row()) :: {:ok, Tombstone.t()} | {:error, [Normalize.error()]}
  def from_row(row) do
    with {:ok, assurance} <-
           Normalize.member(row.assurance, EhSurveys.Assurance.levels(), :assurance) do
      {:ok,
       %Tombstone{
         submission_id: row.submission_id,
         definition_slug: row.definition_slug,
         definition_version: row.definition_version,
         assurance: assurance,
         digest: row.digest,
         submitted_at: row.submitted_at,
         received_at: row.received_at,
         erased_at: row.erased_at,
         ground: row.ground
       }}
    end
  end

  defp unsealed(record) do
    if Submission.assurance(record) == :plain do
      :ok
    else
      {:error, {:conflict, :sealed_record}}
    end
  end

  defp lapsed(definition, record, %Tombstone{erased_at: at}) do
    case Erasure.retained_until(definition, record) do
      nil ->
        :ok

      until ->
        if DateTime.compare(at, until) == :lt, do: {:error, {:conflict, :retained}}, else: :ok
    end
  end

  # Compared member by member rather than by rebuilding and comparing structs,
  # so that the error names the member that disagreed. A store handed a
  # tombstone for a different record would otherwise delete this one and record
  # the other, which is the one way this operation could lose a record silently.
  defp describes(record, %Tombstone{} = tombstone) do
    errors =
      for {member, stored, given} <- [
            {:submission_id, Submission.id(record), tombstone.submission_id},
            {:definition_slug, Submission.definition_slug(record), tombstone.definition_slug},
            {:definition_version, Submission.definition_version(record),
             tombstone.definition_version},
            {:assurance, Submission.assurance(record), tombstone.assurance},
            {:digest, Submission.digest(record), tombstone.digest},
            {:submitted_at, Submission.submitted_at(record), tombstone.submitted_at}
          ],
          not same?(stored, given) do
        {member, {"does not describe the record being erased", []}}
      end

    if errors == [], do: :ok, else: {:error, {:validation, errors}}
  end

  # Moments are compared as moments: a column holds six fractional digits and a
  # struct in memory may carry fewer, and `==` on those two is false for what
  # is the same instant.
  defp same?(%DateTime{} = stored, %DateTime{} = given), do: DateTime.compare(stored, given) == :eq
  defp same?(stored, given), do: stored == given
end
