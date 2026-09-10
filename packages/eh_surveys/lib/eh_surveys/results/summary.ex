defmodule EhSurveys.Results.Summary do
  @moduledoc """
  One record as a page row: what it is, when it happened, and who it is about.

  **Not the record.** `EhSurveys.Results.submission/2` returns
  `t:EhSurveys.Submission.t/0` — the answers, the path, the pinned question
  snapshot, the bytes and the digest — and a page of a thousand of those would
  re-encode a thousand projections to answer "how many came in last month".
  So a page carries the columns of `eh_surveys_submissions` and nothing under
  it, and a reader that wants one record whole names it.

  In particular **no canonical bytes leave a page**, which is the same
  constraint `EhSurveys.Verification.Seal` documents from the other side: the
  bytes exist to be verified, and reading them to build a summary would make
  `canon-v1` §8.2's forbidden shortcut the convenient one.

  ## `superseded_by` is the whole of the supersession answer

  Supersession is recorded on the successor (`supersedes_id`), so "was this
  corrected?" is a question about *other* rows. It is answered here rather than
  left to the reader, because the reader that has to ask it separately is the
  reader that forgets to: `superseded_by` is `nil` for the current record of a
  chain and names the successor otherwise.

  With `include: :current` — the default — every row has `superseded_by: nil`
  by construction. With `include: :superseded` the chain comes back and this is
  how a reader tells the members apart.
  """

  alias EhSurveys.Assurance

  @typedoc """
  A page row. `scope` is the host's own metadata, decoded; the library never
  interprets it (design §2.2).
  """
  @type t :: %__MODULE__{
          id: String.t(),
          definition_slug: String.t(),
          definition_version: pos_integer(),
          assurance: Assurance.level(),
          state: :complete | :withdrawn,
          channel: String.t(),
          identity_method: String.t(),
          signer_role: String.t() | nil,
          subject_ref: String.t() | nil,
          operator_ref: String.t() | nil,
          device_ref: String.t() | nil,
          scope: map() | nil,
          submitted_at: DateTime.t(),
          received_at: DateTime.t() | nil,
          canon_version: String.t(),
          flow_version: String.t() | nil,
          supersedes_id: String.t() | nil,
          superseded_reason: String.t() | nil,
          superseded_by: String.t() | nil
        }

  @enforce_keys [:id, :definition_slug, :definition_version, :assurance, :submitted_at]

  defstruct [
    :id,
    :definition_slug,
    :definition_version,
    :assurance,
    :channel,
    :identity_method,
    :signer_role,
    :subject_ref,
    :operator_ref,
    :device_ref,
    :scope,
    :submitted_at,
    :received_at,
    :canon_version,
    :flow_version,
    :supersedes_id,
    :superseded_reason,
    :superseded_by,
    state: :complete
  ]

  @doc """
  Whether this row is the current record of its correction chain.

  ## Examples

      iex> alias EhSurveys.Results.Summary
      iex> row = %Summary{id: "s1", definition_slug: "intake", definition_version: 1,
      ...>   assurance: :plain, submitted_at: ~U[2026-09-09 10:00:00Z]}
      iex> Summary.current?(row)
      true

      iex> alias EhSurveys.Results.Summary
      iex> row = %Summary{id: "s1", definition_slug: "intake", definition_version: 1,
      ...>   assurance: :plain, submitted_at: ~U[2026-09-09 10:00:00Z], superseded_by: "s2"}
      iex> Summary.current?(row)
      false

  """
  @spec current?(t()) :: boolean()
  def current?(%__MODULE__{superseded_by: nil}), do: true
  def current?(%__MODULE__{}), do: false
end
