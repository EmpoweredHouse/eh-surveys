# 0028 — An export is its own authority, and the bytes are the record

Date: 2026-09-10 · Status: accepted · Amends `docs/design.md` §2.7 and §4
· Extends ADR 0021 and ADR 0023 · Concerns `M22`

## Context

`{:export_evidence, id}` has been in the `EhSurveys.Access` vocabulary since
`M18` and had **no caller** until `M22`. `canon-v1` §6.3 and §6.5.1 say a
record is self-sufficient — the bytes are self-describing and carry the text
the respondent saw, so a reader holding only the bytes and the two
specifications can verify and render them with no table and no code of ours.
That claim was true and untested, because nothing in the library handed the
bytes out.

ADR 0016 narrowed `M22` to exactly that: a data structure and a documented
layout, no archive and no document. So this ADR records the two decisions the
narrowing left, and one it did not notice.

## The decision it did not notice: which action an export asks

**`{:export_evidence, id}`, instead of `{:read, id}` and not as well as it.**

The argument for asking both is that an export is strictly more than a read: a
host that granted the read and withheld the export probably meant exactly
that, and asking both makes the export unreachable without it.

It was rejected because ADR 0023 already rejected the mirror image. It refused
to reuse `{:export_evidence, id}` for erasure because "sharing one action
between them would mean no host could grant one without granting the other",
and requiring both here creates that coupling in the other direction: no host
could grant an export without granting a read.

That has a concrete cost rather than a stylistic one. A `:read` reference is a
**slug** for a collection and a record id for one record (ADR 0024), so a host
writing a `{:read, _}` clause in order to satisfy an export's second question
has granted the record page, the answer page and the tally along with it. The
library would have produced a cross-collection read by insisting on a question
it did not need to ask.

Two smaller consequences follow, and both are properties worth keeping:

**One route asks one action.** Every route in this library does, and
`{:denied, reason}` carries the host's own reason untouched — so two questions
per request would hand a caller a refusal reason without saying which question
earned it.

**The gap is closed by documentation, not by a second question.** What "instead"
risks is a host granting `:export_evidence` while believing it narrower than a
read. `EhSurveys.Access` therefore states what a yes hands out: the answers,
the pinned question text, the captured signature geometry and the canonical
bytes — everything `{:read, id}` gives and more, which makes it the widest yes
in the vocabulary. Both shipped adapters refuse it by allow-list, so no shipped
configuration exports anything, and the first host that exports is a host that
wrote an adapter on purpose.

**No eleventh action**, and the scope rule is not restated. ADR 0024's three
cases apply to an export exactly as they apply to a named read, through one
function — `EhSurveys.Store.Filters.in_scope/2`, which
`EhSurveys.Results.submission/2` now also calls — rather than a second reading
of the same ADR in a second module. A record outside the scope is
`{:error, :not_found}` on both paths, and a test asserts that they agree.

## The reserved decision: the bundle is not a second source of truth

`canon-v1` §8.2 forbids verifying a record against a reconstruction, and
`EhSurveys.Submission.load/1` is careful about the direction: the digest is
checked against the **stored** bytes, and the re-encoding is a separate
question with its own answer. A bundle that handed out a projection and invited
a reader to digest *that* would undo it.

Three things keep the direction, and the third is the one that is not obvious.

**The bytes in a bundle are the record's own.** `EhSurveys.Evidence.of/1`
copies `EhSurveys.Submission.bytes/1` and encodes nothing. A test asserts they
are bit for bit identical, and that the bundle's digest verifies against
*them*.

**`verify/1` reads the bytes and never the projection.** It hands the bundle's
own `assurance`, `digest` and `bytes` to `EhSurveys.Verification.check/3` —
`M20`'s function, with `M20`'s five answers, rather than verification written
twice. That arity is new, and it is new because asking through an
`EhSurveys.Verification.Seal` meant building one: a seal's `id` is `String.t()`
because a store listed it, and a bundle of a record that was never stored has
none. The verdict is **computed**
rather than carried: a member holding a conclusion is a member that can go
stale, and a reader should be pointed at the check rather than handed its
result. The test for this perturbs a bundle's projection and asserts the
verdict is unchanged, then perturbs its bytes and asserts it becomes
`:digest_mismatch` — so a regression that verified against a re-encoding fails
both halves.

**The projection is deliberately not shaped like the payload.** This is the
non-obvious part. The payload's four keyed collections — `answers`, `ink`,
`path` and `questions` — are all keyed by the path (§6.4.2, §6.6.4) and §6.6.5
forbids a repeated key, so the path is a spine and one ordered list of steps
carries every fact in all four exactly once, in presentation order. That is
what a renderer wants, and it is also what stops the projection from being
mistaken for the payload: a projection shaped like the payload is an offer to
compare the two, and a reader who ran that comparison and lost would conclude
the record was broken when what had drifted was the projection. Encoding the
projection back into bytes is not offered from a bundle at all.

