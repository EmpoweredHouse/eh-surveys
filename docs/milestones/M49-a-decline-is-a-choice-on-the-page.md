# M49 — A decline is a choice on the page, not a move in the store

Phase: 8 · Estimate: 1d · Status: in-progress · Depends on: M37 for the screen,
M41 for the read going back uses, M47 for the button this finishes

> Raised by the user, in three passes, each sharper than the last: the button
> gives no sign it was pressed; pressing it again should undo it; and — the one
> that names the cause — *why is a button press talking to the database at all?*
>
> The last question is the right one. Every other control on that page keeps
> its value in the browser and is recorded once, when **Continue** is pressed.
> The decline button is the only one that writes on click, and all three
> complaints are that one fact seen from three sides.

## The defects, measured on 2026-09-13

**1. Pressing it moves the page.** On the page that holds a single declinable
question, pressing *I would rather not say* jumped straight to the next page
without Continue being touched:

    before   "Which department?"                              7 of about 15
    press    (decline)
    after    "What brought you in?" and three others          8 of about 15

Recording the page's last outstanding question completes the page, so the
descriptor advances. Nothing else on that page can do this.

**2. It shows nothing.** The fieldset's HTML is **identical** before and after
the press — no class, no `aria-pressed`, no disabled state. After half a page
the respondent cannot tell which questions they declined.

**3. Pressing again does nothing.** Not a toggle, not an error: the progress
counter is unchanged and the screen is unchanged. There is no way back from a
decline except to answer the question instead, which the screen does not say
and which is only possible because the field stays editable.

## The cause, and the precedent that names it

The decline is an immediate event; every other field on the page is submitted
with Continue. That is the whole of it.

**The same file already fixes this for the signature**, and says why in a
comment written before this milestone:

> The pad pushes on every pointer-up, which is **before** the page it is on has
> been submitted — so the graph is still asking an earlier question and
> `Fill.sign/4` would be refused with "has not been presented". The ink is held
> here and recorded by the page's submit, in the order the graph asks, **like
> every other field**.

The decline button did not get that treatment. Giving it the same shape makes
the page uniform, makes the button two-state for free, and needs **no library
change** — an earlier reading of mine said it needed one, and that was wrong:
the four outcomes and the absence of any way to un-record a step only bind what
has already reached the store, and after this a decline does not reach the
store until Continue.

## What is settled

**1. Nothing in `packages/` changes.** `docs/adr/0032`. Both halves are screen
code in `examples/`.

**2. The draft stays server-side and the page still submits to it.** The
question *why talk to the database at all* is answered by the design and not by
this milestone: the graph decides the next question server-side
(`docs/adr/0006`), the kiosk demo kills a session mid-fill and re-attaches to
find the answers already recorded, and the record is evidence of what was
presented in what order. What changes is **when** one control writes, not
whether the page does.

**3. Going back is a read.** `docs/adr/0038`. That is what lets the kiosk half
below reach `EhSurveys.Fill.page_at/3` from the screen rather than through the
session that owns the fill's writes.

## Definition of done

Written before the code, in a commit touching this file alone.

**1. A decline is held on the page and recorded at Continue.** `handle_event`
for a `refused` outcome writes nothing to the store; it toggles the key in a
socket assign, the way `"sign"` already holds ink. The page's submit records
`:refused` for every key still held, in the order the graph asks — which is the
order `record/3` already walks.

**2. Pressing it twice leaves no trace.** Press, press again, submit: the
question is recorded as **unanswered**, not refused, and the path says so. This
is the criterion the user asked for in as many words, and it is the one that
could not be met while the first press wrote to the store.

**3. The page advances only on Continue.** Asserted against the measurement
above: declining the only declinable question on a page leaves the page where
it is.

**4. The pressed state is visible and is in the markup.** `aria-pressed`
carries it, because that is what the control means and what a test can read,
and the layout's stylesheet gives it a visible treatment. A reader can see
which questions they declined without scrolling their memory.

**5. A typed value and a decline cannot both be recorded, and which wins is
decided here.** The **decline** wins: the button is visibly pressed and a
pressed button that silently lost to a stray character would be worse than
either rule. Pressing it again releases it, so the way to give an answer
instead is the same gesture that got you there.

**6. `examples/kiosk` gets a Back button**, which `M41` made possible and no
screen but studio used. It reads `EhSurveys.Fill.page_at/3` with the
descriptor's `draft_id` rather than going through `Kiosk.Session`: the session
owns the fill's **writes**, and `docs/adr/0038` establishes that going back
writes nothing. It appears only where there is somewhere to go back to, as
studio's does.

**7. Both halves are demonstrated in a browser**, because three of the last
four milestones were opened by defects only a browser could see and this one is
entirely about what a screen does.

**8. The tests are seen red before they are kept.** `examples/studio`'s
`fill_live_test.exs` gains the toggle and the does-not-advance cases, and
kiosk's gains Back. `Phoenix.LiveViewTest` can reach all of it: these are
`phx-click` events and rendered markup, not the form-submit behaviour trap 113
is about.

**9. All gates green, locally and in CI**: `mix gates` in every package, then
every script under `CLAUDE.md`'s Commands; then `gh run list` and `gh run view
<id> --json jobs`, read job by job. Free 4041 and 4042 first, one `lsof` per
port — trap 112.

**10. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing, with
`{"type":"complete","status":"review_completed"}` checked before a result is
recorded — the first attempt died in transport last time.

**11. The plan goes back to carrying no `→ current`.**

## What this milestone deliberately does not do

**Move the fill to the client.** The draft is server-side for the reasons in
"What is settled", and this milestone makes one control agree with the page it
is on rather than changing where the fill lives.

**Add a way to un-record a step.** Not needed, and that is the point: a decline
that has not been submitted was never recorded, so there is nothing to remove.
A decline that **has** been submitted is still undone by answering the question
— the library has always allowed that, and `spec/flow-v1.md` §6.4.1 is why.

## Decisions taken

None yet.
