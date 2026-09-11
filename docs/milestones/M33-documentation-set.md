# M33 — `README.md`, `LEGAL.md`, the ADR set and `CONTRIBUTING.md`

Phase: 8 · Estimate: 2d · Status: in-progress · Depends on: M31, M32

> This file is a **reservation**, not a work order, and it is written the way
> every one since `M21` has been: the constraints that are already settled are
> recorded, so that the work order written when the work starts inherits them
> rather than rediscovering them. Whoever starts `M33` writes the rest, and
> `CLAUDE.md`'s rule applies — if these reads are not enough to begin, fixing
> this file is the first task. The Definition of done is written **before** any
> of the milestone's content, in its own commit.
>
> Every reservation so far has missed one argument that turned out to matter.
> `M22` missed which action an export asks, `M26` its second carry gate, `M29`
> where the request bytes are posted, `M30` that a gate resting on a missing
> contract checks nothing, `M31` that the invariant it was most likely to break
> was enforced by nobody, `M32` that the package file list it was about to edit
> was already wrong. Expect one here too.

## Goal

The documents a stranger meets before they meet the code, brought into one
consistent set: `README.md`, a `LEGAL.md` that says what this library does and
does not do for a legal argument, an ADR set somebody can actually navigate, and
a `CONTRIBUTING.md`.

## Read first

`README.md` in full, and then `guides/` in full, because most of `M33`'s work is
deciding which of them owns a sentence they both currently carry.
`docs/adr/README.md`, which is three lines and is the whole of the ADR set's
navigation across thirty-two files. `docs/design.md` §1.1 and §6, which are the
other two places a claim about proof lives.

Then `docs/adr/0032` — what an example is — and `M32`'s "How a guide is checked",
because `M33`'s documents are the ones with **no** executable half, and the
question of what stops them drifting is one this project has now answered twice
and will have to answer differently a third time.

## What is already settled, and is not to be reopened

**Three places for "what a level does not prove", and three is the ceiling.**
`M32` decided it: `README.md`'s table is the shortest form, `docs/design.md`
§1.1 is the source, and `guides/choosing-a-level.md` is the operational form
that restates neither. **`LEGAL.md` points at the guide rather than writing a
fourth**, and the guide already carries the sentence saying so. A fourth copy is
three opportunities for them to disagree, and this project has caught that
exact failure twice.

**A closed record keeps its text.** ADR 0016 settled it and `M30` applied it
again: a superseded sentence inside a closed ADR is corrected *elsewhere*, not
edited in place, because a record says what was decided when. `docs/adr/0021`
and `docs/adr/0027` carry sentences that are no longer true about
`identity_method`, deliberately, with `docs/design.md` §1.1 holding the
correction. An ADR set that is easier to navigate must not become one that has
been tidied.

**Ids are never recycled and phase numbers are stable.** Nine retired
milestones keep their rows. Any renumbering, in `IMPLEMENTATION.md` or in the
ADR set, silently moves every existing reference.

**`HANDOFF.md` is already gone.** It was removed in `7069c27`, and the two rules
in it that belonged to the project moved into `CLAUDE.md`. `M33` inherits the
reason rather than the task: the repository's documentation set has owners, and
a file belonging to none of them is a file nobody maintains.

**The neutrality gate reads all of it**, because it walks `git ls-files`. A new
top-level document is covered on the day it is added.

## The decisions this milestone must not make by accident

**What stops a document with no executable half from drifting.** `M31` made an
example run and `M32` made a guide's code run. `README.md` and `LEGAL.md` have
no code to run, and they are the documents whose claims have been wrong most
often — the last three milestones each found at least one overstated claim in
prose, and two of those were found by a reviewer rather than by anything in the
repository. Deciding to do nothing here is legitimate; deciding it by not
noticing is the failure. Candidates exist and are not obviously worth their
cost: asserting that every file and section a document names exists, checking
that a number in prose matches the number a gate enforces, or simply naming in
each document which gate keeps it honest and accepting that some are kept honest
by nothing.

**What `LEGAL.md` is for, and who it is addressed to.** A document telling a
lawyer what an RFC 3161 token is worth, a document telling an engineer which
questions a lawyer will ask, and a document disclaiming liability are three
different things wearing one filename. Writing the third by accident is the
easy mistake, and the first is the one this library's design actually earns —
`docs/adr/0031` is most of it already.

**Whether the ADR set gets an index, and whether an index is a second place to
be wrong.** Thirty-two ADRs and a three-line README. An index that lists titles
is a file that goes stale silently; one generated from the files cannot. This is
the same question `spec/vectors/coverage.md` already answered once, and the
answer there was a script.

**How much of `README.md` is now a guide's.** `README.md` currently carries the
ladder, what a level does not prove, how a record is produced, a definition's
life, the shape of the system, and what is not here. Four guides now exist and
two of those sections have an operational twin. A README that repeats a guide is
a README that will contradict one; a README that only links is a README nobody
is persuaded by.

## Definition of done

To be written when the work starts, in its own commit, before any of these
documents is edited. Whatever else it contains: the thing this milestone must
not produce is a fourth place where a claim about what a proof covers can go
quietly out of date.
