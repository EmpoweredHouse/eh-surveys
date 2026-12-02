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

  Published definitions and sealed records are never updated **or deleted**
  (`CLAUDE.md`). This behaviour says so as outcomes: a write touching either
  answers `{:conflict, :published_definition}` or `{:conflict, :sealed_record}`.
  A correction is a *new* record naming its predecessor, which is
  `EhSurveys.Submission.correct/3` and then an ordinary `put_submission/2`; the
  predecessor is not read, not locked for update, and not changed.

  `erase_submission/3` is the one operation that removes a record, and it is
  bound by the same rule: it erases at `:plain` and answers
  `{:conflict, :sealed_record}` above it. ADR 0022 records why the library
  refuses rather than growing a privileged path, and what a host answers to the
  person who asked.

  ## A timestamp is three callbacks, and the record does not move

  `:timestamped` is the one level whose evidence arrives **after** the record
  is sealed, because the token is taken over the digest sealing produces. So
  `put_timestamp/2` appends beside the record and touches nothing about it,
  `list_timestamps/2` reads what has been appended, and `list_unstamped/3`
  names the records still owed one — a state that is not a failure and always
  exists for some interval (`EhSurveys.Timestamp.Candidate`).

  Three rather than two, and the third is the one worth arguing about. Without
  it a host has to page every sealed record — canonical bytes and all, through
  `list_seals/3` — to discover which rows are missing, or keep its own table of
  which records it has stamped. The first is a read nobody wanted and the
  second is a duplicate of library state, which ADR 0014 exists to prevent.

  What none of them is: a scheduler. Re-stamping is `put_timestamp/2` called
  again with a second token, on a record that has not changed, from a worker
  the host runs (ADR 0016 — the library starts nothing).

  ## Reading answers back is three callbacks, and one request struct

  `list_submissions/2`, `list_answers/2` and `tally/2` are the read surface
  design §2.7 promises, and all three take the same
  `EhSurveys.Store.Filters` — the columns, the ordering and the page, built and
  checked in the core. One struct rather than three signatures because a tally
  that disagreed with the page beside it is the failure ADR 0017 exists to
  prevent, and because two adapters interpreting three vocabularies is three
  chances to disagree.

  They are the general listing `list_seals/3` deliberately is not, and what
  makes that safe is what stands in front of them: `EhSurveys.Results` asks
  `EhSurveys.Access.authorize/2` before any of them is called, and the request
  carries the grant's scope. Nothing here is guarded — that has not changed —
  but nothing here is reachable without a read having been authorised either.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Erasure.Tombstone
  alias EhSurveys.Grant
  alias EhSurveys.Invitation
  alias EhSurveys.Orphans.Reference
  alias EhSurveys.Outcome
  alias EhSurveys.References
  alias EhSurveys.Results.Answer
  alias EhSurveys.Results.Summary
  alias EhSurveys.Store.Filters
  alias EhSurveys.Submission
  alias EhSurveys.Timestamp
  alias EhSurveys.Timestamp.Candidate
  alias EhSurveys.Verification.Seal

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
      touched without destroying the digest they exist for. An erasure meets
      this too: the library erases at `:plain` and refuses above it (ADR 0022).
    * `:retained` — the record named is under a statutory retention that has
      not lapsed, so it cannot be erased yet. It is a conflict rather than a
      validation error because it is a state that ends on a date;
      `EhSurveys.Erasure.execute/2` refuses first and names the date, and this
      is the store refusing independently of it.
    * `:unpublished_definition` — a record or a draft names a definition
      version that is not published. A fill is pinned to a frozen version.
    * `:erased` — the id names a record that was erased, and the tombstone
      standing over it says so. An erased id is spent: storing a new record
      under it would leave a permanent, undeletable row asserting that a record
      with that id is gone while one is there.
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
          | :retained
          | :unpublished_definition
          | :erased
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

  ## An erased id is spent

  `{:error, {:conflict, :erased}}` when a tombstone stands over the id. A
  tombstone is written once and never removed, and it asserts that the record
  with that id existed and is gone; a new record under the same id would make
  that assertion false and there would be no way to correct it. Host-chosen ids
  are the host's to keep unique, and this is the one case where reusing one is
  not merely confusing but unrepairable.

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
  takes, and this callback persists only one of them. This is the `:plain` half:
  the row's state becomes `withdrawn` and everything else about it is
  untouched. From `:sealed` up it answers
  `{:error, {:conflict, :sealed_record}}` — the row cannot be touched without
  breaking the digest it exists for, and the correct withdrawal there is a new
  record, which is not a write of this record. No callback stores that record:
  the host keeps it and hands it to `EhSurveys.Policy.review/3`.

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
  Erases a stored record and writes its tombstone, **in one transaction**.

  `EhSurveys.Erasure.execute/2` is the whole operation — authorisation, then
  the decision, then this — and `EhSurveys.Store.Erasure.check/3` is the rule
  every implementation applies before deleting anything, so that two of them
  cannot disagree about it.

  The record and every child row go, and the tombstone is written. A failure at
  any stage leaves the record intact: there is no half-erased record and no
  tombstone standing over a record that is still there.

  ## What it refuses

    * `{:conflict, :sealed_record}` — the record is above `:plain`. The library
      erases at `:plain` and refuses above it (ADR 0022), independently of
      whatever the caller decided.
    * `{:conflict, :retained}` — a statutory retention has not lapsed by the
      tombstone's `erased_at`.
    * `{:conflict, :already_superseded}` — a correction names this record, and
      erasing it would leave the successor pointing at nothing. A chain is
      erased newest first.
    * `{:validation, errors}` — the tombstone does not describe the record it
      names. A store is the last party able to check that, and writing an
      assertion about a record while deleting a different one is the only way
      this operation could lose a record silently.

  ## Idempotency

  A record that is already erased is `{:error, :not_found}` here; the caller's
  idempotent answer comes from `fetch_tombstone/2`, which
  `EhSurveys.Erasure.execute/2` asks. Keeping the two apart means a store never
  has to guess whether an id it cannot find was erased or never existed.

  ## Operational requirements

  The application role needs `DELETE` on the record and its child tables and
  `INSERT` on the tombstone table, and needs nothing else new: erasing a
  `:plain` record is an ordinary delete that the append-only triggers already
  permit. No role exemption, no trigger is dropped, and no grant over a sealed
  row is required or given.
  """
  @callback erase_submission(String.t(), Tombstone.t(), opts()) ::
              {:ok, Tombstone.t()} | {:error, error()}

  @doc """
  Reads the tombstone of an erased record.

  `{:error, :not_found}` when the id names no tombstone — which for an id that
  also names no record is the honest "this was never here".

  A tombstone is written once and never updated: it is the residue of a record
  that is gone, and a residue somebody can edit answers nothing.
  """
  @callback fetch_tombstone(String.t(), opts()) :: {:ok, Tombstone.t()} | {:error, error()}

  @doc """
  Appends one RFC 3161 timestamp and its archived chain to a sealed record.

  **An append, never an update.** `EhSurveys.Timestamp` is written beside the
  record and nothing about the record changes — not a column, not a child row,
  not its bytes and not its digest. `canon-v1` §6.1 is frozen at fifteen
  members and §6.8.1 puts a third-party timestamp outside the payload, so
  there is nowhere in the record for a token to go and this is the only place
  it could be (ADR 0030). A store whose `put_timestamp/2` touched the record
  would be a store with no sealed records.

  Re-stamping is this callback again. A second token over the same record's
  same digest is a second row, which is the shape `canon-v1` §7.5 already
  requires of a second digest over immutable bytes — and it is why nothing here
  is called `restamp`: there is no other operation to distinguish it from.

  ## Idempotency, and the one conflict

  A timestamp is identified by `EhSurveys.Timestamp.token_digest/1`, so:

    * storing a token the record already carries, with the same archive,
      succeeds and stores nothing new — the same reading `put_submission/2`
      takes of a repeated write;
    * storing the same token with a **different** archive is
      `{:conflict, :content_differs}`, because two answers to "what was this
      verified against" is no answer;
    * storing a different token is a new row, always. That is the re-stamp, and
      it is not a conflict.

  ## What it refuses

    * `{:error, :not_found}` — the id names no stored record.
    * `{:conflict, :content_differs}` — as above.
    * `{:validation, errors}` — the timestamp is not storable against that
      record, and no retrying changes it. Three cases, and they are validation
      rather than conflict because a record's level and digest never move: the
      record is not at `:timestamped`, so a token would assert evidence its own
      payload does not claim (§1.3 — a level is raised on a new definition
      version, never on a record); the timestamp's `digest` is not the record's,
      so the token binds to bytes that are not this record's; or the struct is
      not a usable one, per `EhSurveys.Timestamp.validate/1`.

  A store does not parse the token and cannot: that the token's own imprint is
  the digest claimed here is `EhSurveys.Tsa`'s check, made before the timestamp
  was built and again on every verification. What a store checks is that the
  claim matches the record it is being filed against, which is the part a store
  is the only party able to see.
  """
  @callback put_timestamp(Timestamp.t(), opts()) :: {:ok, Timestamp.t()} | {:error, error()}

  @doc """
  Every timestamp stored over one record, oldest **append** first.

  Ordered by `stamped_at` and then by the token's digest, and the choice is
  deliberate: `stamped_at` is when this library obtained the token, which is a
  fact about our own storage, while `gen_time` is what an authority asserted.
  Sorting an archive by a third party's claim would let that third party
  reorder it. The tie-break makes the order total, so two implementations
  answer identically and a test can assert a list rather than a set.

  `{:ok, []}` for a record that carries none, which is every `:timestamped`
  record until one is stored — see `EhSurveys.Timestamp.Candidate` for why that
  interval always exists. `{:error, :not_found}` is for an id that names no
  record at all, so a caller can tell "not stamped" from "not there".

  It carries the tokens **and** the archived chains, which is not a read
  surface: a token is an authority's signature over a digest of a record, and
  the chain is certificates. No answer, no projection and no canonical byte
  travels here. Verifying what comes out is `EhSurveys.Tsa.verify/3`, and
  getting the record's identifier this far was the authorisation
  (ADR 0023's reading of per-record verification).
  """
  @callback list_timestamps(String.t(), opts()) ::
              {:ok, [Timestamp.t()]} | {:error, error()}

  @doc """
  Reads a page of record seals, ascending by id, for verification.

  `after_id` is exclusive and `nil` starts at the beginning; the answer holds at
  most `limit` seals and an empty list means there are no more. Ids must be
  **strictly ascending** and strictly greater than `after_id`, because that is
  what lets a sweep resume and what stops it looping — `EhSurveys.Verification`
  checks it rather than assuming it.

  ## It carries bytes, and that is not a read surface

  A seal holds the canonical bytes because a digest cannot be checked without
  them and `canon-v1` §8.2 forbids checking one against a reconstruction. The
  bytes go to `EhSurveys.Verification`, which hashes them and discards them; no
  answer, projection or byte leaves a sweep (ADR 0023). Reading answers back is
  `EhSurveys.Results`', behind `{:read, reference}`.

  This is deliberately **not** a general listing: there is no filter, no
  ordering choice and no projection, so it could not become the read path that
  arrives before the one with scope isolation in it. That one is
  `list_submissions/2` and its two siblings, and it has both.
  """
  @callback list_seals(String.t() | nil, pos_integer(), opts()) ::
              {:ok, [Seal.t()]} | {:error, error()}

  @doc """
  Reads a page of the distinct host references the stored rows carry, with how
  many rows carry each.

  One `EhSurveys.Orphans.Reference` per distinct value of the named column
  across records **and** drafts, ascending by the reference, `after_ref`
  exclusive. The same ordering rule as `list_seals/3`, for the same reason.

  `nil` references are not references and do not appear: an anonymous record
  carries no subject, and a subject nobody supplied cannot fail to resolve.

  Counts, not rows: a subject with forty records is one reference to resolve
  and forty rows to worry about, and `EhSurveys.Orphans` reports both.
  """
  @callback list_references(References.kind(), String.t() | nil, pos_integer(), opts()) ::
              {:ok, [Reference.t()]} | {:error, error()}

  @doc """
  Reads a page of the records at `:timestamped` that carry no timestamp yet,
  ascending by id.

  The same paging rule as `list_seals/3` and for the same reasons: `after_id`
  is exclusive, `nil` starts at the beginning, ids are strictly ascending, and
  an empty list means there are no more — so a sweep can resume and cannot
  loop.

  A record appears here from the moment it is stored until the moment a
  timestamp is, and `EhSurveys.Timestamp.Candidate` is why that interval always
  exists and why enumerating it is the library's job rather than the host's
  bookkeeping. It is not a schedule: which of these to stamp, in what order and
  how often is the host's worker (ADR 0016).

  Only `:timestamped`. A record at `:sealed` was never promised a token, and
  `:qualified` is a documented seam whose requirements are not this library's
  to state.

  Three columns and no bytes, which is what makes this a sweep rather than a
  read: `list_seals/3` carries canonical bytes because a digest cannot be
  checked without them, and a host asked to page every record's bytes in order
  to find out which rows are missing would be paying for a read it did not
  want.
  """
  @callback list_unstamped(String.t() | nil, pos_integer(), opts()) ::
              {:ok, [Candidate.t()]} | {:error, error()}

  @typedoc """
  The counts one tally is assembled from: three flat lists, and no shape the
  library could have derived from a page.

    * `versions` — how many matched records pinned each definition version.
      Its keys are the span, and its values sum to the matched total, so both
      come from one answer rather than from two that could disagree.
    * `outcomes` — per question key and path outcome, how many matched records
      carry that `submission_path` row. Keyed on the **key** and not on the
      version, because §2.2's cross-version identity is the key: a question
      asked by two versions is one question to a reader, and the split by
      version is `versions`.
    * `selections` — per question key and declared option value, how many
      matched records selected it. Only the options somebody selected appear;
      the declared ones nobody selected come from the definition, which is
      where a zero can honestly come from.

  In no particular order. `EhSurveys.Results` sorts and completes them, so a
  store need not decide what the author's option order was — it counts.
  """
  @type counts :: %{
          versions: [%{version: pos_integer(), submissions: non_neg_integer()}],
          outcomes: [
            %{question_key: String.t(), outcome: Outcome.t(), count: non_neg_integer()}
          ],
          selections: [
            %{question_key: String.t(), option_value: String.t(), count: non_neg_integer()}
          ]
        }

  @doc """
  Reads one page of the records a read selected.

  `EhSurveys.Store.Filters` is the request — the columns, the ordering and the
  page — and it is a library struct rather than each adapter's own so that two
  implementations cannot disagree about what a filter meant. Every member of it
  applies; ignoring one silently widens the read.

  Rows are built with `EhSurveys.Store.Submission.to_summary/1`, which is where
  a scope is decoded and a level becomes an atom, so that a stored row means
  one thing whatever read it.

  ## What it must do to be this callback

    * **order by `submitted_at` then `id`, ascending**, and skip everything at
      or before `filters.after`. The order is total, so a page boundary can
      neither split nor repeat a row.

      **Whose ascending is the store's**, and that is stated rather than left
      to be discovered: PostgreSQL orders `id` by the database collation and an
      in-memory store orders it by Erlang term comparison, and the two differ
      for mixed case and for punctuation — `r-1` and `r_1` are not in the same
      order under both. What matters for paging is that a store is consistent
      with itself, which each is, since the same comparison orders the page and
      resumes it. What a host must not assume is that two implementations agree
      on the order, or that a `:text` condition's `:lt` and `:gt` select the
      same rows in both. Ids of one case with no punctuation avoid the question
      entirely, which is what the conformance suite's fixtures use.
    * **answer with at most `filters.limit` rows**, and with that many unless
      there are no more. `EhSurveys.Results` does not *rely* on the second half
      — it asks for one row more than the page it will answer with, so a store
      that answers short truncates nothing (`EhSurveys.Results.Page` says why
      that extra row is worth reading) — but a store that answers short when
      there is more makes every page a round trip for fewer rows than the
      caller asked for.
    * **exclude a record that has a successor**, unless
      `filters.include` is `:superseded` (design §2.7).
    * **read no `signed_payload`.** A page carries no canonical byte: the bytes
      are for proving and the rows are for reading, and `canon-v1` §8.2 is the
      same rule from the other side.
  """
  @callback list_submissions(Filters.t(), opts()) ::
              {:ok, [Summary.t()]} | {:error, error()}

  @doc """
  Reads one page of the answers a read selected: one row per answer.

  The same request, the same supersession rule and the same paging as
  `list_submissions/2`, ordered by `submitted_at`, then the record's id, then
  the question key — a total order over `(submission_id, question_key)`, which
  is the answer's own primary key.

  Two filters that are easy to confuse and are not the same:
  `filters.keys` selects **which question keys** come back, and
  `filters.answers` selects **which records** do. A read of `keys: ["colour"]`
  with a condition on `"consent"` returns the colour answers of the records
  that consented.

  Rows are built with `EhSurveys.Store.Submission.to_answer/1`, and the value
  is handed back as stored: `answers.value` is heterogeneous by design
  (§2.4), and `question_type` on the row is what says what it is.
  """
  @callback list_answers(Filters.t(), opts()) :: {:ok, [Answer.t()]} | {:error, error()}

  @doc """
  Counts the records a read selected, and what they answered.

  `t:counts/0` says what the three lists are. The same filters, the same
  supersession rule and the same scope as the paged reads — which is the whole
  point of it being the same request struct: a tally that disagreed with the
  page it was drawn beside would be the failure ADR 0017 exists to prevent,
  and it would be invisible because both numbers are plausible.

  `filters.limit` and `filters.after` are absent from a tally's request, since
  it counts every matching record rather than a page of them, and
  `EhSurveys.Store.Filters` refuses them there.

  An implementation counts and nothing else: no average, no rate, no
  percentile. The generated typed columns exist so that `AVG(value_number)` is
  the host's one line of SQL (§2.2), and a store that offered one here would be
  answering a question the library deliberately does not ask (ADR 0017).
  """
  @callback tally(Filters.t(), opts()) :: {:ok, counts()} | {:error, error()}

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
      :retained,
      :unpublished_definition,
      :erased,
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
