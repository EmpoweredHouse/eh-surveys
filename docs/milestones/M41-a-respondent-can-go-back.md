# M41 — A respondent can go back, which `flow-v1` already assumes they can

Phase: 3 · Estimate: 2d · Status: done · Depends on: M19, M36, and M37
for the reason it exists

> This file is a **reservation with its criteria**, written before any code, and
> it is the third of its kind in a row. `M39` was a missing struct member, `M40`
> a missing route, and this is a missing operation. All three came out of
> `examples/studio`, all three were invisible to every gate, and all three are
> the same shape: something a document assumes, that no host can do.
>
> What the criteria protect against here is a solution that looks obvious and is
> wrong. "Going back" reads like moving the draft's position backwards, and that
> is the one implementation this milestone must not ship — the section below
> says why, and it is the argument, not a preference.
>
> `M37` is closed. Its criteria were met and are not reopened; this is work its
> example found after the fact, which is what `docs/adr/0035` accepted it to do.

## Goal

A host can present a page the respondent has already passed, with the answers
the draft holds, **without the draft moving** — so that a form can have a Back
button.

## The defect

`spec/flow-v1.md` §6.4.1 is explicit, and it is a `MAY` with a stated purpose:

> A draft **MAY** retain answers to nodes that are not on the final path, so
> that a respondent who changes a gating answer and returns does not lose work.

*and returns.* The retention exists for a respondent who goes back. Nothing in
the library lets a host take them there.

`EhSurveys.Fill.descriptor/2` answers for the position the draft is at.
`EhSurveys.Runner` exposes `start`, `resume`, `answer`, `outcome`, `sign`,
`complete`, `correct`, `descriptor`, `draft` and `position` — and none of them
builds a descriptor anywhere but where the fill has got to. So a screen can draw
the current page and no other, and a Back button cannot be written against this
API at all.

**What already works, and is the reason this is small.** Re-answering a question
that is already on the path is accepted and reroutes from it — measured while
writing `examples/studio`:

    {:ok, _} = Fill.answer(id, "name", "Alex", opts)
    {:ok, _} = Fill.answer(id, "notes", "first", opts)
    {:ok, _} = Fill.answer(id, "name", "Bo", opts)   # accepted; value becomes "Bo"

So the *writing* half of going back is already there and correct. The missing
half is entirely a **read**: which page to draw.

**Why nothing caught it.** No test asks for a page it has already left, because
every test drives a fill forwards. Only a screen with a Back button asks, and
until `examples/studio` there was no screen with more than one question on it.
`docs/adr/0032`'s closing paragraph, a fifth time.

## Read first

`spec/flow-v1.md` §6.4 in full — §6.4.1 is the sentence this milestone serves
and §6.4.2 is the pruning that makes it safe, and the two have to be read
together or the retained answers look like a leak. `spec/canon-v1.md` §6.4.2 for
what reaches the record, which this milestone does not change.

