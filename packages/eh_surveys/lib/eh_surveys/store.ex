defmodule EhSurveys.Store do
  @moduledoc """
  Storing definitions and records: what an implementation must do, and what it
  must answer when it will not.

  `docs/design.md` §2.1 offers three levels of involvement, and this is the
  third: a host that wants its own storage implements this behaviour and gets
  the guarantees the library's own tables provide, because the contract is
  written down and comes with a test suite —
  `EhSurveys.Store.Conformance`. The library ships one implementation, in the
  optional `eh_surveys_postgres` package; the suite is run against it and
  against a deliberately unrelated one, so the contract is a contract rather
  than a description of PostgreSQL.

  ## Four outcomes, and nothing else

  Every callback answers with one of four things, and the distinction is the
  point: a caller has to be able to tell "there is no such thing" from "there
  is, and somebody else got there first" from "what you gave me is not a
  definition". Collapsing any two of those produces a retry loop that either
  never terminates or gives up on the one case that would have worked.

    * **success** — `{:ok, value}`, or `:ok` where there is nothing to return.
      **A write returns exactly what the next read would return.** Not the
      value handed in: rows collapse differences a struct can carry
      (`EhSurveys.Store.Definition` says which, and why), so a caller compares
      what it gave to what it got rather than assuming nothing was collapsed.
      An implementation is expected to read the write back rather than to
      predict it — for a sealed record that read re-encodes the projection and
      compares it to the bytes, which is the moment a store proves it can
      return what it just stored.
    * **not found** — `{:error, :not_found}`. The thing named is not stored.
    * **conflict** — `{:error, {:conflict, reason}}`. The store is in a state
      that refuses this write, and `t:conflict/0` names which. A conflict is
      about *other* rows, so the same call may succeed later or never.
    * **validation** — `{:error, {:validation, errors}}`, carrying the
      changeset-shaped list the rest of the library uses. What was handed in is
      not storable, and no amount of retrying changes that.

  Nothing else is permitted, and in particular **nothing raises for data**. A
  malformed row, a scope naming an unknown atom, a definition whose field type
  cannot be read back, a classification the running code no longer has: all
  validation errors. An implementation may still let a genuine infrastructure
  failure — a dead connection, a lost transaction — propagate, because a caller
  cannot do anything useful with `{:error, :the_database_is_gone}` that it
  cannot do with the exception.

  ## What this behaviour does not do

  **No authorisation.** Every function here is unguarded, and `M18`'s
  `Access.authorize/2` is the gate in front of them. A store that decided
  permissions would be a second authorisation model in a library that owns no
  identity (design §3).

  **No identifiers.** The library mints none. A definition is named by its slug
  and version, and a record and a draft by whatever the host chose. A record
  with no id is refused rather than given one.

  **No publication by hand.** `put_definition/2` stores drafts. A definition
  becomes published through `publish_definition/3`, which must hold the row's
  lock while it analyses and freezes it — ADR 0012 requires exactly that, and
  it is the reason publication is a store operation rather than a write of a
  definition somebody published in memory.

  ## Immutability is the store's job too

  Published definitions and sealed records are never updated (`CLAUDE.md`).
  This behaviour says so as outcomes: a write touching either answers
  `{:conflict, :published_definition}` or `{:conflict, :sealed_record}`. A
  correction is a *new* record naming its predecessor, which is
  `EhSurveys.Submission.correct/3` and then an ordinary `put_submission/2`; the
  predecessor is not read, not locked for update, and not changed.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Grant
  alias EhSurveys.Invitation
  alias EhSurveys.Submission

  @typedoc """
  Why a store refuses a write that is, in itself, well formed.

    * `:content_differs` — an id is already stored with different content. See
      `put_submission/2`: a repeat of the same record succeeds, and a second
      different record under one id cannot.
    * `:stale` — a newer version of this draft is stored, so this write is
      based on state somebody has already replaced.
    * `:published_definition` — the definition version named is published, and
      a published version is immutable. A change is a new version.
    * `:sealed_record` — the record named is sealed, and its rows cannot be
      touched without destroying the digest they exist for.
    * `:unpublished_definition` — a record or a draft names a definition
      version that is not published. A fill is pinned to a frozen version.
    * `:missing_predecessor` — a correction names a record that is not stored,
      so nothing could link the two.
    * `:already_superseded` — the record a correction names already has a
      successor. A correction chain is linear; two successors would leave no
      answer to "which record is current".
    * `:already_answered` — the slot this record's `one_per` names is taken.
      Somebody the grant deduplicates against has already answered this
      definition, and one response per person is what the host asked for.
    * `:expired`, `:exhausted`, `:revoked` — an invitation that is stored and
      is not good. Three facts rather than one, because a host tells a holder
      three different things: ask for a fresh link, this one has been used, this
      one was called back.
  """
  @type conflict ::
          :content_differs
          | :stale
          | :published_definition
          | :sealed_record
          | :unpublished_definition
          | :missing_predecessor
          | :already_superseded
          | :already_answered
          | :expired
          | :exhausted
          | :revoked

  @typedoc "A changeset-shaped error: a field or question key, a message template, and its values."
  @type validation_error :: {atom() | String.t(), {String.t(), keyword()}}

  @typedoc "Every failure a store may answer with."
  @type error :: :not_found | {:conflict, conflict()} | {:validation, [validation_error()]}

  @typedoc """
  Implementation-specific options, passed through on every call: which repo,
  which schema, which host field-type loaders. The library reads `:loaders`
  where it needs to build a field type and interprets nothing else.
  """
  @type opts :: keyword()

  @doc """
  Stores a definition **draft**, creating it or replacing the draft already
  stored under its slug and version.

  Returns the definition as it will be read back. A published version under the
  same slug and version is `{:conflict, :published_definition}`, and a
  definition that is already published is a validation error naming
  `publish_definition/3`.
  """
  @callback put_definition(Definition.t(), opts()) ::
              {:ok, Definition.t()} | {:error, error()}

  @doc """
  Reads one definition version, draft or published.
  """
  @callback fetch_definition(String.t(), pos_integer(), opts()) ::
              {:ok, Definition.t()} | {:error, error()}

  @doc """
  Reads the highest published version of a slug, which is what a new fill is
  opened against.

  `{:error, :not_found}` when the slug has no published version, including when
  it has drafts.
  """
  @callback fetch_published_definition(String.t(), opts()) ::
              {:ok, Definition.t()} | {:error, error()}

  @doc """
  Publishes the draft stored under a slug and version, and returns it frozen
  with the warnings `EhSurveys.Definition.publish/2` produced.

  The whole operation is one transaction holding the definition's own lock:
  the draft is read, analysed and frozen without anything else being able to
  write to it in between. ADR 0012 requires that, and the alternative —
  analysing a definition read a moment ago — publishes a checksum over content
  that has since changed.

  The previous published version of the slug is found and supplied to
  `publish/2`, so the version rule and the lowered-assurance warning are
  applied against what is actually in force.

  ## Options

  Everything `EhSurveys.Definition.publish/2` takes except `:previous`, which
  is the store's to find, plus the implementation's own.
  """
  @callback publish_definition(String.t(), pos_integer(), opts()) ::
              {:ok, Definition.t(), [validation_error()]} | {:error, error()}

  @doc """
  Deletes a definition draft and its content.

  Only a draft. A published version is `{:conflict, :published_definition}`,
  because a version somebody may have answered is not something to remove.
  """
  @callback delete_definition(String.t(), pos_integer(), opts()) :: :ok | {:error, error()}

  @doc """
  Stores a completed record, its children, its canonical bytes and its digest —
  **in one transaction**.

  `canon-v1` §10.3 requires the bytes and the projection to be written together
  from the same in-memory struct, so a failure at any stage leaves nothing
  behind. There is no partial record and no second call to finish one.

  ## Idempotency

  A record is identified by an id the host chose, and the honest answer to
  "have I already stored this?" has to distinguish two cases:

    * the same id carrying the **same** content — a retry, a redelivery, a
      client that lost the response. `{:ok, stored}`, and nothing is written a
      second time.
    * the same id carrying **different** content —
      `{:error, {:conflict, :content_differs}}`. Two different records under
      one id is the one thing that must never be resolvable by guessing, and
      silently keeping either one loses a real answer.

  Sameness is decided over the normalised rows, so it holds at `:plain` too,
  where there are no bytes to compare.

  ## Corrections

  A record carrying `supersedes_id` is a correction. The predecessor must be
  stored (`:missing_predecessor`) and must not already have a successor
  (`:already_superseded`); it is not modified either way.

  ## One response per person

  A record carrying a `dedup_key` — which is `EhSurveys.Grant`'s `one_per`,
  resolved at completion — occupies one slot per definition **slug**, and a
  second record claiming the same slot is
  `{:error, {:conflict, :already_answered}}`. Per slug rather than per version
  because a person answers a form once, not once per version of it.

  A record with no key occupies no slot, and that is the default: a host that
  wants one response per person says so on the grant, and one that says nothing
  gets no constraint. This is deduplication rather than authorisation —
  `EhSurveys.Access` already answered the second question — so silence here
  means "as many as the host authorised" rather than "yes".

  A correction carries no key by construction, because the record it supersedes
  already holds the slot.

  ## The definition it pins

  `{:error, :not_found}` when the definition version the record names is not
  stored at all, and `{:error, {:conflict, :unpublished_definition}}` when it
  is stored as a draft. Those are different situations for whoever is holding
  the record: one is a record for a definition this store has never seen, and
  the other is a race with publication.
  """
  @callback put_submission(Submission.t(), opts()) :: {:ok, Submission.t()} | {:error, error()}

  @doc """
  Withdraws a stored record, which is the one mutation a record permits and
  only below `:sealed`.

  `EhSurveys.Policy.withdraw/2` decides which of the two shapes a withdrawal
  takes and says persisting it is the store's job. This is the `:plain` half:
  the row's state becomes `withdrawn` and everything else about it is
  untouched. From `:sealed` up it answers
  `{:error, {:conflict, :sealed_record}}` — the row cannot be touched without
  breaking the digest it exists for, and the correct withdrawal there is a new
  record, which is not a write of this record.

  A record already withdrawn is a validation error rather than a conflict:
  nothing about the store's state prevents it, the request is simply not one.
  """
  @callback withdraw_submission(String.t(), opts()) ::
              {:ok, Submission.t()} | {:error, error()}

  @doc """
  Reads one record, rebuilt from its rows.

  The record's question snapshot is reconstructed from its pinned definition
  and its path, and from `:sealed` up the projection is re-encoded and compared
  to the stored bytes — `EhSurveys.Submission.load/1` does both. A record whose
  rows no longer encode to the bytes beside them is a validation error, not a
  record.
  """
  @callback fetch_submission(String.t(), opts()) :: {:ok, Submission.t()} | {:error, error()}

  @doc """
  Reads the record that supersedes the one named, if any.

  Supersession is recorded only on the successor
  (`EhSurveys.Submission`), so "was this corrected?" is this query and not a
  column. `{:error, :not_found}` when the record named has no successor;
  whether the record itself exists is `fetch_submission/2`'s question.
  """
  @callback fetch_successor(String.t(), opts()) :: {:ok, Submission.t()} | {:error, error()}

  @doc """
  Whether a term is one of the four documented outcomes.

  Written for the conformance suite, which asserts it about every result of
  every callback — this behaviour's, `EhSurveys.DraftStore`'s and
  `EhSurveys.InvitationStore`'s. An undocumented return value is the failure
  mode this behaviour exists to prevent, and it cannot be caught by reading.

  Two successes carry three elements and they are named rather than admitted
  generally: a publication returns its warnings, and a redemption returns the
  grant it minted with the invitation as it now stands. A three-element `:ok`
  that is neither is a store inventing a shape.

  ## Examples

      iex> EhSurveys.Store.outcome?({:error, {:conflict, :stale}})
      true

      iex> EhSurveys.Store.outcome?({:error, :database_is_on_fire})
      false

  """
  @spec outcome?(term()) :: boolean()
  def outcome?(:ok), do: true
  def outcome?({:ok, _value}), do: true
  def outcome?({:ok, _value, warnings}) when is_list(warnings), do: true
  def outcome?({:ok, %Grant{}, %Invitation{}}), do: true
  def outcome?({:error, :not_found}), do: true

  def outcome?({:error, {:conflict, reason}}) do
    reason in [
      :content_differs,
      :stale,
      :published_definition,
      :sealed_record,
      :unpublished_definition,
      :missing_predecessor,
      :already_superseded,
      :already_answered,
      :expired,
      :exhausted,
      :revoked
    ]
  end

  def outcome?({:error, {:validation, errors}}) do
    is_list(errors) and errors != [] and
      Enum.all?(errors, fn
        {field, {message, options}} ->
          (is_atom(field) or is_binary(field)) and is_binary(message) and
            Keyword.keyword?(options)

        _other ->
          false
      end)
  end

  def outcome?(_term), do: false
end