The layout separates one more thing, and it is separated because a flat map
would misstate it: `id`, `state`, `received_at` and `supersedes` are columns
beside the bytes and are in **no** digest, so they sit beside `payload` rather
than inside it. `scope` sits there too, as host metadata this library never
interprets. `dedup_key` is absent: which slot a record occupies is a fact about
storage rather than about what was answered.

## A `:plain` record exports, and says what it is

`bytes` and `digest` are `nil` and `verify/1` answers `:not_sealed` — the word
`EhSurveys.Verification.Verdict` already uses for "there are no bytes and no
digest, and that is what `:plain` promises. Not a failure". Refusing to export
would present an absence as a failure, and inventing a third word for it would
be `M20`'s distinction restated by a module that could get it wrong. The
projection is whole either way: a `:plain` record has answers, a path and a
pinned snapshot, and all of that is real. What it does not have is a proof.

## An export releases what a sweep may not

ADR 0023 constrains `EhSurveys.Verification` so that "no answer value, no
canonical byte and no projection leaves a sweep", and `M22`'s whole deliverable
is a value carrying all three. Stated here so that nobody reads
`EhSurveys.Verification.Seal` and concludes that `M22` broke the rule:

**a sweep asks nobody, and an export asks.** The sweep's freedom from
`EhSurveys.Access` was bought with that constraint — it names no record and no
actor, so an authorisation question would have had nothing to authorise about,
and a library that asked it anyway would be training hosts to write
`_ -> {:ok, grant}` for a question that is meaningless. An export names one
record and one actor, goes through `{:export_evidence, id}` before the store is
read, and is refused by both shipped adapters. The two are the same trade made
in opposite directions, and neither of them is a default.

## Consequences

`docs/design.md` §2.7 gains the export beside the reads it is not one of, and
§4 gains the sentence that puts `EhSurveys.Evidence.Bundle` on the same line as
`EhSurveys.Descriptor`: both are data with no markup in them, and what
distinguishes them is that a descriptor is a fill in progress under ordinary
semver while a bundle is a finished record whose text is pinned.

`EhSurveys.Store.Filters` gains `in_scope/2` and `EhSurveys.Results` loses its
private copy of the same comparison. Nothing about the rule changes; what
changes is that there is one of it. It answers
`:ok | :out_of_scope | {:error, errors}` rather than a wrapped boolean: the
middle answer is the one a caller must turn into `:not_found` rather than a
refusal, and naming it is better than making every call site remember which
boolean meant what.

`EhSurveys.Verification.check/3` is the other new function, and the reason is
above.

**No new `EhSurveys.Store` callback**, so the mock stores in three packages are
untouched. No migration and no schema version: `M22` writes nothing and reads
no column that was not already read. No `spec/` edit, no vector, no new `jsonb`
location, and no eleventh action.

`EhSurveys.Web.ParityTest` asserted that the router asks neither
`:export_evidence` nor `:erase`. Half of that is now false on purpose and is
asserted the other way round; `:erase` stays, because an erasure is
irreversible and is not a self-service operation (ADR 0023).

One sentence in ADR 0021 reads narrower than it now is: it lists
`{:export_evidence, id}` among the actions "about a fill or a record" without
saying what granting it discloses, which was accurate when nothing called it.
It is left as written — a closed record keeps its text — and
`EhSurveys.Access` is where a host reads what a yes means.

## Alternatives considered

**Ask both actions.** Above: it couples the two authorities in the direction
ADR 0023 refused, and it makes a host grant a collection read to permit one
export.

**Reuse `EhSurveys.Results.submission/2` and add the bundle beside it.**
Rejected because that function asks `{:read, id}`, which is the coupling again
— reached by calling it rather than by asking twice. What is shared instead is
the scope comparison, which is the part that must not drift.

**Carry the four payload collections verbatim and add nothing.** Rejected: it
serves the reader who is checking and not the reader who is drawing, and it
invites the payload comparison §8.2 warns about. The steps carry the same facts
and cannot be mistaken for the encoded payload.

**Carry the seal verdict as a member.** Rejected. A stored conclusion goes
stale the moment anybody builds a bundle from a struct they modified, and a
member is where a reader stops looking. Computed, it is a function that can be
pointed at the specification clause it implements.

**Produce an encoder-ready map instead of a struct.** Rejected: canonical bytes
are binary, JSON has none, so the core would have had to base64 them — a
transport decision made in the package that has no transport, for a consumer
writing bytes to a file who would then have to undo it. `eh_surveys_web`
encodes them, which is one serialiser per package and each honest about its
medium.
