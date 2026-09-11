# M32 — The guide ladder

Phase: 8 · Estimate: 2d · Status: in-progress · Depends on: M31

> This file is a **reservation**, not a work order, and it is written the way
> `M21`'s, `M22`'s, `M26`'s, `M29`'s, `M30`'s and `M31`'s were: the constraints
> that are already settled are recorded, so that the work order written when the
> work starts inherits them rather than rediscovering them. Whoever starts `M32`
> writes the rest, and `CLAUDE.md`'s rule applies — if these reads are not enough
> to begin, fixing this file is the first task. The Definition of done is
> written **before** any of the milestone's content, in its own commit.
>
> Every reservation so far has missed one argument that turned out to matter.
> `M22` missed which action an export asks, `M26` its second carry gate, `M29`
> where the request bytes are posted, `M30` that a gate resting on a missing
> contract checks nothing, `M31` that the invariant it was most likely to break
> was enforced by nobody. Expect one here too.

## Goal

The guides: what a host reads that is neither the specification, the design
reference, an ADR nor an example. `docs/design.md` and ADR 0016 both promise
them by name, in five places, and none of them exists.

## Read first

ADR 0016 — the second test it added is what makes a guide a category at all:
*does the third consumer need this to **use** the library, or to **build their
product**? If the second, it is an example or a guide.* `M31` answered the
first half of that sentence and ADR 0032 wrote down what an example is; this
milestone answers the second half.

Then ADR 0032 in full, because most of its five rules have a guide-shaped
counterpart and one of them does not, which is the interesting part: an example
is **run**, and prose cannot be.

Then the five places that already promise a guide, because each is a
commitment somebody made and a sentence a reader may already have believed:

* `docs/design.md` §1.3 — retroactive sealing is impossible, "and that belongs
  in the getting-started guide, not a footnote, because it looks reversible and
  is not".
* `docs/design.md` §6 — the same non-goal, pointing at the same guide.
* ADR 0016 on `M24` — a host that runs jobs already has a queue, a retry policy
  and observability; verification is paged and parallel in the core and is
  called from the host's worker. "What remains is a guide."
* ADR 0016 on `M24`'s other half — a PDF is a derived view, like a CSV shape.
  Whatever tells a host how to produce one is a guide.
* ADR 0031 §5 — the question it handed forward, quoted under "What this
  milestone is also for" below.

And `examples/README.md`, which is the shape a guide is competing with: four
directories a reader can run. A guide that says what an example already shows,
less precisely and with nothing checking it, is worse than no guide.

## What is already settled, and is not to be reopened

**A guide is not a package and not a feature.** ADR 0016 retired `M24` and part
of `M27` into this category, and the point of the category is that it costs
nothing to be wrong in: no compatibility promise, no version matrix, no
dependency. The moment a guide would be easier if the library grew a function,
that is a decision for an ADR and not a paragraph.

**The library still starts nothing.** A guide about background verification
describes calling `EhSurveys.Verification` from the host's own worker. It does
not introduce a worker, a queue, a retry policy or a scheduler, and a guide that
recommends a particular job library is making a product decision on a host's
behalf.

**No PDF backend arrives by the back door.** ADR 0016 retired it because it needs
a runtime outside the BEAM, and that is as true of a guide's example code as of
a package. A guide may say *what a derived view is and what it may not claim*;
it may not ship a renderer or tell a reader to install a browser.

**`README.md`, `LEGAL.md`, `CONTRIBUTING.md` and the ADR set are `M33`'s.**
`IMPLEMENTATION.md` says so. A guide that grows into the legal document is two
milestones doing one job, and the boundary is worth stating before either
starts.

**Guides are English, like everything else in the repository**, and the
neutrality gate reads them: it walks `git ls-files`, so a new directory is
covered the day it is added and needs no change to the script.

## What this milestone is also for

ADR 0031 §5 left a question that only guides or examples can answer, and left it
deliberately short of evidence:

> Worth revisiting when there is a consumer. If `M31`'s examples or `M32`'s
> guides find that every host writes the same three lines to attach a token to
> an export, that is evidence for a `bundle/2` — and evidence is what this
> decision is currently short of.

`M31` did not find it, because no example stamps. If `M32` writes those three
lines more than once, that is the evidence, and it belongs in this milestone's
"Decisions taken" whichever way it comes out — including "written twice and it
was fine".

## The decisions this milestone must not make by accident

**Whether a guide's code is executed, and how.** This is the one that decides
whether the milestone is worth doing. `M31`'s whole discipline was that an
example is **run**, not read, on the grounds that a claim nothing runs has
already drifted — and every word of that argument applies to a code block in a
guide, which is prose and cannot be run. Three answers are available and they
are not equally good: extract every block into something the gate compiles and
runs; carry no code at all and point at `examples/` for it; or carry code and
check nothing, which is the answer nobody chooses and everybody ends up with.

**Which rungs the ladder has, and how many.** The milestone is called "the guide
ladder" and nothing anywhere says what is on it. Two days is three or four short
documents; the way this plan has grown is by absorbing one more obviously-right
thing at a time, and a guide set is unusually easy to grow that way because
every omission looks like a gap.

**Whether the assurance ladder's "what a level does not prove" is a guide.** It
is the most guide-shaped thing in the project — it exists to stop somebody
relying on a rung for something it does not carry — and it currently lives in
`README.md` and `docs/design.md` §1.1, with `LEGAL.md` reserved for `M33`.
Three places is already one too many. Deciding which of them owns it is this
milestone's, because writing a fourth is the drift.

**Where guides live, and whether `ex_doc` publishes them.** `docs/` holds design
intent, ADRs and milestone files, none of which is written for a host. A guide
is, and the core's `docs/` configuration currently lists one extra. Putting
guides where hex.pm will render them is a decision with consequences for `M34`.

## Definition of done

To be written when the work starts, in its own commit, before any guide exists.
Whatever else it contains: the thing this milestone must not produce is prose
that repeats what an example already shows, less precisely, with nothing
checking it.
