# M50 — Two defects that already happened, and neither has a guard

Phase: 8 · Estimate: 1d · Status: done · Depends on: M13 for the flow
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

- **Every new vector was proved red before it was allowed in, and the breakage
  was thrown away.** Criterion 2, the one this milestone exists for. Each defect
  from `M13`'s table was put back into the implementation, the corpus was run,
  and the result recorded — then `git checkout --` on the file, so nothing of it
  survives except these paragraphs.

  | Reintroduced | Vectors red | Rest of the corpus |
  |---|---|---|
  | `conjoin/3` and `disjoin/3` answer `false` where they answered `:unknown` | both `not-of-…-unknown-is-unknown` | 32 green |
  | `kinds/4` filters `nil` out before consulting §4.3.1's table | `err-null-literal` | 33 green |
  | the "only a statement is presented" clause drops `type != @statement` | `statement-presented` | 33 green |

  The middle row is the sharpest. With the publish-time check skipped, the
  vector does not merely fail — it reaches evaluation and raises
  `EhSurveys.Flow.Error: flow-v1 §5.3.4: boolean and null for a have
  incompatible types; the input should have been checked before the compiled
  guard was evaluated`. That is §5.3.4 doing exactly what it says it is for, and
  it is the clause's own words that name the missing check.

  **The other 32 stayed green in every one of the three runs**, which is `M13`'s
  finding reproduced on demand rather than recalled: a corpus can be complete on
  clause citations and blind to the defect the document says is likeliest.

- **§5.1.3 is testable, and the classification said it was not.** It sat under
  `^5\.1\.[13]$` in `scripts/vector-coverage.py` as "a warning about collapsing
  them", which reads as prose no fixture can carry. It is not: §5.5.2 makes an
  `unknown` guard and a `false` one do the same thing to a path — which is why
  the collapse survived 30 green vectors — but `not` over them does not, so the
  difference is a terminal and a vector can assert it. The pattern is now
  `^5\.1\.1$`, and if these vectors were ever deleted the clause would show as a
  **gap** rather than quietly reclassifying itself as untestable.

  This is worth more than the two vectors: a clause parked in that list is a
  clause nobody will write a fixture for, so the list is a second place a gap
  can hide. The other entries were read again with that in mind and the rest
  hold.

- **Two clause citations were dropped from the new vectors on the same
  reasoning.** `err-null-literal` first cited §4.1.1 and `statement-presented`
  §6.2.1; both are classified untestable, and citing them would have moved them
  to "covered" on the strength of a vector that exercises the rule beside them
  rather than the clause itself. A citation that flips a classification is a
  claim, and neither vector supports that one. They cite §4.3.1 + §9.1 and
  §6.2.2, which is what they test.

- **The floors moved with the corpus.** `scripts/conformance.sh` asserted 53 and
  30, the sizes `M11` and `M13` froze, while the tree held 56 and 30 — so three
  canon vectors added by `M15` were already outside what the floor could see,
  and four more would have joined them. They are now 56 and 34. The floor exists
  so a vector cannot leave without a red build; a floor that lags is a gate that
  stopped looking (traps 5 and 8).

- **The contrast gate reproduces the number the comment records.** Restoring
  `--on-accent: #ffffff` in the kiosk's dark block turns it red on **four**
  rules — `button[aria-pressed="true"]`, its `:hover`, `button[type="submit"]`
  and its `:hover` — each printing `2.52:1`, the figure `M49`'s review measured
  by hand. Verbatim:

      CONTRAST: examples/kiosk/lib/kiosk_web/layouts.ex: dark theme, rule `button[aria-pressed="true"]`
          text #ffffff on #7aa2f7 (from `button[aria-pressed="true"]`) is 2.52:1, and a reader needs 4.5:1
          WCAG 2.2 SC 1.4.3. Change one of the two colours, or the token
          behind it, and run this again: python3 scripts/contrast-check.py

  Four rather than one is the point: the comment was attached to the token and
  the defect was in every rule that used it.

