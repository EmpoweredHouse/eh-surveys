# 0029 — A carried answer must not make the new record lie

Date: 2026-09-10 · Status: accepted · Amends `docs/design.md` §2.2, and adds
§4.2 · Concerns `M26`

## Context

A form filled last year is filled again this year, often against a newer
version of the same document. Asking all of it again wastes somebody's
afternoon. Carrying all of it forward is what almost every implementation of
this feature does, and in this library it would produce a false record.

`M26` survived ADR 0016's retirement because graph-aware delta is pure and
depends only on the cross-version `questions.key` that already exists. What the
retirement did not settle is the question the feature turns on, and the
reservation in `M26`'s milestone file fixed half of it.

## The decision

**An answer carries only if the new record would be telling the truth about
it.**

`canon-v1` §6.5.1 puts the question text inside the payload so that a record
does not depend on the definition table being unaltered: the text is what
*that* respondent saw. §6.5.2 says why the detail matters — option labels and
guidance text can be load-bearing in a dispute, which is why `hint` and option
`label`s are in the payload at all.

So consider the convenient implementation: put the previous answers into the
new draft, let the respondent submit, and a node they never looked at is
recorded with outcome `answered` beside the **new** version's snapshot. The
record then asserts that this person answered *this* label, with *these*
options, under *this* guidance. It is a false statement manufactured inside the
guarantee that exists to prevent it, and it is invisible: every byte verifies,
because the bytes faithfully encode the lie.

The distinction is checkable rather than a matter of judgement, and §6.5 is
what makes it so: a record holds exactly `gate`, `hint`, `label`, `options` and
`type` for a question. **The same question** therefore has a precise meaning —
those five, equal — and a carried answer requires it.

Three consequences that a shorter reading of "the same question" would miss.
The **gate** is one of the five, so a question promoted from `:optional` to
`:blocking` is a changed question although no word moved. An option whose
**label** changed is a changed question although the stored `value` still
resolves. And `type` is in the payload, so a `text` that became a `long_text`
is changed even where every answer would still cast.

## The second gate, which the reservation did not notice

**`config` is not in the payload.** `type` is the type's *name*; a field type's
configuration is one of the five permitted `jsonb` locations and reaches no
record. So the five members can be identical while the validation is not:

- a `text` whose `min_length` rose from 2 to 10, over a previously valid `"Jo"`;
- a `number` whose `max` fell from 120 to 100, over a previously valid `110`;
- a `select_many` whose `max_selected` fell, over a previously valid answer.

And it cuts the other way: a reworded `label` changes what the respondent saw
and changes no validation at all. The two questions are therefore independent
and neither implies the other, so a carried answer passes **both** gates:

1. the same question — the five §6.5 members, equal;
2. still acceptable — the previous value re-cast through *this* version's field
   type.

They are **ordered**, and the order is an argument rather than an
implementation detail: truthfulness is asked first, so a question whose wording
moved is reported as `:changed` whatever its rules now say. Casting first would
do work whose result is discarded, and — worse — would report a rule change
over a question that had really had its wording rewritten, sending an author to
look at a validator they never touched.

`EhSurveys.Delta` performs the cast itself rather than leaving it to whoever
seeds the draft: it has the definition and it is pure, and the alternative is a
host discovering the failure halfway through a loop over
`EhSurveys.Draft.put_answer/4`, with some answers written, some not, and
nothing to say which.

## Five outcomes, not a boolean

Because two gates decide, a reader is owed which one closed:
`:carried`, `:changed`, `:unacceptable`, `:unanswered`, `:gone`.
`EhSurveys.Delta.Decision` documents them.

`:changed` and `:unacceptable` are separate because an author reading a delta
wants to know whether a wording change or a rule change is why a question is
being re-asked; the two send them to different parts of their own form.

`:unanswered` is deliberately not called `:new`. It covers a key this version
adds, one the old route never reached, and one that was reached and skipped,
refused or merely presented — and it also covers every `statement` and every
`signature` on every delta, because those solicit no stored value at all
(§6.4.2). Calling a signature that has been in the form for three versions
"new" would be false in the one case that matters most. The previous **path
outcome** travels beside it, and is `nil` for a key that was never on the path,
so *skipped last time* and *never asked* are distinguishable.

## One projection, or the guarantee evaporates

`EhSurveys.Submission` built the §6.5 snapshot in a private function. If
`EhSurveys.Delta` had built its own, the delta's notion of *unchanged* and the
record's notion of *what the respondent saw* would be two implementations of
one spec clause — and the day they drifted, every test would still pass,
because both sides would have to be wrong together to be noticed.

