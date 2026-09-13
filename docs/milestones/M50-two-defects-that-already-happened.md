# M50 — Two defects that already happened, and neither has a guard

Phase: 8 · Estimate: 1d · Status: in-progress · Depends on: M13 for the flow
corpus, M37 and M31 for the two stylesheets

> Raised by the user, reading the plan for what is left to improve rather than
> what is left to build. Two of the four candidates were taken: the corpus that
> says of itself that it is a floor, and the one review finding in `M49` that
> was a measured number nobody measures again.

Both halves are the same shape, which is why they are one milestone rather than
two: a defect has already happened once, the knowledge of it lives in prose —
`M13`'s decision table, a comment in two stylesheets — and nothing executes that
knowledge. `M46` is the precedent for bundling two unrelated subjects that
arrived from one reading.

## A. The corpus records what it could not see, and still cannot see it

`M13` closed with all 30 flow vectors green and three real defects in the code,
each found by a unit test the corpus does not contain. Its table, unchanged:

| Defect | What the corpus could not see |
|---|---|
| `all` of `{true, unknown}` answered **`false`** | no vector produces an `all` that is `unknown` |
| a `null` literal passed §4.3.1 unchecked | no vector puts a `null` in a guard |
| a `statement` recorded as `presented` was **rejected** | the one statement vector expects an error, so it passed for the wrong reason |

Measured on 2026-09-13: 56 canon vectors, 30 flow, 86 files. `coverage.md`
reports 89 clauses covered, 117 not testable by a fixture and **6 gaps**, all of
them `flow-v1` §7 shuffle, which ADR 0011 removed from this library's scope. So
the corpus is not short of clause citations, and adding vectors for the gaps
would add nothing: what it is short of is vectors that can **tell two
implementations apart**.

**The reason the first defect survived is worth stating, because it decides the
shape of the fix.** Under §5.5.2 an `unknown` guard and a `false` guard do the
same visible thing — neither selects its edge — so no path can distinguish them.
A vector sees the collapse only through `not` (§5.2.1): `not(unknown)` is
`unknown` and falls through, while a collapsed `all` gives `not(false)` = `true`
and selects the edge. That is a different terminal, which a vector can assert.

## B. Contrast is a comment in two files, and comments do not run

`M49`'s second review measured white on the dark theme's light-blue accent at
2.52:1 against the 4.5:1 a reader needs. The fix is in, and what holds it is a
comment in `examples/kiosk/lib/kiosk_web/layouts.ex` and another in
`examples/studio/lib/studio_web/layouts.ex` carrying three numbers — 2.52, 7.19,
5.87 — that nobody computes again.

Measured on 2026-09-13: three `<style>` blocks in the tree, all under
`examples/` — the two layouts and `examples/kiosk/lib/kiosk_web/entrance.ex`,
which declares its colours as literals and has no guard of any kind. Every pair
in all three is at or above 4.5:1 today; the lowest is 4.88:1.

This is the class `M46` and `M49` both ran into from the other side — what a
browser does that a test does not — with one difference that decides it: a
contrast ratio is **arithmetic over two declared colours**. It needs no browser,
no Node, no headless Chrome, and therefore does not buy the supply chain ADR
0041 refused for the diagrams. It is the rare case where the cheap check is the
real one.

## What is settled, and is not to be reopened

**1. Nothing in `packages/` changes.** ADR 0032. Part A adds files under
`spec/vectors/`; part B adds a script and a call to it.

**2. A vector is never edited.** Every vector here is a new file. If one of them
is red against the implementation, this milestone **stops**: the corpus is the
contract, the implementation is wrong until an ADR says otherwise, and that
argument is not made in passing while adding a fixture.

**3. No browser and no npm.** The contrast check is arithmetic on hex values in
`python3`, like `scripts/docs-check.py`. If it ever needs a rendering engine to
stay honest, it has stopped being this milestone.

**4. It is one success criterion, not an accessibility audit.** Text contrast
(WCAG 2.2 SC 1.4.3) at the 4.5:1 threshold. Non-text contrast, focus indicators,
target size and everything else are out of scope and the script says so rather
than letting a reader assume coverage it does not have.

**5. The gate is a prohibition, not a count.** No number joins
`scripts/docs-check.py`'s fixed set for part B: there is no permitted number of
unreadable pairs. `M46`'s reasoning, unchanged.

## Definition of done

Written before any of the code, in a commit touching this file and
`IMPLEMENTATION.md` alone.

**1. One vector per row of `M13`'s table**, under `spec/vectors/v1/flow/`, each
citing the clauses it exercises.

**2. Each new vector is proved to discriminate.** The defect it names is
reintroduced in a scratch copy of the implementation, the vector is observed
**red**, the change is thrown away, and this file records what the failure said.
A vector that stays green while the defect it describes is present does not
belong in the corpus — that is the whole finding of `M13`, and adding fixtures
that restate a green suite would repeat it rather than answer it.

**3. Nothing under `spec/vectors/` is edited.** New files only, and
`coverage.md` regenerated by `scripts/vector-coverage.py` rather than by hand,
with `--check` green.

**4. `scripts/conformance.sh`'s floors move to the sizes the corpus now has.**
The floor exists so that a vector cannot quietly disappear; left at 53 and 30 it
would not notice these going.

**5. The counted claims move with the corpus.** `README.md` and `LEGAL.md` name
the totals, `scripts/docs.sh` checks them, and a spelled-out number that its
table does not know is a line in `scripts/docs-check.py`.

**6. The contrast checker reads all three `<style>` blocks and both themes**,
resolves custom properties including the dark override, merges a dark rule over
the base rule of the same selector, and refuses any text pair below 4.5:1.

**7. A value it cannot resolve to a colour is a failure, not a skip.** A checker
that silently passes what it did not understand is the shape trap 8 names:
a proof that filters out what would undermine it.

**8. Its header states the model and its limits**: what it treats as a pair,
where a ground comes from, and what it does not look at. A reader has to be able
to argue with the model rather than infer it from the code.

**9. It runs from `scripts/examples.sh`**, with the static checks that already
live there, before anything is compiled or any container is needed — `M46`'s
placement argument, which this repeats rather than re-decides.

**10. Demonstrated red, and the message recorded.** The pair `M49` fixed is
restored in a scratch copy — `--on-accent: #ffffff` inside the dark block — the
gate is observed to fail, and this file quotes what it printed. A gate nobody
has seen fail is a gate nobody knows works: traps 5 and 8.

**11. The failure names the file, the rule, the theme, both colours, the
measured ratio and the required one.** Whoever trips this is looking at a
stylesheet where nothing appears wrong; the message has to be the whole
diagnosis.

**12. The three numbers in the two stylesheet comments are the ones the gate
computes.** If the gate disagrees with the comment, the comment was wrong and
this file says which.

Plus the three implicit criteria of `CLAUDE.md`, all gates green locally and in
CI job by job, and both reviews.

## Decisions taken

_To be filled in when the milestone closes._
