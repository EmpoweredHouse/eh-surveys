# M47 — The builder page says what its controls do, and a decline does not submit it

Phase: 8 · Estimate: 1d · Status: done · Depends on: M37 for the example,
M44 for the ladder it draws, M46 for the hazard family

> Both defects were found by the user opening the page, which is the third time
> in four milestones that has been the finding method. `M46` had just declared
> that class ungated and `docs/adr/0016` still declines a browser in CI, so
> this is what that decision costs, arriving on schedule.

## The defects, measured on 2026-09-13

**1. Declining a question submitted the whole page.** `decline/1` in
`examples/studio/lib/studio_web/fill_live.ex` rendered

    <button phx-click="outcome" phx-value-question={@field.key} ...>

with **no `type`**, and it renders inside `form#page` (the form opened at line
229 and closed at line 253). A `<button>` in a form with no `type` is a submit
button, so every decline did two things: sent the `outcome` event *and*
submitted the page. Verified in a browser by attaching a `submit` listener:
clicking decline on `seen_on` returned `clickOnSeenOnFiredFormSubmit: true`.

The submit moved nothing, because the page's other questions were still blank,
so `nudge/2` reported the first question the page had not recorded. A
respondent declining the fourth question on the page watched *"needs an answer,
or choose «I would rather not say»"* appear on the **first**. Confirmed by
walking the DOM: the error sat in the fieldset whose legend is "What name
should we use?" while the click was on `seen_on`.

Three of this file's four buttons declare a type — `type="button"` on Back and
on complete, `type="submit"` on Continue. The fourth was missed.

`examples/kiosk` is **not** affected and the difference is structural rather
than lucky: its form spans four lines and holds only its own `type="submit"`,
so its other buttons sit outside any form and have nothing to submit.

**`Phoenix.LiveViewTest` does not reproduce it.** `render_click/1` sends the
`phx-click` event and does not submit the enclosing form, so `mix test` in
`examples/studio` reported **19 tests, 0 failures** both before and after the
fix. The same sentence appears in trap 110 about a different attribute, which
is what makes this a family rather than a coincidence.

**2. The assurance picker sits two steps away from what it does, and explains
itself only once it is too late.** The builder page renders five fieldsets, in
this order, read from the running page:

    Fill in the form
    1. Post a definition
    2. Read it back
    Assurance level          <- unnumbered, here
    3. Publish it

The buttons set `@assurance`, and `handle_event("create", ...)` — **step 1** —
is what reads it. So the control that parameterises the first step is drawn
after the second, carries no number, and reads as a separate topic.

The sentence that would connect them, *"step 1 sent this body at
`<level>`"*, is guarded `:if={@posted}`: it appears only **after** a draft has
been posted, which is the moment the buttons stop being usable. Before the
click there is nothing on screen saying what they affect.

Its placement is not argued anywhere. `git log` shows the fieldset arrived with
`M44`, bolted onto a three-step flow that already existed, and no comment
explains the order. The likeliest reason it landed between 2 and 3 is that it
speaks about both: the **choice** belongs to step 1 and the **consequence** —
publication refused without configuration — belongs to step 3. Splitting the
difference detached it from its cause.

## What is settled

**1. Nothing in `packages/` changes.** `docs/adr/0032`: an example does not
change a package. Both defects are in `examples/studio` and stay there.

**2. No browser in CI.** `docs/adr/0016` stands and `M46` re-affirmed it. This
milestone does not relitigate that; it pays the bill.

**3. The five levels stay five and the ladder is unchanged.** This is about
where a control is drawn and what it says, not about what it may choose.

## Definition of done

Written before any of the code, in a commit touching this file alone. The
`type="button"` fix was made while diagnosing and is held back from that
commit for the same reason every other criteria commit holds code back.

**1. A decline does not submit the page.** `decline/1` declares
`type="button"`, and the comment beside it says why — the trap, not the tidy.
Asserted the way the defect was found: in a browser, a click on a decline
button fires no `submit` on `form#page`.

**2. The false error is gone.** Declining a question on a page whose other
questions are blank produces no error on any other question. This is the
symptom the user reported and it is asserted separately from criterion 1,
because the attribute is the cause and the message is what anybody would
notice.

**3. Every button in the example declares a `type`.** The three that already
did keep it; the fourth gains it. One of four missed is how this arrived, and a
file where three buttons state their type and one does not is a file that
invites the same mistake again.

**4. The assurance picker is drawn where it acts, and numbered.** It moves
above "Post a definition" and joins the numbered sequence, so the order on
screen is choose the level, post the definition, read it back, publish. The
publication warning stays with it: the consequence belongs beside the choice
that causes it, which is the half the current placement got right.

**5. It says what it does before it is used, not after.** The sentence naming
the step it feeds renders unconditionally. The existing `:if={@posted}`
paragraph — which explains why the buttons are disabled — stays conditional,
because that one genuinely has nothing to say until a draft exists.

**6. The whole builder page is read, and what that finds is recorded.** The
user asked for it and the page is large; the two defects above were found by a
reader who had never seen it. Anything else found is either fixed here, if it
is the same size as these, or written into this file under "What the read
found" with a recommendation — deliberately, so the list exists even where the
fix does not. A page nobody read cold is a page whose defects are waiting for
its next reader.

**7. A trap for the family.** `docs/traps.md` gains the rule this cost a
session to learn: **a `<button>` inside a LiveView form is a submit button
unless it says otherwise, and `render_click/1` does not reproduce the submit.**
Trap 110's neighbour, cited from it, and the traps count moves with it.

**8. The example's checks move by what changed, and by no more.**
`scripts/examples.sh`'s studio floor is edited only if the demo's own count
changes. Neither defect is reachable from `mix demo`, which is the point: a
gate that never opened the page could not see either.

