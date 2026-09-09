defmodule EhSurveys.DraftStore do
  @moduledoc """
  Storing fills in progress: a separate behaviour, because a draft is not a
  record.

  `EhSurveys.Draft` draws the distinction and it is not stylistic: a record is
  immutable, pinned and digestible, and a draft changes on almost every
  interaction, may hold answers to questions the respondent will not be asked,
  and is thrown away once it has become a record. The two have opposite
  requirements — append-only against update-in-place, forever against a TTL —
  so a host may reasonably store them in different places, and one behaviour
  covering both would force a single answer.

  The outcomes are `EhSurveys.Store`'s four, unchanged, and everything that
  module says about them applies here.

  ## Concurrency is the reason this behaviour has a version token

  Two devices on one draft is the ordinary case, not the exotic one: a
  respondent's own phone and the operator's tablet, or one tablet whose
  connection dropped and came back. So the last write cannot simply win — that
  is how an answer somebody gave disappears without anybody noticing.

  Every stored draft carries a `lock_version`. `update_draft/2` writes only if
  the draft it is given still carries the version that is stored, and answers
  `{:error, {:conflict, :stale}}` otherwise. The caller then reloads, decides
  what to do with the two versions, and writes again — a decision this library
  will not make on a respondent's behalf, because merging two people's answers
  to one question is a product question and getting it wrong is invisible.

  A `lock_version` of `nil` means a draft that has never been stored, so it
  cannot be an update of anything: `update_draft/2` refuses it as a validation
  error rather than treating it as an insert.

  ## Expiry is a column, and reading is not a sweep

  `fetch_draft/2` returns an expired draft. It exists, it is somebody's
  in-progress answers, and whether the fill may continue is
  `EhSurveys.Draft.expired?/2`'s question — which `put_answer/4` already
  refuses to ignore. A read that pretended an expired draft was absent would
  make it impossible to tell an expired fill from one that was never opened,
  and those get different messages at a desk.

  Removing them is `delete_expired_drafts/2`, which a host runs on its own
  schedule. The library starts no process and schedules nothing.
  """

  alias EhSurveys.Draft
  alias EhSurveys.Store

  @doc """
  Stores a draft that has never been stored, and returns it with the
  `lock_version` and any identifier the store assigned.

  A draft whose id is already stored is `{:error, {:conflict, :content_differs}}`:
  an insert is not an update, and the store will not decide which of the two
  drafts was meant.

  The definition version the draft pinned must be published
  (`:unpublished_definition`).
  """
  @callback insert_draft(Draft.t(), Store.opts()) :: {:ok, Draft.t()} | {:error, Store.error()}

  @doc """
  Reads a draft, with the questions of its pinned definition reloaded rather
  than taken from the row.

  Returns an expired draft; see the module documentation.
  """
  @callback fetch_draft(String.t(), Store.opts()) :: {:ok, Draft.t()} | {:error, Store.error()}

  @doc """
  Replaces a stored draft, but only if it has not moved on.

  Returns the draft with the next `lock_version`. `{:error, {:conflict, :stale}}`
  when a newer version is stored, and `{:error, :not_found}` when the draft has
  been completed or swept away since it was read.
  """
  @callback update_draft(Draft.t(), Store.opts()) :: {:ok, Draft.t()} | {:error, Store.error()}

  @doc """
  Deletes a draft.

  `:ok` when it is gone, `{:error, :not_found}` when there was nothing to
  delete — a distinction a caller completing a fill needs, because a draft that
  vanished between the record being written and this call means somebody else
  finished the same fill.
  """
  @callback delete_draft(String.t(), Store.opts()) :: :ok | {:error, Store.error()}

  @doc """
  Deletes every draft that had expired at the moment given, and returns how
  many.

  The moment is a parameter rather than "now" so that a sweep is testable and
  so that a host can be deliberate about clock skew across nodes.
  """
  @callback delete_expired_drafts(DateTime.t(), Store.opts()) ::
              {:ok, non_neg_integer()} | {:error, Store.error()}
end
