# 0015 — The library asks and the host answers

Date: 2026-09-09 · Status: accepted · Concerns `M18`

## Context

`docs/design.md` §3 separates authentication, authorization and attribution and
gives this library exactly one of them: it asks, and the host answers. What was
missing was every detail of how it asks — the shape of a refusal, what happens
when the host's adapter misbehaves, where the answer goes afterwards, and how
the two constraints the library *can* enforce become true under concurrency
rather than merely checked.

Two of those turned out to be decisions rather than details.

An `Access` adapter is ordinary host code. It will one day return `nil` from a
`case` that missed a clause, or a `%Grant{}` somebody assembled by hand with
`one_per: :subject` and no subject. Both are yes-shaped, and reading either as
yes is worse than any bug this library has elsewhere.

And "one response per person" cannot be a check. Two writes that both look for
an existing response both find nothing.

## Decision

**Four refusals, and all of them mean no.** `{:denied, reason}` carries the
host's own reason untouched; `{:unknown_action, given}` is an action outside
the six, refused before the adapter is asked; `{:invalid_grant, errors}` is a
yes carrying a grant `EhSurveys.Grant` would not have built;
`{:invalid_adapter, module, given}` is an answer that is not an outcome of the
behaviour at all. They are distinguished for the reader, never for control
flow: three of them describe a defect rather than a decision, and a host
debugging "why is this denied" needs to know which.

**Nothing raises to refuse, and nothing is trusted to be a yes.** The action is
checked before the call, the answer after it, and the grant inside a successful
answer as well. Each of those can only turn a yes into a no. With no adapter
configured the answer is `Access.Deny` and the reason names the key to set.

**`Public` grants filling in and nothing else.** `:open_draft`,
`:continue_draft` and `:complete`; `:correct`, `:read` and `:export_evidence`
are refused. Public *filling in* is a decision hosts make all the time; public
reading of everybody else's answers is a different decision that nobody makes
by configuring something called `Public`, and granting it there would be a
permissive default wearing a name that hides it. A host that wants it writes
four lines and puts the decision in a diff.

Its documentation states the consequence of granting `:continue_draft` without
authentication: the draft's identifier is then the only thing between one
respondent and another's half-finished answers, so ids must be unguessable.

**An adapter reads its context; the dispatcher never does.**
`EhSurveys.Access` passes `context` through untouched and the suite proves it
with terms the library has no clause for — a pid, a function, a tuple.
`Access.Invitation` documents the three keys it reads and refuses a context
missing any of them, because an authorisation component that raised on a
malformed request would turn a bad link into a 500.

## `identity_method` is a string — a design correction

`docs/design.md` §3 showed `identity_method: :oauth_google` in a `Grant`
example. `EhSurveys.Submission` has required a **string** since `M11`, and
`spec/canon-v1.md` §6.1 makes it one in the payload. An atom would have to be
stringified on the way into the record, after which two grants that were
different values would produce one record and reading the record back would
have to turn a column into an atom — which `M17` spent a whole rule avoiding.

The grant carries a string. The design example is corrected rather than the
implementation.

## One response per person

`EhSurveys.Grant`'s `one_per` resolves at completion into a `dedup_key` on the
record, and a **unique index** makes it true. Three decisions inside that:

**Per slug, not per version.** A person answers "the intake form" once, not
once per version of it, so `(definition_slug, dedup_key)` is the index. A host
that wants one per version is asking a different question and can key
`{:key, digest}` on whatever it likes.

**A correction occupies no slot.** The record it supersedes already holds it,
and a chain is one response rather than two — which is also what makes a
correction storable at all, since a successor carrying its predecessor's key
would collide with it. `correct/3` clears the key whatever the grant says, and
`load/1` refuses a stored successor that carries one.

**`one_per: :subject` requires a subject.** Anonymously it would produce no key,
so the constraint would not apply and the host would believe one response per
person was being enforced. That is refused at `Grant.new/1` rather than
discovered later as a survey with duplicate answers.

`dedup_key` is a member of the record and **not** of the payload. Which of a
host's respondents a record is deduplicated against is a fact about storage,
not about what was answered, and §6.1 is exhaustive.

## Invitations

`EhSurveys.Invitation` mints a token from 32 CSPRNG bytes, keeps only its
tagged SHA-256, and requires an expiry for the reason a draft does — a
capability that outlives its purpose is precisely the thing nobody decided to
keep. The struct has no field a raw token could go in, so a store cannot
persist one by accident and `Inspect` cannot print one.

**A plain digest is the right hash, and a password hash would be wrong.** Key
stretching makes guessing a low-entropy secret expensive; this secret has 256
bits from a CSPRNG, so there is nothing to guess and stretching would buy only
latency on every redemption. Tagging buys what it buys for a record: a second
algorithm later is additive.

**`EhSurveys.InvitationStore` is a third behaviour**, for the reason
`DraftStore` was a second: a record is append-only and kept for years, a draft
changes constantly and expires, and an invitation is written once, decremented
under concurrency, and then of no interest. A host may reasonably keep
short-lived capabilities somewhere else. `redeem/3` must be **one** atomic
operation, and the conformance suite races two redemptions of a one-use
invitation to say so.

The library never learns a recipient's address and has no field for one. That
is where minting stops and delivery begins.

## Schema version 2, and the marker that pinned itself

Version 1's migration marker is `version integer NOT NULL CHECK (version = 1)`.
Its own constraint therefore forbids recording that anything else was ever
installed, so version 2 widens it — looking the constraint up by definition
rather than by PostgreSQL's generated name, so an up-down-up cycle works.

Widening it is not a breach of the freeze that `ADR 0012` set. `v01.sql` is
byte-identical and always will be; the `ALTER` lives in `v02.sql`, which is how
versioned migrations work. And the marker holds library bookkeeping rather than
data: no record, no draft, nothing sealed.

Version 2 adds `eh_surveys_invitations` and one nullable column,
`submissions.dedup_key`, with a partial unique index. Going back down refuses
if any invitation is stored **or** any record occupies a slot, because dropping
a column that holds values would erase a fact about rows this library may not
change. PostgreSQL drops a column from the catalogue without rewriting the
table, so removing one that is null everywhere touches no record at all — which
is the only case the rollback permits.

`up/1` without a version now installs the newest this release knows, which is
what an unpinned request means. A target already reached — or passed, which is
what `up(version: 1)` means on a database at 2 — is a no-op rather than a
downgrade: asking to go up is never a request to lose a table.

## Consequences

`M19`'s `Runner` holds one grant across a whole fill, which is where "a use per
authorisation" stops being the only reading available: an invitation good for
one fill rather than one question is one whose `max_uses` says so today, and a
runner that asks once makes that the ordinary case.

`M35` owns reading answers back, and with it the part of scope this milestone
could not enforce: a grant carries a scope and the record records it, but there
is no read path to constrain yet, and `Access` deliberately filters nothing.
Cross-scope isolation is a filter on a query, and the query arrives with the
`Results` API.

Nothing here authorises a mutation of a sealed row. `{:correct, id}` is a write
of a new record, and the store refuses the alternative independently of
whatever an adapter said.
