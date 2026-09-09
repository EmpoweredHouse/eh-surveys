# M18 — Access, Grant and invitations

Phase: 3 · Estimate: 3d · Status: done · Depends on: M17

## Goal

Make access an explicit host decision with a deny-by-default integration and
capability invitations that own no identity or delivery mechanism.

## Read first

`docs/design.md` §3 and §2.4; current Config, Draft, Submission and Policy;
M16/M17 decisions; `CLAUDE.md` authorization and identity invariants.

## Scope

In: Access behaviour, validated Grant, Deny/Public/Invitation adapters,
invitation hashing/expiry/uses and deduplication guarantees. Out: host login,
sessions, token delivery and the Runner/HTTP integration of M19.

## Definition of done

- [x] Define action tuples and treat context as an opaque term; test with unrelated opaque context values.
- [x] Default to Deny when Access is absent. Public access must be an explicit configuration; malformed adapter returns fail closed.
- [x] Validate grant attribution, identity method, scope and one_per settings. Resolve map-shaped scope against the five-JSONB invariant before extending persistence.
- [x] Authorize correction separately from completion and keep immutable predecessors; permissions never authorize arbitrary sealed-row updates.
- [x] Enforce anonymous versus signed-assurance constraints using the actual existing assurance rules; document any design mismatch.
- [x] Mint unpredictable invitation tokens, persist only hashes, enforce expiry and remaining uses atomically, and test concurrent redemption. Never log raw tokens or deliver them.
- [x] Enforce one_per subject or opaque key with transactional database guarantees, including anonymous and concurrent cases.
- [x] Extend the optional schema through versioned migrations as needed, without host identity foreign keys or a core dependency on persistence.
- [ ] Test absent configuration, denied and malformed grants, expired/exhausted invitations, unauthorized correction and cross-scope access.

## Verify

Run the core gates and optional persistence tests. Use concurrent database
transactions to verify invitation limits and one-response constraints.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

ADR 0015 records the access model. In outline:

- **Four refusals, all meaning no**: `{:denied, reason}` carrying the host's own
  reason untouched, `{:unknown_action, given}` refused before the adapter is
  asked, `{:invalid_grant, errors}` for a yes carrying a grant the library would
  not have built, and `{:invalid_adapter, module, given}` for an answer that is
  not an outcome of the behaviour. Distinguished for the reader, never for
  control flow.
- **Failing closed covers the adapter, not only the answer.** A host adapter is
  ordinary host code and will one day return `nil` from a `case` that missed a
  clause; the only acceptable reading of `nil` from an authorisation component
  is no. The action is checked before the call, the answer after it, and the
  grant inside a successful answer as well.
- **`Public` grants filling in and nothing else** — opening, continuing and
  completing. Public reading of everybody's answers is a different decision
  that nobody makes by configuring something called `Public`. Its documentation
  states the consequence of granting `continue_draft` without authentication: a
  draft id is then the only thing between one respondent and another's answers.
- **An adapter reads its context; the dispatcher never does.**
  `EhSurveys.Access` passes it through untouched, proved with a pid, a function
  and a tuple. `Access.Invitation` documents the three keys it reads and
  refuses a context missing any of them rather than raising.
- **`identity_method` is a string** — a correction to `docs/design.md`, which
  showed an atom. The record's is a string (`canon-v1` §6.1), and a grant
  carrying an atom would mean two different grants producing one record and a
  column becoming an atom on the way back.
- **One response per person is an index, not a check**, per definition **slug**
  rather than per version, resolved from the grant into `dedup_key` on the
  record. A correction occupies no slot, because the record it supersedes holds
  it and a chain is one response — which is also what stops a successor
  colliding with its own predecessor. `one_per: :subject` requires a subject,
  since anonymously it would enforce nothing while looking as though it did.
- **Attribution is supplied once, at draft open.** `Draft.new/1` takes a
  `:grant`, copies the references and the scope, and refuses an anonymous grant
  against a definition at `:signed` or above — using `Assurance.satisfies?/2`
  so the rule follows the ladder rather than a second list. `complete/2` takes
  the same grant, which supplies `identity_method` and the slot, and refuses
  one whose attribution is not the draft's.
- **A plain digest is the right hash for a token**, and a password hash would
  be wrong: stretching makes a low-entropy secret expensive to guess, and this
  one has 256 bits from a CSPRNG. Tagging buys what it buys for a record.
- **`EhSurveys.InvitationStore` is a third behaviour**, for the reason
  `DraftStore` was a second: an invitation is written once, decremented under
  concurrency, and then of no interest, and a host may keep short-lived
  capabilities elsewhere. `redeem/3` must be one atomic operation, and the
  conformance suite races redemptions to say so.
