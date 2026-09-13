# M46 — Two things no gate could see, and only one of them can be gated

Phase: 8 · Estimate: 1d · Status: done · Depends on: M43 for the guard
this generalises, and M31 for the examples it reads

> Raised when `M42` closed the plan and the two open questions in its handoff
> were read against the tree rather than taken on trust. One of them turned out
> to be narrower than it was described and fixable without the thing `docs/adr/0016`
> refuses; the other turned out not to be worth fixing at all, which is a result
> and is recorded as one.

## Goal

The `phx-value-value` hazard is refused statically, everywhere, forever. The
five mermaid diagrams are declared ungated on purpose, with the alternatives
priced, rather than left as a gap somebody rediscovers.

## What was measured, on 2026-09-13

**The browser question was described wrongly in the handoff.** It said no gate
opens a page, which implied the screens are untested. They are not untested:
both LiveView examples have a `test/fill_live_test.exs` that renders and
clicks, and `scripts/examples.sh` runs `mix test` in every example as well as
`mix demo`, so those tests run in CI on every commit.

What is real is narrower and worse. Trap 110's hazard — `phx-value-value` on an
element whose `value` property is defined, which the browser overwrites with
`""` while `Phoenix.LiveViewTest` faithfully sends what the markup says — has
**one** guard, in **one** example, on **one** rendered screen:

    examples/kiosk/test/fill_live_test.exs   asserts one button's markup
    examples/studio/test/fill_live_test.exs  no guard at all

Counted in the tree: 18 buttons across three LiveView modules — 8 in
`examples/kiosk/lib/kiosk_web/fill_live.ex`, 6 in
`examples/studio/lib/studio_web/build_live.ex`, 4 in
`examples/studio/lib/studio_web/fill_live.ex`. Studio's author knew about the
hazard — `build_live.ex` carries a comment saying `phx-value-level` was chosen
"and not `phx-value-value`" — and nothing holds the knowledge but that comment.
`M43` paid for this lesson once, over two milestones and 28 green tests.

**The attribute appears nowhere today.** `phx-value-value=` — with the `=`, so
the pattern is the attribute rather than the prose — occurs **0** times in the
tree. It occurs **6** times without one, in comments that document the trap. A
prohibition is therefore green the day it is written and does not have to
negotiate with the comments that explain it.

**The mermaid question has no cheap honest answer.** Five blocks, all in
`README.md`: two `flowchart TD`, one `flowchart TB`, one `flowchart LR`, one
`stateDiagram-v2`. What actually breaks one of these in practice is a
parenthesis or a quote inside a node label, and no check short of running
mermaid finds that. A first-line check that the block declares a known diagram
type would catch a truncated block and nothing anybody is likely to do — a
gate that looks like a check and is almost none, which is the shape this
repository refuses everywhere else.

## What is settled, and is not to be reopened

**1. No browser in CI.** `docs/adr/0016` refuses it and nothing here argues
with that. This milestone buys a static refusal of one known hazard, and says
so rather than implying the class is covered.

**2. No new supply chain for five diagrams.** Node, npm and a headless Chrome
download to render five blocks in one hand-edited file is the shape `tsa.sh`
exists to refuse for stronger reasons than these.

**3. Nothing in `packages/` changes.** This is a gate and two documents. No
package gains a dependency, a member or a behaviour.

## Definition of done

Written before any of the code, in a commit touching this file alone.

**1. `phx-value-value=` is refused across the whole tree.** Not `examples/`
only: no part of this repository has a reason to write it, and a rule with a
carve-out is a rule somebody will find the edge of. The hazard is not specific
to `<button>` either — it reaches every element whose `value` property is
defined — so the prohibition is on the attribute rather than on a tag, and a
future caller who believes they need it on a safe element argues it in an ADR,
which is the friction that is wanted.

**2. It lives in `scripts/examples.sh`.** That is the gate whose subject is the
examples and it already holds the one `CLAUDE.md` invariant no other gate
reads, so a second static prohibition about example markup is at home there
rather than in `docs.sh`, whose subject is documents. It runs before anything
is compiled or any container is needed, so it fails in seconds.

**3. It is a prohibition, not a count** — `docs.sh`'s reason, in `CLAUDE.md`:
a sixth place to keep five copies consistent is the defect and not the fix.
There is no permitted number of these.

**4. Reintroducing the attribute turns the gate red, demonstrated rather than
asserted.** The check is proved by running it against a tree that contains one,
and the milestone records what the failure says. A gate nobody has seen fail is
a gate nobody knows works — traps 5 and 8, which `scripts/examples.sh` already
cites for its floors.

**5. The message names the cause and where to read it.** Whoever trips this is
about to do a reasonable thing that a browser silently breaks, so the failure
says the browser overwrites the value, says `Phoenix.LiveViewTest` will not
reproduce it, and names trap 110.