- **An unreadable value fails rather than being skipped, and that was proved
  too.** Writing `color: rgba(0, 0, 0, 0.5)` in a rule the gate reads produces
  `'rgba(0, 0, 0, 0.5)' is not a colour this gate can read` in both themes and
  exits non-zero. A checker that passed what it could not parse would be trap 8
  wearing a stylesheet.

- **90 pairs, three style blocks, and the third had no guard at all.**
  `examples/kiosk/lib/kiosk_web/entrance.ex` writes its colours as literals and
  its dark theme as a `body` override rather than as tokens, so nothing about it
  resembles the two layouts. It is read by the same gate because the gate reads
  `<style>` blocks rather than files it was told about — `M46`'s argument for
  covering screens that do not exist yet.

- **The model is in the script's header rather than in this file**, and it is
  the part to argue with: a pair is what a rule states; a rule with a background
  and no colour inherits the body's; a rule with a colour and no background
  takes the ground of the nearest earlier rule whose selector **extends** its
  own, and otherwise every ground the sheet declares — where a ground is a
  background on a rule that paints no text of its own. Specificity,
  `!important`, inline styles and anything rendered outside a `<style>` block
  are not modelled, and each of those is a way a pair can be **missed**, never a
  way one is checked against the wrong ground in silence.

- **No number joins `scripts/docs-check.py` for the contrast half.** There is no
  permitted count of unreadable pairs, so it is a prohibition — `M46`'s
  reasoning, and the same reason it lives in `scripts/examples.sh` rather than
  in `scripts/docs.sh`. `scripts/contrast-check.py` is likewise not a new entry
  in `CLAUDE.md`'s command list: it is called by a gate that is already there,
  as `scripts/docs-check.py` is by `scripts/docs.sh`.

- **Trap 114 records the shape somebody will tidy away.** A dark value on a
  token named `--on-accent`, inside a dark theme, looks like a mistake and is
  the fix; the entry says so, gives all three ratios, and points at the gate.

## What the reviews found

**`/code-review` found three, all in `scripts/contrast-check.py`, all fixed
before the commit.** Two were the same defect class the script exists to
prevent — a pair checked against a ground it does not sit on, quietly:

  * a dark rule was merged over the **first** occurrence of a selector while the
    body lookup read the **last**, so a selector written twice in one block
    could be measured with colours the dark theme never shows. It now merges
    over every occurrence, which is what a browser does with one cascade;
  * the ground for a colour-only rule was taken on a textual prefix, so `code`
    would have handed its background to `codeblock`. A prefix now has to end at
    a selector boundary — `:`, `[`, `.`, `#`, `>`, `+`, `~` or a space;
  * `extends/2` indexed one past the end for two equal selectors, and was safe
    only because its single caller short-circuits first.

None of the three could fire on the three style blocks in the tree today, which
is exactly why they were worth fixing now: a gate is written for the sheet
somebody adds next.

**CodeRabbit found two more, in the same file and the same class**, and ran to a
`{"type":"complete","status":"review_completed"}` on the first attempt — which
`M48` is the reason for checking:

  * `style_blocks/1` matched `<style>` exactly, so a block written
    `<style type="text/css">` or carrying a nonce would have been **skipped
    entirely**. Not a wrong answer — no answer, reported as green. Demonstrated:
    with the attribute added to the kiosk's tag and the `M49` pair restored, the
    old pattern finds 0 blocks in that file and the new one finds 1, and the
    gate goes back to printing all four 2.52:1 rules;
  * `pairs/2` read the body rule through `dict(theme)`, which keeps the **last**
    of a repeated selector, so a sheet setting the page colour in one `body`
    rule and its margins in another would lose the colour every container
    inherits and report each of them unresolvable. Every `body` rule is now
    merged in source order.

The second is the same first-versus-last confusion the local review found in
`merge/2`, in the place the local review did not look — which is the argument
`CLAUDE.md` makes for running both. Five defects in one 250-line script, none of
them reachable from today's stylesheets and all of them reachable from the next
one.
