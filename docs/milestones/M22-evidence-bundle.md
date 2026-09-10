# M22 — The evidence bundle

Phase: 4 · Estimate: 3d · Status: done · Depends on: M11, M20 and M21

> This file was a **reservation** until the work started, written the way
> `M21`'s was: the constraints already settled were recorded, so that the work
> order written later inherited them rather than rediscovering them. The
> reserved decision is under "The decision this milestone must not make by
> accident" and is unchanged. Everything else was written when the work began.
>
> Worth recording, because it is the reservation's own limit: it caught one
> decision and missed one. `{:export_evidence, id}` had been in the `Access`
> vocabulary since `M18` with **no caller**, so the first decision this
> milestone had to make was not about the bundle's shape but about which action
> an export asks — and nothing in the reservation mentioned it. A reservation
> records the arguments somebody has already had; it is not a survey of the
> ones still waiting.

## Goal

Hand out everything a reader needs to check a record without this library, as
**data**: the bytes, the digest and the projection a renderer would draw from,
with a documented layout.

## Read first

`docs/design.md` §1.1 (what each level does not prove), §2.7 and §4;
`spec/canon-v1.md` §6.3, §6.5.1, §8.1 and §8.2 (a record is self-sufficient,
and what may be verified against what); ADR 0016 (what `M22` was narrowed to,
and why `M23` and `M24` are not it), ADR 0021 (`{:export_evidence, id}` is one
of the ten actions), ADR 0022 (what an old record keeps, which is the property
this bundle rests on) and ADR 0027 (`:signed`'s requirements, whose evidence
this hands out); current `EhSurveys.Verification`, `EhSurveys.Descriptor` and
`EhSurveys.Results`.

## What is already settled, and is not to be reopened

**It is a data structure and a documented layout, not an archive writer.**
ADR 0016 narrowed it to exactly that when it retired `M23` and `M24`. No zip,
no tar, no file handles, no PDF, no HTML: the library starts nothing and
writes nothing to disk.

**No markup.** §4 promises a frontend contract with "no markup, no CSS
classes, no framework assumptions", so a renderer in the library contradicts
that sentence rather than extending it. The renderer is about twenty lines in
an example (`M31`).

**The action already exists.** `{:export_evidence, id}` has been in the
`Access` vocabulary since `M18` and is one of ADR 0021's ten. Authorisation
fails closed through it like every other; `M22` adds no eleventh action.

**Verification is `M20`'s and is not re-implemented.** `EhSurveys.Verification`
already answers what can and cannot be checked here, including the
`:not_checked` an unknown algorithm or a newer canon version earns.

**A `:plain` record has no bytes and no digest.** Whatever the bundle is, it
has to say that honestly rather than presenting an absence as a failure — the
same distinction `Verification` already draws.

## The decision this milestone must not make by accident

**Whether the bundle is a second source of truth.** `canon-v1` §8.2 forbids
verifying a record against a reconstruction, and `EhSurveys.Submission.load/1`
is careful about the direction: the digest is checked against the **stored**
bytes, and the re-encoding is a separate question. A bundle that handed out a
projection and invited a reader to digest *that* would undo it. Whatever
shape the bundle takes, the bytes in it are the record's own, and the
projection beside them is labelled as what it is.

## The decision the reservation did not notice: which action an export asks

`{:export_evidence, id}` has been in the vocabulary since `M18` and **has never
had a caller**. So the first decision here is not about the bundle's shape, it
is about the door: does an export ask `{:export_evidence, id}` *instead of*
`{:read, id}`, or *as well as* it?

**Instead. One route, one question.**

The argument for asking both is that an export is strictly more than a read, so
a host that granted the read and not the export probably meant exactly that.
The argument against is stronger and is already written down. ADR 0023 rejected
sharing one action between an export and an erasure because "sharing one action
between them would mean no host could grant one without granting the other" —
and requiring both here creates that coupling in the other direction: no host
could grant an export without also granting a read.

