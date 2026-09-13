# M47 — The builder page says what its controls do, and a decline does not submit it

Phase: 8 · Estimate: 1d · Status: in-progress · Depends on: M37 for the example,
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

To be written under criterion 6.

## Decisions taken

None yet.
