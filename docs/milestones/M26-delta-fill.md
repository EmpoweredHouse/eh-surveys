# M26 — `Delta`, graph-aware

Phase: 6 · Estimate: 3d · Status: done · Depends on: M13, M19 and M35

> This file was a **reservation** until the work started, written the way
> `M21`'s and `M22`'s were: the constraints already settled were recorded, so
> that the work order written later inherited them rather than rediscovering
> them. The reserved decision is under "The decision this milestone must not
> make by accident" and is unchanged. Everything else was written when the work
> began.
>
> `M22` found the limit of that pattern — a reservation records the arguments
> somebody has already had, not a survey of the ones still waiting — and this
> milestone met it again in the same shape. The reservation fixed the
> truthfulness gate and never mentioned the second one: `config` is not one of
> `canon-v1` §6.5's five members, so an answer can survive the text unchanged
> and fail the rules.

## Goal

Let a returning respondent answer only what actually needs answering, without
the record ever claiming they answered something they did not see.

## Read first

`docs/design.md` §2.2 (`questions.key` as cross-version question identity, which
is what makes this possible at all), §2.7's cross-version paragraph (the same
key rule, read the other way), §4 (**there is no cursor**, and every delivery
mechanism is a loop around pure functions) and §4.1 (author-defined order);
`spec/canon-v1.md` §6.4.2, §6.5, §6.5.1 and §6.5.2 (what a record holds for a
question, and why the text is in it at all); `spec/flow-v1.md` §6.4.1 to §6.4.3
(a draft may retain an answer off the path, and completion prunes — "pruning is
not an optimisation"); ADR 0016 (why `M26` survived the retirement and what it
must not become), ADR 0020 (a transition returns no record, and which question
is being asked is the graph's answer rather than a stored cursor); current
`EhSurveys.Draft`, `EhSurveys.Runner`, `EhSurveys.Flow`, `EhSurveys.Definition`
and `EhSurveys.Policy`.

## What is already settled, and is not to be reopened

**It keys on `questions.key`, never on a surrogate.** That is what the stable
key is for (§2.2), it is what `EhSurveys.Results` already does across versions,
and it is the single dependency ADR 0016 named when it kept this milestone.

**It is pure, and it adds nothing external.** ADR 0016 kept `M26` because
"graph-aware delta is pure, needs nothing external". No `EhSurveys.Store`
callback, no scheduler, no process. A host reads the previous record through
`EhSurveys.Results.submission/2` — which is `{:read, id}`, already authorised —
and hands it in.

**There is no cursor, and this must not introduce one.** §4 is explicit: which
question is being asked is derived from the published version's analysed graph
and the answers recorded so far, recomputed every time, "so a respondent who
changes a branching answer reroutes without anything having to be invalidated".
A delta that produced a stored list of *questions still to ask* would be a
cursor with a new name, and the first branching answer would invalidate it.
Whatever `Delta` answers with, the Runner has to be able to take it from there
and recompute.

**It is graph-aware, and that is not a decoration.** A carried-forward answer
can change the route, so the questions that need asking are not a set
difference of keys: a node nobody ever reached may now be reachable, and one
that was answered may now be unreachable. The library already owns the function
that answers this — the traversal — and `Delta` composes with it rather than
reimplementing the reasoning.

**It is not an obligation schedule.** ADR 0016 retired `M27` for being one, and
this is the milestone most likely to grow into it by accident. `Delta` takes a
record the host selected; *which* record, for whom, and whether anybody owes a
new one needs the host's calendar and its notion of a subject, none of which is
here. `EhSurveys.Policy.review/3` already answers *is this record stale* for a
record somebody chose.

**A completed record is pinned and immutable.** A delta reads the old record
and writes nothing to it; the new fill is a **new** record against whichever
version it names. Nothing here is a correction — `EhSurveys.Submission.correct/3`
is what supersedes a record, and a returning respondent answering again is not
correcting the last answer they gave.

**Author order stands** (§4.1): nothing is reordered, and options keep the
order the author declared.

## The decision this milestone must not make by accident

**Whether a carried-forward answer is an answer or a default.**

The convenient implementation puts the previous answers into the new draft and
lets the respondent submit. If they submit without touching a carried node,
that node's outcome is `answered` and the new record's `questions` snapshot
carries the **new** version's text — so the record asserts that this person
answered *this* label, with *these* options and *this* hint, when what they
actually answered was a different version's. `canon-v1` §6.5.1 puts the text in
the payload precisely so that a record does not depend on a definition table
being unaltered; a delta that carried answers across changed text would
manufacture, inside that guarantee, the exact statement it exists to prevent.
And §6.5.2 says why it is not a technicality: option labels and guidance text
can be load-bearing in a dispute.

The distinction is checkable rather than a matter of judgement, and `canon-v1`
§6.5 is what makes it so: a record holds exactly `gate`, `hint`, `label`,
`options` and `type` for a question. So **the same question** has a precise
meaning — those five members, equal — and the two cases separate:

- where a key's five members are unchanged between the two versions, the text
  the respondent saw is the same text, and carrying the answer forward asserts
  nothing false;
- where any of them changed, it does, and the node has to be **presented**
  again with the old value offered as a default rather than recorded as an
  answer.

Three things follow, and each is a way to get this wrong. The gate is one of
the five, so a question promoted from `:optional` to `:blocking` is a changed
question even though its words did not move. A `select_one` whose option
**labels** changed is a changed question even though the stored `value` still
resolves. And a question that is new in the newer version has no previous
answer at all, which is the easy case and the one the tests will all cover.

What this milestone must not do is decide the question by writing whichever
code was shorter. The reason it is reserved is that both readings produce a
working feature, and only one of them produces a record that is true.

## The second gate the reservation did not notice

The reserved decision above is about **truthfulness**: may the record say this
person answered this question? There is a second and independent question, and
a naive implementation skips it entirely.

**`config` is not one of the five.** `canon-v1` §6.5 holds `gate`, `hint`,
`label`, `options` and `type` — and `type` is the type's **name**, not its
configuration. A field type's `config` is one of the five permitted `jsonb`
locations and is nowhere in the payload. So two versions of a key can have all
five members equal and different validation:

- a `text` whose `min_length` rose from 2 to 10 — same five members, and a
  previously valid `"Jo"` no longer casts;
- a `number` whose `max` fell from 120 to 100 — same five members, and a
  previously valid `110` no longer casts;
- a `select_many` whose `max_selected` fell from 3 to 2 — same five members,
  same options, and a previously valid three-element answer no longer casts.

And it cuts the other way too, which is why the two gates cannot be folded into
one: a reworded `label` changes what the respondent saw and changes no
validation at all.

So there are two gates, they are independent, and a carried answer passes both
or is not carried:

1. **the same question** — the five members of §6.5, equal;
2. **still acceptable** — the previous value re-cast through *this* version's
   field type.

`Delta` does the casting itself rather than leaving it to whoever seeds the
draft. It has the definition, it is pure, and the alternative is that a host
seeding through `EhSurveys.Draft.put_answer/4` meets the failure halfway
through a loop, with some answers written and some not, and nothing to tell it
which.

## The comparison must use the projection the record was written with

`EhSurveys.Submission` builds the §6.5 snapshot in a private function, from
`EhSurveys.Question.type_name/1` and `EhSurveys.Question.options/1`. If `Delta`
builds its own copy of that shape, then the delta's notion of *unchanged* and
the record's notion of *what the respondent saw* are two implementations of one
spec clause, and the day they drift is the day the guarantee above quietly
stops holding — while every test still passes, because both sides would be
wrong together only by luck.

So the projection becomes one function both callers use — `EhSurveys.Question`
is where it belongs, beside `type_name/1` and `options/1`, and
`EhSurveys.Submission` reads it instead of its private copy. That is the whole
of the refactor and it moves no bytes: the same map, from the same two
functions, in one place.

## What `Delta` answers with

A struct naming the two versions and classifying every key, plus the answers
that are safe to seed.

One classification per **key**, and the vocabulary is the decision above made
explicit rather than a boolean:

- `:carried` — the same question, and the previous answer still casts. Its
  value is in `answers`, already cast, ready to seed.
- `:changed` — the question's own five members moved, so an answer carried into
  it would assert that somebody answered text they did not see. It is asked
  again; the previous value travels in `previous` as context and **not** in
  `answers`.
- `:unacceptable` — the same question, and the previous answer no longer casts
  under this version's configuration. Asked again, previous value in
  `previous`, and reported separately from `:changed` because an author reading
  a delta wants to know which of the two happened: one is a wording change and
  one is a rule change.
- `:unanswered` — this version asks it and the previous record has no answer
  for it, whether because the key is new, because the old route never reached
  it, or because it was reached and skipped, refused or merely presented. A
  skip is an act rather than a value (`flow-v1` §6.4.3), so there is nothing to
  carry, and the previous **outcome** travels for the keys that had one so a
  host can tell *skipped last time* from *never asked*. It is not called
  `:new`: a `statement` and a `signature` solicit no stored value at all
  (`canon-v1` §6.4.2), so they land here on every delta, and calling a question
  that has been in the form for three versions "new" would be false in the one
  case that matters most — the signature a returning respondent must give
  again.
- `:gone` — the previous record answered it and this version does not declare
  it. Nothing to do, and it is reported because a host deserves to know what a
  version change is dropping.

The carried values reach a seed through `answers/1`, which is **computed** and
not a member: one place holds the "exactly the `:carried` values, and nothing
else" invariant, so the suite's both-directions test is testing a function
rather than a coincidence between two members that were built together.

The classification is per key of the **target** version, in the author's
declared order (§4.1), with the `:gone` keys after them — they have no position
in a version that does not declare them.

**The previous version's text comes from the record, not from a definition
table.** `Delta.between/2` takes one record and one definition and reads no
second definition: `canon-v1` §6.5.1 put the snapshot in the payload precisely
so that a reader does not depend on the definition table being unaltered, and a
delta comparing against a re-read old version would be spending that guarantee
rather than using it. It also means the comparison still works when the old
version has been archived.

**The target must be published.** `EhSurveys.Runner.start/3` already refuses to
fill a draft definition, and a delta onto one would be a prefill against text
nobody has frozen — the same falsification a step earlier, where it is harder
to see.

## How a fill is seeded, and why the traversal still decides the route

`EhSurveys.Runner.start/3` gains one option — the carried answers — and opens
its draft with them recorded. Nothing else about the loop changes, and in
particular **no cursor appears**: the position is still recomputed from the
draft and the analysed graph every time, so a respondent who changes a carried
branching answer reroutes with nothing to invalidate (§4).

That composition is what makes "graph-aware" free rather than a feature:

- a `:carried` answer to a node the new route **does not** reach simply sits in
  the draft, and completion prunes it — `flow-v1` §6.4.1 permits exactly that
  and §6.4.2 requires the pruning. `Delta` needs no reachability analysis of
  its own to be safe here, and one would be wrong: which nodes are reachable
  depends on the answers, which is the thing being seeded.
- a node the previous route never reached is now reachable if the carried
  answers route to it, and it is `:unanswered`, so it is asked. No set
  difference of keys could have got that right.

What a seeded draft is **not** is a partially completed fill. It is a draft
holding answers, exactly as a resumed one is, and `EhSurveys.Runner.resume/4`
already treats those two cases as the same operation.

## What it costs

`EhSurveys.Delta` and its struct in the core, the §6.5 projection moved onto
`EhSurveys.Question` with `EhSurveys.Submission` reading it, and one option on
`EhSurveys.Runner.start/3`.

## What it does not cost

**No `EhSurveys.Store` callback**, so the mock stores in three packages are
untouched and the count stays at sixteen. A host reads the previous record
through `EhSurveys.Results.submission/2` — `{:read, id}`, already authorised —
and hands it in.

**No new action.** `Delta` reads nothing and authorises nothing: it is a pure
function over a record the caller already holds, which is the reading ADR 0023
established for `EhSurveys.Submission.verify/1` and `M22` used again for
`EhSurveys.Evidence.of/1`.

**No migration, no schema version, no `spec/` edit, no vector, no new `jsonb`
location, and no change to `canon-v1`.** Nothing here is stored. The record a
delta-seeded fill completes into is an ordinary record, and the suite proves
that rather than asserting it.

**No cursor**, for the reason above.

## Scope

In: `EhSurveys.Delta` with a pure function from a previous record and a target
definition to a classification and the carried answers; the five-outcome
vocabulary; the two gates and the casting; the §6.5 projection shared with
`EhSurveys.Submission`; the seed option on `EhSurveys.Runner.start/3`; the ADR
recording the truthfulness decision and the two gates; and `docs/design.md`
gaining the delta surface where it describes cross-version identity.

Out, and each for a stated reason:

**An HTTP route.** Opening a fill seeded from a previous record is a read of
that record *and* a draft open — two authorities in one request — and `M22`
settled that one route asks one question (ADR 0028). The Elixir API composes
the two explicitly, in the host's own code, where the order and the failure
mode are visible. ADR 0019 requires the router to add no capability the Elixir
API lacks and does not require the reverse; `EhSurveys.Fill.fields/2`,
`EhSurveys.Results.stream/3` and erasure already have no route.

**Choosing which record to delta from.** That is a per-subject question needing
the host's notion of a subject, which is the obligation model ADR 0016 retired
with `M27`. `Delta` takes the record it is given.

**Deciding whether a delta is warranted at all** — whether the previous record
has gone stale, or the new version is worth re-asking. `EhSurveys.Policy.review/3`
answers the first for a record the host selected, and the second is the host's.

**Carrying an outcome forward.** Only `answered` values carry. A skip and a
refusal are acts the respondent performed against a particular form at a
particular moment, and replaying one as though it happened again is the same
falsification the reserved decision refuses, in the one case where it would be
easiest to excuse.

**Anything about the previous record's ink.** A signature is a declaration of
intent about a document, and the document is what changed. `docs/design.md`
§1.2's reading of `:signed` — the signature is a property of the form — is what
makes replaying a signature onto a new version indefensible; no geometry
carries, at any level, ever.

**A delta between two records**, or across a chain of corrections. A delta's
inputs are one record and one definition version.

## Definition of done

1. **A key whose five §6.5 members are unchanged and whose previous answer
   still casts is `:carried`, and its value is in `answers/1`.** A test asserts
   the reverse containment too: `answers/1` holds a value for every `:carried`
   key and for no other. A delta onto the **same** version carries everything
   that was answered, which is the case a re-verification runs.
2. **A key whose five members moved is `:changed` and is not in `answers`**,
   with a test per member — a reworded `label`, an altered `hint`, a promoted
   `gate`, a changed option **label** at an unchanged value, and a changed
   `type` name. The gate and the option label are the two a naive
   implementation misses, and the test names why.
3. **A key whose members are unchanged but whose previous answer no longer
   casts is `:unacceptable`**, over at least a tightened `min_length`, a
   lowered `max` and a lowered `max_selected` — the three cases where `config`
   moved and the payload snapshot did not.
4. **`:unanswered` and `:gone` are reported**, `:unanswered` covering all of
   its causes — a key new in this version, one the old route never reached, and
   one reached and skipped, refused or presented — with the previous outcome
   travelling where there was one and `nil` where the key was never on the
   path. A test asserts that a skipped and a refused node carry no value, and
   that `:gone` reports what the version change is dropping.
5. **The projection is one function.** `EhSurveys.Submission` uses
   `EhSurveys.Question`'s, and a test asserts that the snapshot a record
   carries and the one a delta compares against are byte-identical for the same
   question — which is the assertion that keeps the two from drifting.
6. **A delta-seeded fill produces an ordinary record.** A test fills a
   definition normally, deltas onto the same version, seeds a fresh draft,
   answers only what the delta said to ask, and asserts the completed record's
   canonical bytes are identical to a record filled from scratch with the same
   answers at the same moments. That is the proof that seeding is not a second
   way to make a record.
7. **The route is the graph's, not the delta's.** A test carries a branching
   answer forward and asserts the new fill routes accordingly, that a carried
   answer to a node the new route does not reach is **pruned** at completion
   and absent from the record, and that a node the old route never reached is
   asked.
8. **A signature does not carry**, at any level, and neither does an outcome. A
   test asserts both, and asserts that a `:signed` definition's blocking
   signature is still asked of a returning respondent.
9. **No `EhSurveys.Store` callback, no migration, no new action**, and the
   schema stays at 4 — asserted the way `M21` and `M22` asserted it.
10. **A draft target, and a record of another slug, are refused**, with
    distinct messages: one is a form nobody froze and the other is a caller
    holding the wrong record.
11. `docs/design.md` says where delta-fill sits, and an ADR records the
    truthfulness decision, the two gates and what does not carry.
12. All gates green in all three packages, both PostgreSQL versions, and the
    five scripts. `/code-review high` and CodeRabbit both answered in writing.
    No `TODO`/`FIXME`; every public function documented.

## Decisions taken

ADR 0029 records the decision this milestone existed to make — an answer
carries only if the new record would be telling the truth about it — and the
second gate the reservation did not notice. The rest, including what the
reviews changed:

- **Two gates, ordered, and the order is an argument.** Truthfulness is asked
  first, so a question whose wording moved is `:changed` whatever its rules now
  say. Casting first would do work whose result is discarded and, worse, would
  report a rule change over a question that had really had its wording
  rewritten — sending an author to look at a validator they never touched.

- **Five outcomes rather than a boolean**, because two gates decide and a
  reader is owed which one closed. `:changed` and `:unacceptable` are separate
  because they send an author to different parts of their own form.

- **`:unanswered`, not `:new`.** Every `statement` and every `signature` lands
  there on every delta, because they solicit no stored value at all
  (`canon-v1` §6.4.2). Calling a signature that has been in the form for three
  versions "new" would be false in the case that matters most. The previous
  path outcome travels beside it and is `nil` for a key that was never on the
  path, so *skipped last time* and *never asked* stay distinguishable.

- **`section` is deliberately not in the comparison**, so a question moved to
  another page carries its answer. A section is a page boundary and not a
  heading (ADR 0026) and is in no record, so nothing is misstated — and the
  unification below is what makes that safe rather than lucky: adding a member
  to the projection would now break the canon corpus, because the same
  function writes the record.

- **The delta decides answers and the graph decides the route**, so
  "graph-aware" cost nothing. A carried answer to an unreachable node is
  pruned at completion, which `flow-v1` §6.4.1 permits and §6.4.2 requires,
  and a reachability analysis inside the delta would have been *wrong* —
  what is reachable depends on the answers being seeded.

- **The seed goes in through `EhSurveys.Draft.put_answer/4`**, so it is cast,
  gated and stamped like any answer, at the draft's `started_at` because an
  answer carried into a draft was not given after it opened. A seed this
  version will not accept is an error at `start/3` rather than a draft nobody
  can finish.

- **`EhSurveys.Fill.open/2` inherited the option with no code**, because it
  already passes its options through — so a store-backed delta-fill works and
  there is no second seeding path to keep in step.

- **No HTTP route**, and the reason is one day old: seeding a fill from a
  previous record is a read of that record *and* a draft open, and ADR 0028
  settled that one route asks one question. The Elixir API composes the two in
  the host's own code, where the order and the failure mode are visible.

- **Nothing was added to `EhSurveys.Store`** and no action was added: a delta
  is pure over a record the caller already holds, so it discloses nothing new
  (ADR 0023's reading, used again by ADR 0028). Sixteen callbacks, ten actions,
  schema 4, and the corpus unmoved.

### What the reviews changed

`/code-review high` found three, and all three are fixed:

1. The per-key struct was `EhSurveys.Delta.Question`, colliding with
   `EhSurveys.Question` inside the one module that must use both — which is
   why that module carried `alias EhSurveys.Delta.Question, as: Decision` to
   stay readable. A submodule its own parent refuses to call by name is a
   badly named submodule, and any host aliasing both would have had to invent
   the same rename. It is `EhSurveys.Delta.Decision` with the field
   `decisions`, which parallels `Evidence.Payload.steps` holding
   `Evidence.Step`.
2. The fixtures simulated a version change by publishing a shaped definition
   at **version 1** — the version the previous record was filled against. A
   published definition is immutable, so that pair cannot exist, and every
   classification test was asserting over a history the library forbids.
   Shaped targets publish as version 2, the same-version delta is its own
   test, and the version pair is now asserted in both.
3. The `Inspect` implementation piped outcome frequencies through
   `Enum.sort/1` into `Map.new/1`, so the sort's result was discarded by the
   next call while reading as an ordering guarantee.

CodeRabbit found three. One was stale, one was real, and the stale one led to
the most valuable finding of the milestone:

4. It asked for `EhSurveys.Submission` to use `EhSurveys.Question.snapshot/1`
   — which this milestone had already done. But following the pointer found a
   **third** copy of the §6.5 projection, in
   `EhSurveys.Store.Submission.snapshot/2`, with its own `snapshot_options/1`
   and its own documentation claiming to be "the one thing a record and a
   definition have to agree about". Two functions each documented as the one
   place, and it is the copy that matters most: that comparison is what
   `EhSurveys.Submission.load/1` uses to decide stored rows still describe the
   record. A drift between it and `Question.snapshot/1` would have made the
   load check *and* the delta wrong at once, invisibly, because they would have
   had to be wrong together to be noticed — which is the exact sentence ADR
   0029 was written to justify. It now maps `Question.snapshot/1` over the
   path, and a test asserts all three agree for one question.

   The lesson is about the search rather than the fix: the unification was
   argued for on the grounds that a second copy is invisible, and it was
   carried out against the two copies that were easy to find.

5. The refusal for a non-map `:answers` interpolated `inspect(other)` — so a
   host passing a keyword list of answers would have had a respondent's
   answers rendered into an error message, which travels to a log line, an
   error tracker and out through `EhSurveys.Web.Json.error/1`'s params. That is
   precisely where every `Inspect` in this library refuses to put them. The
   library's other `is %{given}` refusals interpolate a *configuration* a host
   chose — an atom, a scope map; this one would have interpolated content. The
   message names the shape and not the value, with a comment saying why it
   departs from the convention.

6. The work order still said `:new` in one sentence after the vocabulary became
   `:unanswered` — documentation naming a value the code does not have.

## Verification

- core: **302 doctests, 4 properties, 1435 tests**, 99.8% coverage, Dialyzer
  clean, credo clean, zero runtime dependencies
- `eh_surveys_postgres`: 3 doctests and 148 tests on PostgreSQL **16 and 18**,
  including the 76-point contract suite, unchanged
- `eh_surveys_web`: 8 doctests and 95 tests, Dialyzer clean
- 56 canon and 30 flow vectors; core-only, conformance, vector-coverage,
  scheme-only neutrality and web all green
- schema still at version **4**; `EhSurveys.Store` still has sixteen callbacks;
  the action vocabulary is still ten; no `spec/` file and no vector moved
- moving the §6.5 projection moved **no bytes**, and the corpus is what proves
  it: the same 56 canon vectors pass with one function writing what three
  wrote
- a delta-seeded fill is not a second way to make a record, and it is proved
  rather than asserted: `EhSurveys.DeltaTest` fills a definition from scratch
  and from a seed and asserts the canonical bytes, the digest, the path and the
  pinned snapshot are identical
- the route is still the graph's: a carried branching answer reaches a
  different terminal, a carried answer off the new route is pruned out of the
  record, and a node the old route never reached is asked