That is not hypothetical, and it widens something. A `:read` reference is a
**slug** for a collection and a record id for one record (ADR 0024), so a host
that needs to satisfy an export's second question writes a `{:read, _}` clause
— and has thereby granted the page, the answer page and the tally as well. The
library would have produced a cross-collection read by insisting on a question
it did not need to ask.

Two consequences, and neither is optional.

**The refusal stays unambiguous.** Every route in this library asks exactly one
action, and `{:denied, reason}` carries the host's own reason untouched. Two
questions per request would hand a caller a refusal reason without saying which
question earned it.

**`EhSurveys.Access` has to say what a yes means.** The gap "instead" leaves is
a host granting `:export_evidence` while believing it narrower than a read, and
the fix is documentation rather than a second question: the action's own
documentation states that a yes hands out the answers, the pinned question
text, the captured geometry and the canonical bytes — everything `{:read, id}`
gives and more. Both shipped adapters already refuse it by allow-list, so no
shipped configuration exports anything.

**The scope rule still applies, and by reuse rather than by repetition.**
`EhSurveys.Results.submission/2` resolves a grant's scope through
`EhSurveys.Store.Filters.scope/2` and then compares the record's own scope to
it in a private clause. An export cannot call `submission/2` — that would ask
`{:read, id}` — so the comparison becomes a public function of `Filters` with
two callers instead of a rule written twice. A record outside the scope is
`{:error, :not_found}` here for the same reason it is there (ADR 0024): "it
exists, but not for you" is the disclosure the isolation exists to prevent.

## What the bundle is

**A struct, carrying the bytes as bytes.** The alternative — a map with string
keys, ready for an encoder — was rejected on one concrete ground: canonical
bytes are binary, JSON has no binary, and a core that produced an
encoder-ready map would have to base64 them. That is a transport decision, and
it would be made in the package that has no transport, for a consumer writing
the bytes to a file who would then have to undo it. So the core hands out
bytes and `eh_surveys_web` encodes them, which is one serialiser per package
and each honest about its medium. It is also what `EhSurveys.Web.Json` already
requires of itself: every body there is built by hand from an explicit list of
members, so that a member added to a struct later does not silently start being
published.

**The layout's first job is to separate what the digest covers from what it
does not.** Fifteen payload members are inside the bytes (`canon-v1` §6.1); the
record's identifier, the moment it was received, its state, what it supersedes
and its `scope` are columns beside them and are in no digest at all. A bundle
that listed all of those as one flat map would invite a reader to believe the
digest secured the lot. So the members the bytes cover sit under `payload`, and
everything else sits beside it.

**The projection is the path, and that is why it is one list.** The payload's
four collections — `answers`, `path`, `questions` and `ink` — are all keyed by
the path: `questions` carries an entry for every presented node, §6.4.2 makes a
key appear in `answers` if and only if it is on the path as `answered` and is
neither a `statement` nor a `signature`, §6.6.4 does the same biconditional for
`ink`, and §6.6.5 forbids a repeated key. So the path is a spine, and one
ordered list of steps carries every fact in those four collections **exactly
once**, in presentation order, which is the order a renderer draws in.

That the list is *not shaped like the payload* is the point rather than a cost,
and it is what answers the reserved decision above. A projection shaped exactly
like the payload is an offer to compare it with the bytes — which is
`EhSurveys.Submission.load/1`'s job and not a reader's, and a reader who ran
that comparison and lost would conclude the record was broken when what had
drifted was the projection. A list in presentation order cannot be mistaken for
the payload, so nobody digests it.

`value` is `nil` wherever the type or the outcome solicits no stored value, and
the step's own `outcome` says which — the payload's own scheme (§6.4.3), where
distinguishing *not shown* from *skipped* from *refused* is the reason the path
is recorded at all. `nil` is never an answer.