- **Schema version 2**, and the marker that pinned itself: version 1's
  `CHECK (version = 1)` forbids recording that anything else was installed, so
  `v02.sql` widens it — looking the constraint up by definition rather than by
  PostgreSQL's generated name, so up-down-up works. `v01.sql` is untouched and
  always will be. Coming back down refuses if any invitation is stored or any
  record occupies a slot.
- **`up/1` with no version installs the newest** this release knows, which is
  what an unpinned request means; a target already reached or passed is a no-op
  rather than a downgrade.

### From the closing review

Four findings, all confirmed and all fixed:

- **A grant nobody validated reached a record.** `Draft.new/1` and
  `Submission.complete/2` accepted any `%Grant{}` without asking
  `Grant.errors/1`, so `one_per: :subject` with no subject produced a record
  with no slot — one response per person enforcing nothing while the caller
  believed it did. That is the exact failure `Grant.valid?/1`'s own
  documentation names, and `Access` was checking for it at one end of the fill
  while the two functions that consume a grant checked at neither. Both now do.
- The conflicting-value clause matched on the value and named
  `identity_method` whatever field it was called for, so a bad `channel`
  produced an error about a grant that had not been supplied.
- The migration dispatcher kept its own copy of the version set, in two places:
  a release adding version 3 would have refused the database it had just
  created, and failed to remove it with a `FunctionClauseError`. It reads
  `Schema.versions/0` now, and an unremovable version says so.
- A redemption whose stored row did not explain the refusal reported
  `:exhausted` anyway — telling a holder their link is used up while the row
  says it has a use left.

### From CodeRabbit

Four findings over 38 files, all correct and all fixed:

- **The downgrade checked for occupied slots without holding the lock.**
  `ALTER TABLE ... DROP COLUMN` takes an ACCESS EXCLUSIVE lock anyway, so a
  record could claim a slot between the query and the drop — and the drop would
  then wait for that writer and erase what it had just written. The lock is now
  taken first, which is what version 1's own removal already did; a regression
  test holds a conflicting lock and asserts the downgrade waits rather than
  reading past it.
- **`one_per` had a column default of `'none'`.** Nothing in the library relied
  on it, but a direct-SQL insert omitting the column would silently get "no
  deduplication" — a permissive default for part of what an invitation
  authorises. Removed; the one test that had been relying on it now says what
  it means. `v02.sql` had not shipped, so this is an edit rather than a version.
- **A store named in an invitation context was not checked to be one.** A
  module name is an atom whether or not anything of that name exists, so a
  mistyped one raised `UndefinedFunctionError` out of a function documented to
  refuse a context it cannot read — and `EhSurveys.Access` asks exactly this
  question of the adapter it is about to call.
- Two documentation references named `redeem/3` where the callback is
  `redeem_invitation/3`, one of them an ExDoc link that would not resolve.

### An M17 follow-up the work surfaced

M17 added dialyzer to the optional package's gates. The core is a **path
dependency**, so its modules live in that package's PLT — and dialyxir keys the
PLT on `mix.lock`, which a path dependency's source changes do not touch. The
gate therefore reported every new core module as undefined until the PLT was
deleted by hand. CI now hashes the core's source into the cache key, and the
package's README says what to delete locally. A gate that reports a false
failure is worth no more than one that reports a false pass.

### What is not done, and why

The last checklist item names **cross-scope access**, and that half of it is not
here. A grant carries a scope, the draft and the record record it, and the
store round-trips it — but there is no read path to constrain: `Access`
deliberately filters nothing, and stores are unguarded by design. Cross-scope
isolation is a filter on a query, and the query arrives with `M35`'s `Results`
API. Everything else the item names — absent configuration, denied and
malformed grants, expired, exhausted and revoked invitations, and an
unauthorised correction — is tested.

## Verification

Core: 912 tests, 203 doctests, 4 properties, 99.8% coverage, clean Dialyzer,
zero runtime dependencies. PostgreSQL 16 and 18: 115 tests and 3 doctests each,
all green, including the 52-check contract suite. The same 52 checks run against
the core's in-memory adapter. 56 canon and 30 flow vectors green; core-only,
conformance, vector-coverage freshness and scheme-only neutrality all pass.

Commands: `MIX_ENV=test mix gates` in both packages, `scripts/core-only.sh`,
`scripts/conformance.sh`, `python3 scripts/vector-coverage.py --check`,
`NEUTRALITY_NAMES_UNCHECKED=1 scripts/neutrality.sh`, and the PostgreSQL 18 run
with its own isolated database URL. Local runs use Elixir 1.18.4 / OTP 28.

CodeRabbit completed after explicit M18 disclosure authorization: four findings,
all fixed and re-verified. Both packages' gates and both database versions were
re-run after each round of fixes.