`docs/adr/0020` (a terminal reached is not consent to seal — the same
distinction between *where the fill is* and *what a screen may show*),
`docs/adr/0024` (a read is scoped by the grant), `docs/adr/0019` (the JSON API
adds nothing to the Elixir API and may take nothing away) and `docs/adr/0026`
(a section is a page, and the grouping is the definition's).

Current `EhSurveys.Fill.descriptor/2`, `EhSurveys.Runner.descriptor/1`,
`EhSurveys.Flow.Position`, `EhSurveys.Descriptor.for/3` — which already takes a
position as an argument, and is the reason this is a seam rather than a rewrite
— and `EhSurveys.Draft`'s retained answers.

And `examples/studio/lib/studio_web/fill_live.ex`, which is the screen that
wants this and currently shows one page's questions because that is all it can
get.

## What is already settled, and is not to be reopened

**1. The draft does not move.** This is a read. Nothing is written, no position
is stored, and the fill is exactly where it was afterwards.

**2. It asks `{:continue_draft, id}`.** Looking at a page you have passed is
continuing a fill, the same way `descriptor/2`'s own documentation argues:
*a host that will not let this actor continue will not let it look either.* No
new action, and the counted claim stays at ten.

**3. `spec/` is untouched.** The path recorded, the payload and the pruning are
exactly what they were. A milestone that needed a vector edited would be a
milestone that had changed what a record says, and `flow-v1` is frozen.

**4. Both surfaces or neither.** ADR 0019. `EhSurveys.Fill` gains it and
`EhSurveys.Web.Router` gains it in the same commit, or the Elixir API has a
capability the router lacks.

**5. No new `jsonb`, no migration, no schema version.** A descriptor is built in
memory.

**6. Re-answering is not part of this.** It already works, it is already
correct, and this milestone adds nothing to the write path. If it turns out to
need something, that is a finding and goes under "Decisions taken" rather than
into the scope.

## The decision this milestone must not make by accident

**Whether going back moves the fill.**

The obvious implementation is a position setter: `Fill.rewind/3`, the draft's
position is written back to an earlier node, and the screen draws the current
page as it always did. It is obvious, it is one field, and it is wrong in a way
that is hard to see until a record is already wrong.

A draft that has moved backwards has a path that no longer describes what
happened. Either the steps after the new position are dropped — and §6.4.1's
retained answers go with them, which is the loss of work the `MAY` exists to
prevent — or they are kept, and the draft claims a position it has answers
beyond. `EhSurveys.Fill.complete/2` prunes to the path (§6.4.2), so a
half-rewound draft completes into a record that is missing answers the
respondent gave and never took back.

The alternative is that going back is a **view**: the host asks for a page, gets
it with the values the draft holds, and the draft is untouched. If the
respondent then changes an answer, the ordinary write path reroutes from that
node — which already works — and the path and the pruning stay each other's
business.

The accident to avoid is not choosing. **The ADR picks, and says what a position
setter would have cost**, because the next person to want Back will reach for
one.

Two shapes are on the table for the read and the ADR picks between them as well:
an option on `descriptor/2` (`at:`), or a function of its own. The first keeps
one entry point for "draw me a page"; the second makes the two reads impossible
to confuse in a `case`. Whichever is chosen, the route follows it.

## What the milestone must show

**1. A page already passed can be drawn, with what the draft holds.** Not "a
descriptor comes back" — the questions of the section the named node is on, each
carrying the value the respondent gave. The other half: a node that was answered
and then abandoned by a reroute still carries its answer, because §6.4.1 says
the draft keeps it.

**2. The draft does not move, and it is asserted after rather than assumed.**
`descriptor/2` immediately after the back-view returns the same position, the
same page and the same progress as immediately before it.

**3. Changing an answer from a back-view reroutes, and the record follows.**
Answer a gating question the other way, complete, and the record's path and
answers are the new branch — with the abandoned branch's answers **absent from
the record** (§6.4.2) though they were in the draft. Both halves in one test,
because that pair is the whole point of §6.4.1.

**4. A node that is not on the path is refused, and says so.** Not the current
page returned silently, and not a crash: a caller asking for a node the
respondent has never reached has made a mistake worth telling them about.

**5. It asks `{:continue_draft, id}` and nothing else.** Asserted the way
`parity_test.exs` asserts the rest of the vocabulary, so the action count is
seen not to move.

**6. Both surfaces agree.** The Elixir call and the route compared against each
other in `parity_test.exs`, not asserted separately.

**7. The corpus is green with no vector edited**, the payload is byte-identical
for an unchanged fill, and the schema version does not move.

**8. `examples/studio` gets its Back button**, and it is the demonstration
rather than an extra: the milestone is finished when the screen a reader clicks
can go back a page and change an answer. That is `M37`'s example and this
milestone may touch it, because the example is what proves the operation is
usable rather than merely present.

## Scope

In: the read, on both surfaces; whatever `EhSurveys.Runner` needs to build a
descriptor at a named node; the ADR; `docs/design.md` §4's sentence about what
the frontend contract is; `parity_test.exs`; `examples/studio`'s Back button;
`docs/traps.md` if anything costs a day.

Out: the write path; the position stored in a draft; `spec/`; the payload; the
schema; anything about corrections or superseding, which are `EhSurveys.Delta`
and `correct/3` and are a different question.

## Definition of done

**1. The criteria were written before the code**, in a commit touching this file
and `IMPLEMENTATION.md` and nothing else.

**2. Every criterion is a test**, and 1, 2 and 3 have both halves as separate
assertions.

**3. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list` and `gh run view <id> --json jobs`.

**4. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing under "Decisions taken".

**5. An ADR**, recording whether going back moves the fill and what the other
choice would have cost, with a correction to `docs/design.md` §4 in the same
commit.

**6. `M41` is marked done and `→ current` returns to `M38`**, which has been
waiting since `M37` closed.

## Decisions taken

**Going back is a view, and the ADR prices the setter.** `docs/adr/0038`, which
is the decision this file reserved. A position setter is one field and no new
read, and it is wrong in a way that surfaces as a bad record rather than as a
bug: the steps after the new position are either dropped — taking §6.4.1's
retained answers with them, which is the loss of work the `MAY` exists to
prevent — or kept, and then `complete/2` prunes to the path and the record is
missing answers the respondent gave and never took back. The cost of the view
is that a host names the node it wants and remembers what it is showing.

**A function of its own, not `at:` on `descriptor/2`** — the file's second open
question. The two reads do not have the same contract: `descriptor/2` cannot
fail on which page it is asked for, and this one refuses a node off the path.
As an option, which errors a caller must handle would depend on a keyword list
several lines up. The route follows: `GET /fills/:id/pages/:question` names the
page in the path, where a query parameter would change what `GET /fills/:id`
means and when it can answer `422`.

**Two nodes are refused that a reader might expect to be allowed**, and the
second is the one worth recording. The node being asked *now* has no step yet
and `descriptor/2` already draws that page. And a node a **reroute has
abandoned** is off the route: its answer is still in the draft (§6.4.1) and
`complete/2` will prune it (§6.4.2), but there is no prefix of the current path
to compute its page from, so there is no honest answer. Answer the gating
question back the way it was and its page is drawable again with the retained
value on it — which is §6.4.1 working rather than a gap, and is criterion 1's
second half.

**Criterion 6 is asserted by comparison rather than twice.** `parity_test.exs`
renders the Elixir descriptor through `Json.descriptor/1` and compares it with
the route's whole body, refuses the same node on both, and checks that neither
moved the fill. Criterion 5 is the recorded run that already existed: the new
route is called inside it, and the asked-action list is unchanged at nine
distinct actions out of the closed set of ten.

**`scripts/examples.sh`'s studio floor moved 19 → 22.** Three demo checks, and
the floor is in the gate rather than the example for the reason the file
already gives.

### The reviews

`/code-review high` found two, and the first is a real dead end.

- **Submitting a back page unchanged stranded the respondent on it.** A page
  whose fields are all left alone records nothing, so the reduce returns
  `{:ok, carried}` where `carried` is still the **back view** — and `moved/2`
  assigns that descriptor together with `viewing: nil`. The screen then drew
  the earlier page while claiming to be the live one: the notice saying where
  they were disappeared, and since the only way forward is an accepted move,
  there was nothing left that would take them back to the fill. Driven
  headlessly to confirm it before fixing.

  The return is now an unconditional read of `descriptor/2` after any accepted
  submit from a back view, because the result cannot distinguish "nothing was
  recorded" from "the page moved". A refusal keeps them where they are, so the
  question that was refused is the one in front of them.

- **A demo label claimed more than its check made.** "a node the respondent has
  not passed is refused" was asserted with a key that is not a question of the
  definition at all, so what ran was the unknown-key path. `mix demo`'s output
  is what a reader sees and `examples.sh` counts, so the label now says what it
  checks; the real-but-unreached node is refused in `fill_test.exs`.

CodeRabbit, over the same range, found one — and it is the first finding's own
failure branch.

- **The reload that returns the respondent could fail and strand them anyway.**
  `returned/3` re-reads `descriptor/2` after an accepted submit from a back
  view, and `moved/2` has already cleared `viewing` by then. So a read that
  answered `{:error, _}` — an expired draft, a refusal — left the screen in
  precisely the state the `/code-review` finding described: an earlier page
  that no longer says it is one. The error branch now restores `viewing`, so
  the notice stays and the next submit tries the return again.

  Worth recording rather than just fixing: the fix for a defect reintroduced it
  on the path where the fix itself fails, and the local review did not look
  there because it had just been satisfied by the happy path.