**Nothing consults the current definition.** §8.3 forbids it, and the question
text in a bundle is the record's own pinned snapshot (§6.5.1). The definition
slug and version are in `template` because the payload has them there, and no
row is read for them.

**`Inspect` redacts, and more carefully than `EhSurveys.Submission`'s does.** A
bundle carries the answers, the geometry *and* the bytes, so it is the most
leakable value in this library, and the leak that actually happens is an error
tracker printing a struct. Both the bundle and one step redact.

**`verify/1` is `M20`'s function.** It hands the bundle's own `assurance`,
`digest` and `bytes` to `EhSurveys.Verification.check/3`. That is not
verification written a second time; it is the same check over the same bytes,
and it inherits the five answers — including the `:not_sealed` / `:incomplete`
distinction the next section needs. The verdict is **computed, never stored**:
a member holding a conclusion would be a member that can go stale, and the
reader is meant to be pointed at the check rather than handed its result.

`check/3` is a new arity on that function and the review is what asked for it.
Asking through a `EhSurveys.Verification.Seal` meant building one, and a seal's
`id` is `String.t()` because a store listed it — while a bundle of a record
that was never stored has none to put there. Factoring the check so a caller
holding the three facts can ask it directly is smaller than a second
implementation and truer than a struct whose own type says the value cannot be
there.

## What a `:plain` record's bundle says

It exports, and it says `bytes: nil` and `digest: nil`, and `verify/1` answers
`:not_sealed`.

That is the vocabulary `EhSurveys.Verification.Verdict` already documents —
`:not_sealed` is "a `:plain` record; there are no bytes and no digest, and that
is what `:plain` promises. Not a failure", while `:incomplete` is a record
whose level and bytes disagree. Refusing to export a `:plain` record would
present an absence as a failure; inventing a third word for it would be `M20`'s
distinction restated by a module that could get it wrong. The projection is
whole either way: a `:plain` record has answers, a path and a pinned question
snapshot, and all of that is real. What it does not have is a proof.

## An export releases what a sweep may not, and that is not a contradiction

ADR 0023 constrains `EhSurveys.Verification` so that "no answer value, no
canonical byte and no projection leaves a sweep" — and this milestone's whole
deliverable is a value carrying all three. Stated plainly so that nobody reads
`EhSurveys.Verification.Seal` and concludes `M22` broke the rule:

**a sweep asks nobody, and an export asks.** The sweep's freedom from
`EhSurveys.Access` was bought with that constraint: it names no record and no
actor, so an authorisation question would have had nothing to authorise about,
and what makes leaving it unasked safe is that it returns verdicts. An export
names one record and one actor, goes through `{:export_evidence, id}` before
the store is read, and is refused by both shipped adapters. The two are the
same trade made in opposite directions, and neither is a default.

## What it costs

A module and two structs in the core, one function on
`EhSurveys.Store.Filters`, a body and a route in `eh_surveys_web`, and three
sentences of documentation on `EhSurveys.Access`.

It moves one existing test: `EhSurveys.Web.ParityTest` asserts that the router
asks neither `:export_evidence` nor `:erase`. Half of that becomes false on
purpose, and `:erase` stays — an erasure has no route and ADR 0023 says why.

## What it does not cost

**No new `EhSurveys.Store` callback**, and therefore no change to the mock
stores in three packages. An export reads a record through
`fetch_submission/2`, which is the callback `EhSurveys.Results.submission/2`
already uses. If this milestone finds itself adding a callback, that is the
signal to read ADR 0016 again.

**No migration and no schema version.** `M22` writes nothing and reads no
column that is not already read. The schema stays at 4.

**No eleventh action**, no `spec/` edit, no vector, no new `jsonb` location,
and no change to `canon-v1`. Nothing here is stored.

**No archive, no markup, no file.** ADR 0016 narrowed this milestone to a data
structure and a documented layout; §4 promises a frontend contract with no
markup, no CSS classes and no framework assumptions. The renderer is about
twenty lines in an example (`M31`).

## Scope

