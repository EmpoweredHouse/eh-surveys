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
>
> Everything from "What the milestone builds" down was written when the work
> began; everything above it is the reservation, unchanged.
>
> **The one it missed** is that it asks what stops a document with no executable
> half from drifting, and lists three candidate checks, without noticing that
> one of them can be **demonstrated** rather than argued: run it against the
> tree as it stands. A gate that finds nothing on the day it is written has not
> been shown to work, and every other gate in this repository was confirmed to
> bite by breaking something on purpose. This one can be confirmed by the
> repository's own existing prose, and criterion 2 says so.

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

## What the milestone builds, and where each piece lives

**`README.md`, rebalanced.** It keeps everything that *persuades* — the problem,
the ladder, what is not here and why, the shape of the system — and hands off
everything *operational* to the guides. The test applied to each sentence is
whether it tells a reader what to **do** (a guide's) or why to **care**
(`README`'s). Nothing is deleted to make a point; a section is moved only where
a guide now says the same thing better and the README can point at it in a line.

**`LEGAL.md`** — new, at the repository root. Addressed to **the engineer who
will be asked a legal question**, which is the only one of the three documents
that filename could name that this library's design has earned. It says what
each rung is evidence *of*, which questions somebody will ask and where the
answer lives, and what the host has to do that the library cannot. It restates
neither the ladder table nor `guides/choosing-a-level.md`, and it says so.

**`CONTRIBUTING.md`** — new, at the repository root. Short. The three things a
contributor can break irreversibly (a frozen specification, a vector, a sealed
row), the gates, and how a milestone is opened and closed.

**`docs/adr/README.md`, generated.** Thirty-two decisions behind three lines of
navigation. `scripts/adr-index.py` regenerates it from the files — number,
title, date, status, and what each retires, amends or supersedes — and
`--check` fails when it is stale. That is the answer `spec/vectors/coverage.md`
already gave once to the same question, and the reason is the same: an index
somebody maintains by hand is a second place to be wrong.

**`scripts/docs.sh`** — the gate, and the decision this milestone exists to
take. **`.github/workflows/ci.yml`** gains a fourteenth job.

## What keeps a document honest when it has no code to run

`M31` made an example run. `M32` made a guide's code run. `README.md` and
`LEGAL.md` have nothing to run, and they are the documents whose claims have
been wrong most often: three milestones in a row found at least one overstated
claim in prose, and CodeRabbit found two of those rather than anything in the
repository. Deciding to do nothing here would be legitimate and would also be
the fourth time in a row.

So two checks, and they are chosen because they are **unfoolable and need no
convention in the prose**. A marker syntax that documents had to carry would be
a thing to forget.

**Every repository path a document names exists.** `guides/choosing-a-level.md`,
`examples/kiosk`, `docs/adr/0016`, `spec/canon-v1.md`, `scripts/tsa.sh`,
`packages/eh_surveys_tsa` — extracted from every Markdown file in the tree and
resolved against the working copy. This is the largest real class: `M31` found
three documents naming things that did not exist, and two of them had been wrong
since the day they were written.

**Every count a document states matches what the repository has.** A fixed,
explicit set — the canon and flow vector totals, the ADR count, the number of
examples and guides, `EhSurveys.Store`'s callbacks, `EhSurveys.Access`'s actions
and the PostgreSQL schema version — each computed from the tree and compared
against the number the documents write. `CLAUDE.md` has said "nineteen" and
"ten" and "five" for several milestones, and every one of those was true when
somebody typed it.

**And a document says which gate keeps it honest — including when the answer is
nothing.** The two checks above cover paths and counts. They do not cover a
sentence that is simply wrong about what something does, and no script will.
Each document therefore ends with a line naming what checks it, because the
honest way to hold a claim nothing verifies is to say that nothing verifies it.

## The decisions the reservation reserved, taken here

**`LEGAL.md` is addressed to an engineer, and it is not a disclaimer.** The
three documents that filename could name are a briefing for a lawyer, a briefing
for the engineer a lawyer will question, and a liability waiver. The third is
the easy accident and is worth nothing to anybody; the first needs a
jurisdiction this project does not have. The second is what
`docs/adr/0020`, `0022`, `0027` and `0031` have already spent their arguments
on, and it is the one a consumer cannot write for themselves.

**The ADR index is generated.** `scripts/adr-index.py`, `--check` in CI, exactly
as `vector-coverage.py`. A written index of thirty-two files goes stale on the
thirty-third and nobody notices until somebody looks for a decision by its
title.

**`README.md` keeps its ladder table and its "what a level does not prove".**
`M32` set the ceiling at three places and this is one of them. What moves is the
operational material a guide now carries better, and each move leaves a pointer
rather than a hole.

## Scope

**In**: `README.md`; `LEGAL.md`; `CONTRIBUTING.md`; the generated
`docs/adr/README.md` and `scripts/adr-index.py`; `scripts/docs.sh`; a fourteenth
CI job; `CLAUDE.md`'s Commands list; `IMPLEMENTATION.md`; and `M34`'s file as a
reservation.

**Out**: any change to `spec/`. Any change to a closed ADR's text — a
superseded sentence is corrected elsewhere, which is a rule this milestone is
unusually likely to break while tidying. Renumbering anything. A fifth guide or
a fifth example. Any change to `packages/`, except the `package` files list the
`M32` reservation left for `M34` — which stays `M34`'s, because `M34` is the
milestone that runs `mix hex.build` and finds out. A licence change, a code of
conduct, issue templates, or a security policy: each is a real document and none
is this milestone's, and adding one because a checklist somewhere lists it is
the way this plan has always grown.

## Definition of done

The thing this milestone must not produce is a fourth place where a claim about
what a proof covers can go quietly out of date.

1. **The criteria were written first**, in their own commit, before any of these
   documents is edited. Criteria 2 and 3 could otherwise be chosen to fit
   whatever the documents turned out to say — a path checker written after the
   paths is a path checker that never found anything.

2. **`scripts/docs.sh` resolves every repository path named in every Markdown
   file in the tree**, and fails naming the file, the line and the path.
   Confirmed to bite by writing a reference to a file that does not exist. It
   runs before the documents are rewritten as well as after, and whatever it
   finds on the **existing** tree is fixed in this milestone and recorded under
   "Decisions taken" — a gate that finds nothing on the day it is written has
   not been shown to work.

3. **Every count in the fixed set is computed and compared.** Canon vectors,
   flow vectors, their total, ADRs, examples, guides, `Store` callbacks,
   `Access` actions, schema version. Confirmed to bite by changing one number in
   a document, and by adding a file that moves one of the counts.

4. **Each of `README.md`, `LEGAL.md` and `CONTRIBUTING.md` names what checks
   it**, and says plainly where the answer is "nothing but a reader".

5. **`docs/adr/README.md` is generated and `--check` is in CI.** Confirmed to
   bite by editing the generated file by hand.

6. **No closed ADR's text is edited.** `git diff` over `docs/adr/0001`–`0032`
   shows only `README.md`. If a closed ADR says something no longer true, the
   correction goes where the live document is, and is named under "Decisions
   taken".

7. **`LEGAL.md` restates no table.** It points at `README.md`'s and at
   `guides/choosing-a-level.md`, and the three-place ceiling `M32` set still
   holds — checkable by reading, and stated here so that it is read for.

8. **All gates green in all four packages, every script, both PostgreSQL
   versions — locally *and* in CI.** `gh run list --branch main` and `gh run
   view --json jobs`. `M31` and `M32` each shipped a gate that passed locally on
   a warm checkout and failed on a fresh one, so this criterion has now been
   earned twice. If `neutrality` is still red because the `NEUTRALITY_DENYLIST`
   secret is empty, that is written into "Verification". No `TODO`/`FIXME` in
   shipped code and no public function without documentation.

9. **`/code-review high` and CodeRabbit both answered in writing.** Every
   finding fixed or argued with under "Decisions taken". This milestone is
   entirely prose, and prose is where CodeRabbit's best finding has landed four
   milestones running.

10. **`M33` is marked done, `→ current` moves to `M34`**, whose file is written
    as a reservation and which inherits the `package` files list `M32` found
    wrong, and `IMPLEMENTATION.md` agrees.