**9. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list` and `gh run view <id> --json jobs`,
read job by job. Free 4041 and 4042 first, one `lsof` invocation per port —
trap 112.

**10. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing under "Decisions taken", and
`{"type":"complete","status":"review_completed"}` checked before a result is
recorded.

**11. The plan goes back to carrying no `→ current`.**

## What this milestone deliberately does not do

**Redesign the builder page.** Criterion 6 reads it and records what it finds;
it does not license rewriting a screen that works because a reader found two
things wrong with it.

**Add a gate for the button family.** Trap 110's attribute could be refused
statically because the hazard is a literal string. "A button inside a form with
no type" is a structural property of rendered HEEx, and a grep that tried it
would either miss the nested components this file is built from or refuse the
three buttons that are correct. Criterion 7 records the rule; a gate for it is
not worked out and is not claimed.

## What the read found

Criterion 6. Read cold in a browser on 2026-09-13, against the running page,
with the two fixes above already in. Two findings, both **recorded rather than
fixed**, and the reason is the same for each: both are larger than the defects
this milestone was opened for, and criterion 6 exists so the list survives the
decision not to act on it.

**1. One error slot at the bottom of the page serves all four steps.**
`<p :if={@refusal} class="error">` is the last child of `<main>`, and every
handler that fails assigns `@refusal`. Measured: the "Create version" button
sits 676 pixels above the end of `<main>`, in a 769-pixel viewport — so a
refusal from **step 2** renders essentially off-screen. The reader clicks, sees
nothing happen, and the reason is a screen away.

That is the same family as the defect that opened this milestone: feedback
arriving somewhere other than where the reader acted. It is recorded and not
fixed because the honest fix is not cosmetic — `@refusal` would have to carry
which step set it, which touches four handlers and the shape of an assign.
**Recommendation:** assign `{step, refusal}` and render it inside that step's
own fieldset.

**2. The selected level is indicated by disabling its button, and the same
attribute also means "locked".** `disabled={level == @assurance or not
is_nil(@posted)}` ORs two different meanings into one signal: *this is your
current choice* and *the choice is closed because a draft is posted*. A
disabled control conventionally means unavailable, not selected.

It is not unreadable — the hint below names the level in bold, so the selection
is recoverable after a draft is posted and all five go grey. **Recommendation:**
mark the selection with `aria-pressed` and leave `disabled` to mean only the
lock.

### What the read checked and found sound

Recorded because a review that lists only what it disliked cannot be told from
one that stopped early.

**The claim that publishing reopens the choice is true.** The
`:if={@posted}` paragraph promises *"Publish it, and the choice opens again for
the next version"*, and `reset/2` assigns `posted: nil` on the publish path, so
the buttons do reopen.

**Step 4's "what that costs is above" still resolves after the move.** It
pointed at the assurance fieldset when that sat directly above it; the fieldset
is now further above and the word is still true.

**The level buttons are not run together.** They extract as
`plainsealedsignedtimestampedqualified` from the text layer and render as five
separate controls on two rows, which a screenshot settles and a text dump does
not.

## Decisions taken

**1. Every button states its type, including the five that are correct.** The
builder page has no form, so none of its buttons can submit one today. They
declare `type` anyway, because `decline/1` had no form around it either until
somebody wrapped that page in one — and a file where three buttons state their
type and one does not is what produced this milestone.

**2. The assurance picker moved to the cause rather than staying by the
consequence.** Its placement split the difference: the **choice** belongs to
the step that posts the definition and the **consequence** — publication
refused without configuration — belongs to the step that publishes. It now sits
with the choice and keeps the warning, which is the half the old placement got
right.

**3. The family is recorded and not gated, and the difference from trap 110 is
stated.** That attribute is a literal string a grep can refuse. "A button
inside a form with no type" is a structural property of rendered HEEx, and a
grep would either miss the nested components these screens are built from or
refuse the buttons that are already right. Trap 113 says so rather than leaving
a reader to wonder why one sibling is gated and the other is not.

**4. Criterion 6's read recorded two findings it did not fix.** Both are
larger than the defects this milestone was opened for — one needs an assign to
change shape across four handlers — and the criterion existed so the list would
survive the decision not to act. It also recorded three things checked and
found sound, because a review that lists only what it disliked cannot be told
from one that stopped early.

## What the two reviews found

Both ran. CodeRabbit completed on the first attempt with
`{"type":"complete","status":"review_completed","findings":0}` — the marker
checked before the result was recorded, which is what `M44` cost four attempts
to learn.

**Fixed — the page this milestone had just rearranged had no test of any
kind.** `mix demo` drives the library and the JSON API and never mounts
`BuildLive`; the example's other two test files cover `fill_live.ex` and a
field-type count read from disk. A hundred lines moved on a screen nothing
automated could see is the same bet that lost one file over.

Three tests now assert the numbered order, the sentence naming the step, and
that every button states its type. They are written against `render/1` rather
than `live/2`, and **the reason is a finding in itself**: `mount/3` calls
`reset/2`, which asks this example's own JSON API over a socket — `server:
false` in the test environment, so mounting raises `:econnrefused`. That is why
the page had no test, rather than nobody having written one. Starting an
endpoint for the suite would put a second listener on 4042 while
`scripts/examples.sh` is already starting one.

Seen red before being kept, the way `M46`'s gate was: a `type` removed from the
publish button and one legend renumbered turn two of the three red, and both go
green again when restored.

**The studio floor did not move.** Neither defect is reachable from `mix demo`
and the new tests are `mix test`'s, so the demo's own check count is unchanged
— which is criterion 8, and is the measurement that says a gate reading only
the demo could not have seen either defect.