In: `EhSurveys.Evidence` with a pure `of/1` over a record a caller holds, an
authorised `export/2`, and `verify/1`; `EhSurveys.Evidence.Bundle` and
`EhSurveys.Evidence.Step`; the public scope comparison on
`EhSurveys.Store.Filters` and `EhSurveys.Results` reading it; `Json.evidence/1`
and `GET /submissions/:id/evidence`; the `EhSurveys.Access` documentation of
what a yes to `:export_evidence` hands out; the ADR recording the action
decision and the projection's shape; `docs/design.md` gaining the export
surface where it lists the read ones; and the `README` sentence that still says
the signed tier and the bundle are not shipped.

`of/1` is in deliberately, and it is not a way around the door: a caller
holding a record already holds everything a bundle contains, so `of/1`
discloses nothing new — the same reading that lets a caller holding a record
verify it with `EhSurveys.Submission.verify/1` because getting it past a read
was the authorisation (ADR 0023). `export/2` is the door.

Out: a second read path with filters or paging — an export names one record;
any conformance addition, because the scope comparison is library code over the
record's own scope and not a store's filter, so there is no implementation for
it to differ between; a bundle over a *chain* of corrections, which is a read
of several records and would need the supersession rule `EhSurveys.Results`
owns; a signed or detached manifest, which is `:timestamped`'s question and
`M29`'s; and any verdict about whether a record is *good enough* for a purpose,
which is §1.1's "what each level does not prove" and is nobody's here.

## Definition of done

1. **`EhSurveys.Evidence.export/2` asks `{:export_evidence, id}` and nothing
   else**, before the store is read, and a test asserts the action asked is
   exactly that one — not `{:read, id}` as well.
2. **A record outside the grant's scope is `{:error, :not_found}`**, under all
   three of ADR 0024's cases, and the rule is the same function
   `EhSurveys.Results.submission/2` uses rather than a second copy of it. A
   test asserts an export and a read agree about a record in a foreign scope.
3. **The bundle's bytes are bit-for-bit `EhSurveys.Submission.bytes/1`**, and
   its digest verifies against **those bytes**. Written so that a regression
   reversing the direction — verifying against a re-encoding of the projection
   — fails: `verify/1` is computed from the bundle's members, so a bundle whose
   projection has been perturbed still answers `:ok`, and one whose bytes have
   been perturbed answers `:digest_mismatch`. That is `canon-v1` §8.2 as an
   assertion rather than a comment.
4. **The projection is total and lossless against the payload's four
   collections.** A test over a record holding an answered question, a
   `statement`, a `skipped` node, a `refused` node and a signature asserts
   that the steps are in path order, that there is exactly one step per path
   entry, that every `answers` key appears as a step `value` and no other step
   carries one, that every `ink` key appears as a step `ink` and no other step
   carries one, and that each step's label, hint, gate, type and options are
   the record's pinned snapshot.
5. **A `:plain` record exports.** `bytes` and `digest` are `nil`, `verify/1`
   answers `:not_sealed`, the projection is whole, and no member reports the
   absence as a failure.
6. **The layout is documented where a reader will meet it**, and says which
   members the digest covers and which it does not, that the bytes are the
   record and the projection is not, and how a reader checks the record with
   nothing but the two specifications (§8.1).
7. **`Inspect` on a bundle and on a step reveals no answer, no coordinate and
   no byte**, and a test asserts it — the same discipline
   `EhSurveys.Submission` and `EhSurveys.Verification.Seal` keep, over a value
   that carries strictly more.
8. **`GET /submissions/:id/evidence` is one call to `EhSurveys.Evidence.export/2`
   and adds nothing to it** (ADR 0019). The bytes go out base64-encoded and the
   body says so; the strokes travel here and only here, which is the contrast
   `EhSurveys.Web.Json.record/1` already promises. `EhSurveys.Web.ParityTest`
   asserts the router now asks `:export_evidence`, still never asks `:erase`,
   and that the two surfaces hand out the same bundle.