So the projection is `EhSurveys.Question.snapshot/1`, beside `type_name/1` and
`options/1` where it belongs, and `EhSurveys.Submission` reads it. The move is
byte-neutral and the corpus proves it: the same map, from the same two
functions, in one place.

## What never carries

**An outcome.** Only `answered` values carry. A skip and a refusal are acts a
respondent performed against a particular form at a particular moment, and
replaying one as though it happened again is the same falsification in the case
where it would be easiest to excuse — `flow-v1` §6.4.3 already says that
retaining an answer for a node nobody was shown misstates the record, and
replaying an outcome is that rule read forwards.

**A signature, at any level, ever.** `docs/design.md` §1.2 makes the signature
a property of the **form**, and the form is what changed. A geometry replayed
onto a new version would be a declaration of intent about a document nobody
declared it about — which is not a data-quality problem but the whole of what
`:signed` claims to prove.

## The delta decides answers; the graph decides the route

`docs/design.md` §4 says there is no cursor, and `M26` introduces none. A delta
answers *which answers may be reused*; `EhSurveys.Runner.start/3` takes them as
a seed and the position is recomputed from the answers and the analysed graph
every turn.

Two properties fall out rather than being implemented, which is why
"graph-aware" cost nothing:

- a carried answer to a node the new route does not reach sits in the draft and
  is **pruned** at completion — `flow-v1` §6.4.1 permits exactly that and
  §6.4.2 requires the pruning. A reachability analysis inside the delta would
  also be *wrong*, because what is reachable depends on the answers being
  seeded.
- a node the old route never reached is asked if the carried answers route to
  it. No set difference of keys gets that right.

A seeded draft is a draft holding answers and not a partly completed fill, so
`EhSurveys.Runner.resume/4` already treats it as the same thing as any other.
The seed goes in through `EhSurveys.Draft.put_answer/4`, so it is cast, gated
and stamped exactly as a respondent's answer is — at the draft's `started_at`,
because an answer carried into a draft was not given after it opened.

## Consequences

`docs/design.md` gains §4.2 and §2.2's forward reference to delta-fill now
points at it.

`EhSurveys.Question` gains `snapshot/1` and `EhSurveys.Submission` loses its
private copy. `EhSurveys.Runner.start/3` gains one option, and
`EhSurveys.Fill.open/2` inherits it without a line of code, because it already
passes its options through — so a store-backed delta-fill works and no second
seeding path exists.

**No `EhSurveys.Store` callback**, so the mock stores in three packages are
untouched and the count stays at sixteen. **No new action**: a delta is pure
over a record the caller already holds, so it discloses nothing new — the
reading ADR 0023 established for `EhSurveys.Submission.verify/1` and ADR 0028
used again for `EhSurveys.Evidence.of/1`. Getting the record past `{:read, id}`
was the authorisation. **No migration, no schema version, no `spec/` edit, no
vector, no new `jsonb` location.** Nothing here is stored, and the record a
delta-seeded fill completes into is byte-identical to one filled from scratch,
which `EhSurveys.DeltaTest` asserts rather than claims.

## What was rejected

**Carry everything and let the respondent correct it.** Above: it manufactures
a false record, and every byte of it verifies.

**Seed the changed answers as draft answers and mark them somehow.** An answer
in a draft is an answer: `put_answer/4` records the outcome `answered`, and the
traversal and the record both read it. A flag beside it would be a second
notion of "answered" that only the renderer honoured, and the first host to
ignore the flag would ship the false record. The previous value therefore
travels in a member — `previous` — that no seed reads.

**One outcome for "must be re-asked".** Rejected: `:changed` and
`:unacceptable` have different causes in the author's own form, and collapsing
them makes a delta report that a rule is wrong when a label was rewritten.

**Fold `config` into the comparison** — treat a configuration change as a
changed question. Tempting, and it would collapse the two gates into one. It is
wrong in both directions: a configuration change does not alter what the
respondent saw, so reporting it as `:changed` misstates the cause; and a
snapshot comparison alone would let a no-longer-valid answer through, because
`config` is not in the snapshot to be compared.

**An HTTP route.** Opening a fill seeded from a previous record is a read of
that record *and* a draft open — two authorities in one request — and ADR 0028
settled that one route asks one question. The Elixir API composes the two in
the host's own code, where the order and the failure mode are visible. ADR 0019
requires the router to add no capability the Elixir API lacks and does not
require the reverse; `EhSurveys.Fill.fields/2`, `EhSurveys.Results.stream/3`
and erasure already have no route.

**A delta between two records, or across a correction chain.** A delta's inputs
are one record and one definition version. A chain is a read of several records
under the supersession rule `EhSurveys.Results` owns.