**6. Mermaid is declared ungated, in an ADR.** The three shapes above are
priced there — nothing, a first-line check, a real renderer — and the decision
is the first, with the reason stated as a cost rather than as a preference.
This is a record of a refusal, which is exactly what `docs/adr/` is for.

**7. `README.md`'s closing paragraph says the diagrams are unchecked, and the
count is checked.** That paragraph already names what holds the file up and
what nobody verifies. It gains the diagrams. The number joins
`scripts/docs-check.py`'s fixed set, because a count nobody added to that set
is a count nobody checks — so the sentence cannot go stale by somebody adding a
sixth diagram, even though what it admits is that the five are not rendered.

**8. Trap 110 points at the new gate.** It currently ends by saying the guard
that is possible is a test asserting the markup and that `fill_live_test.exs`
has one. That stays true and is now not the whole answer: the gate is what
covers the screens that do not exist yet, and a reader who trips it arrives at
that trap.

**9. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list` and `gh run view <id> --json jobs`,
read job by job. Kill anything on 4041 and 4042 first.

**10. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing under "Decisions taken". A run that
dies in transport reports zero findings and looks like a clean review, so
`{"type":"complete","status":"review_completed"}` is checked before a result is
recorded.

**11. The plan goes back to carrying no `→ current`.** `M46` is the second
milestone to reopen a complete plan, after `M37` and `M38`, and it closes it
again the same way. The pointer does not move to `M34`.

## What this milestone deliberately does not do

**Cover the class of defects only a browser exhibits.** It refuses one named
hazard. `docs/adr/0016` still declines the browser, and criterion 5's message
exists so that nobody reads the gate as more than it is.

**Gate that a mermaid diagram renders.** Criterion 6 is a decision not to, and
criterion 7 makes the admission visible in the file a stranger reads first.

**Add a test to `examples/studio`.** The guard that was missing there is
replaced by a prohibition covering both examples and every screen either of
them grows, which is strictly more than the test kiosk has. A per-screen
assertion in studio would be a second mechanism for one rule.

## Decisions taken

**1. The handoff was wrong about the browser question, and reading the tree is
what found it.** "No gate opens a page" implied the screens are untested. Both
LiveView examples have a `fill_live_test.exs` that renders and clicks, and
`scripts/examples.sh` runs `mix test` in every example as well as `mix demo`,
so they run in CI on every commit. The real gap was one guard, in one example,
on one rendered screen, over 18 buttons in three modules — narrower than
described and fixable without the thing `docs/adr/0016` refuses. A handoff is a
pointer, not a finding.

**2. The prohibition is whole-tree and on the attribute.** Not `examples/` only
and not `<button>` only: the hazard reaches every element whose `value`
property is defined, and a rule with a carve-out is a rule somebody finds the
edge of. The escape hatch is an ADR, which is the friction that is wanted.

**3. The gate was seen red before it was kept**, twice — once on an untracked
file, which is the half `--others --exclude-standard` exists for, and once
after the message was corrected. Criterion 4, and the lesson traps 5 and 8
already cost a day each.

**4. Mermaid is closed by deciding not to gate it.** `docs/adr/0041` prices the
two alternatives. What is checked instead is the admission: the diagram count
joined `scripts/docs-check.py`'s fixed set, so the sentence saying nobody
renders them cannot go stale by somebody adding a sixth. A gate that passes on
the failure everybody makes is worse than none, because it occupies the place
where a reader expects the question to have been answered.

**5. No test was added to `examples/studio`.** The prohibition covers both
examples and every screen either grows, which is strictly more than the test
kiosk has. A per-screen assertion there would be a second mechanism for one
rule.

## What the two reviews found

Both ran. CodeRabbit completed on the first attempt —
`{"type":"complete","status":"review_completed","findings":1}`. Neither repeated
the other, and both findings were fixed.

**Fixed — the summary line named the wrong cause.** Two different faults now
reach the same exit, and the last thing the script said before exiting was "the
layering invariant is broken", so a reader tripping the markup check was sent
after a `path:` dependency that was fine. `CLAUDE.md` names that defect class
exactly: *a message that names the wrong cause*.

**Fixed — a path beginning with a dash is read by grep as an option.**
Measured: `grep -n 'phx-value-value=' -x.ex` takes `-x` as whole-line-match and
then takes the pattern as a filename, warns on stderr, and leaves the exit
status benign — the file is not scanned and nothing says so. It needs a
dash-named file at the repository root, since `git ls-files` emits
root-relative paths. `-e` and `--` went on **both** adjacent greps rather than
only the new one, because hardening one of two identical constructs three lines
apart is how the next reader concludes the other was considered and found safe.

## What was found on the way

`lsof -ti :4041 :4042` reads its second argument as a filename, clears only
4041, and exits successfully — so the next run dies in the studio endpoint with
`:eaddrinuse` on a port the same command reports free. It cost a false start
here. Trap 112. It appears in no file in this repository, only in the prompts
that hand the work on, which is why a trap is the right home for it.