9. **`EhSurveys.Access` says what a yes to `:export_evidence` hands out**, and
   an ADR records the one-action decision, the projection's shape and why an
   export may release what a sweep may not.
10. All gates green in all three packages, both PostgreSQL versions, and the
    five scripts. `/code-review high` and CodeRabbit both answered in writing.
    No `TODO`/`FIXME`; every public function documented.

## Decisions taken

ADR 0028 records the two decisions this milestone existed to make — which
action an export asks, and how the bundle avoids becoming a second source of
truth — and their consequences. The rest, including what the reviews changed:

- **An export asks `{:export_evidence, id}` instead of `{:read, id}`, not as
  well as it.** The reservation did not notice this decision at all, and it is
  the one the work order had to make first. "As well as" reads careful and
  creates exactly the coupling ADR 0023 refused in the other direction — no
  host could grant an export without granting a read — and it widens something
  real: a `:read` reference is a **slug** for a collection, so a host writing a
  `{:read, _}` clause to satisfy an export's second question has granted the
  record page, the answer page and the tally with it. The gap "instead" leaves
  is closed in `EhSurveys.Access`, which now says a yes to this action hands
  out the answers, the pinned question text, the geometry and the bytes.

- **The scope rule is shared, not repeated.** An export cannot call
  `EhSurveys.Results.submission/2` — that would ask `{:read, id}` — so the
  comparison became `EhSurveys.Store.Filters.in_scope/2` with two callers.
  `EhSurveys.Results` lost its private copy. A test asserts the two paths agree
  about a record in a foreign scope, which is the assertion that keeps them
  from drifting; no conformance check was added, because the comparison is
  library code over the record's own scope rather than a store's filter, so
  there is no second implementation for it to differ between.

- **The projection is one ordered list, and its shape is the argument.** The
  payload's four keyed collections are all keyed by the path, so the path is a
  spine and one step per path entry carries every fact exactly once. The
  tempting alternative — hand out the fifteen members as the payload spells
  them — was rejected because a projection shaped like the payload is an offer
  to compare the two, and a reader who ran that comparison and lost would
  conclude the record was broken when what had drifted was the projection. That
  comparison is `EhSurveys.Submission.load/1`'s and it is already done before a
  bundle exists.

- **The verdict is computed, not carried.** A member holding a conclusion is a
  member that goes stale and a member is where a reader stops looking, so
  `verify/1` is a function pointed at `canon-v1` §8.1 rather than a field. It
  is also what makes the direction assertable: perturbing a bundle's projection
  leaves `:ok` and perturbing its bytes gives `:digest_mismatch`, so a
  regression that verified against a re-encoding fails both halves.

- **A `:plain` record exports and says `:not_sealed`.** `M20`'s vocabulary,
  unchanged: `:not_sealed` is what `:plain` promises and `:incomplete` is a
  record whose level and bytes disagree. Refusing to export would present an
  absence as a failure, and a third word would be that distinction restated by
  a module that could get it wrong.

- **A struct carrying bytes as bytes.** An encoder-ready map would have made
  the core base64 the bytes — a transport decision taken in the package with no
  transport, for a consumer writing them to a file who would then undo it.
  `eh_surveys_web` encodes them, and its body is built by hand from an explicit
  list of members like every other, so a member added later does not silently
  start being published.

- **The strokes travel in the bundle and nowhere else.** `Json.record/1` said
  so before this milestone existed and now it is true: `GET /submissions/:id`
  reports that geometry was captured and its dimensions, and the coordinates
  are the export's.

- **`dedup_key` is not in the bundle.** Which of a host's slots a record
  occupies is a fact about storage rather than about what was answered, which
  is what `EhSurveys.Submission.dedup_key/1` already says, and `canon-v1` §6.1
  is exhaustive about the record.

- **Nothing was added to `EhSurveys.Store`.** An export reads through
  `fetch_submission/2`, the callback a named read already uses, so the mock
  stores in three packages are untouched and the count stays at sixteen —
  which pitfall 16 named as the signal to re-read ADR 0016 if it moved.

### What the reviews changed

`/code-review high` found four, and all four are fixed:

1. `verify/1` built an `EhSurveys.Verification.Seal` with `id: bundle.id`,
   while that struct's own `@type` declares `id: String.t()` — and a bundle of
   a record that was never stored has `nil`. Dialyzer cannot see it, because
   the types overlap. Widening `Seal.t()` would have relaxed what a store may
   answer to `list_seals/3`, where `ascending!/3` compares ids, so the check
   was factored instead: `EhSurveys.Verification.check/3` takes the three facts
   the check is about, `check/1` is one line over it, and no seal is invented.
2. `Inspect` on a bundle reached three levels in — `bundle.payload.template.slug`
   — and therefore **raised** on a partially built struct, which
   `@enforce_keys` permits. An `Inspect` that raises turns the error-tracker log
   line the redaction exists for into a second crash. Both implementations are
   now total, and the bundle prints its payload through the payload's own
   `Inspect` rather than repeating the redaction in a second place.
3. The shared scope rule was named `covers?/2` and answered
   `{:ok, boolean()}` — a `?` name that is not a predicate, beside
   `matches?/3` in the same module, which is. The failure is not only
   aesthetic: a caller who guesses wrong about which wrapped boolean meant
   "out of scope" turns another tenant's record into a `200`. It is
   `in_scope/2` answering `:ok | :out_of_scope | {:error, errors}`, so the
   answer that must become `:not_found` has a name instead of a polarity.
4. `export/2` documented that `load/1` "compared the re-encoding to the stored
   bytes", which is a claim about every level while the comparison happens from
   `:sealed` up. At `:plain` there are no bytes and nothing is compared, so the
   guarantee was vacuous rather than earned — the same class as `M21`'s warning
   claiming a record could be erased where `Erasure` refuses. The sentence now
   says which levels it holds for.

CodeRabbit found one, it did not overlap, and it was real:

5. The paragraph added to `docs/design.md` §4 was inserted **between** the
   descriptor's sentences, and it refers to "the same sentence" — which is
   §4's "no markup, no CSS classes, no framework assumptions". That sentence
   came after it, so the reference pointed forward at something the reader had
   not met, and the paragraph's closing "this paragraph" had come to mean
   itself. Moved after the descriptor's paragraph ends, and the pointer names
   the sentence.

   The lesson is the same one as `M21`'s fourth finding in a different medium:
   the argument was right and the placement quietly made it unreadable. A
   paragraph asserting *the same rule applies to me* has to stand where the
   rule has already been stated.

## Verification

- core: **296 doctests, 4 properties, 1407 tests**, 99.8% coverage, Dialyzer
  clean, credo clean, zero runtime dependencies
- `eh_surveys_postgres`: 3 doctests and 148 tests on PostgreSQL **16 and 18**,
  including the 76-point contract suite, unchanged
- `eh_surveys_web`: 8 doctests and **95** tests, Dialyzer clean
- 56 canon and 30 flow vectors; core-only, conformance, vector-coverage,
  scheme-only neutrality and web all green
- schema still at version **4**; `EhSurveys.Store` still has sixteen callbacks;
  the definition checksum is still `d3`; the action vocabulary is still ten
- the bytes are the record's own, and it is proved rather than asserted:
  `EhSurveys.EvidenceTest` asserts they are bit for bit
  `EhSurveys.Submission.bytes/1`, that the digest verifies against **them**,
  and — the assertion a regression would fail — that `verify/1` answers `:ok`
  over a perturbed projection and `:digest_mismatch` over perturbed bytes
- a reader needs nothing of ours: `EhSurveys.Web.RouterTest` decodes the
  base64 body, hashes it with `:crypto` and compares it to the digest, with no
  call into this library at all
