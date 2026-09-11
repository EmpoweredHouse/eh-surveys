# M43 — The kiosk looks finished, and the two examples still share no code

Phase: 8 · Estimate: 1d · Status: done · Depends on: M31 for the kiosk, M37 for
the design it borrows from

> This file is a **reservation**: a goal, the settled constraints, and no
> Definition of done. The criteria are written when the work starts and
> committed on their own first, which is the rule `M29`, `M30`, `M37` and `M41`
> were all held to.
>
> It exists because somebody opened both examples in a browser at once and
> asked why they look different. That is the only way this was ever going to be
> found: no gate renders a page, and `docs/adr/0016` refuses to put a browser in
> CI.

## Goal

`examples/kiosk` stops looking like a draft beside `examples/studio`, **without
the two sharing a line of code**.

## The defect, and it is a small one

Read from the tree on 2026-09-11:

| | `examples/kiosk` (4041) | `examples/studio` (4042) |
|---|---|---|
| `layouts.ex` | 48 lines | 113 lines |
| colour | none; the browser's defaults | `--ink`, `--muted`, `--line`, `--bg`, `--card`, `--accent` |
| dark mode | none | `prefers-color-scheme` |
| shared code | — | none; the studio names the kiosk only in prose |

Two things make them differ and **only one of them is a decision**.

**Deliberate, and it stays.** They are different media. The kiosk is a tablet at
a counter asking one question per screen at `18px`; the studio is a desktop tool
with three screens and a page of fifteen questions. `docs/design.md` §4 promises
a frontend contract of data — "no markup, no CSS classes, no framework
assumptions" — so each host writes its own look, and two examples rendering
identically would quietly suggest the library ships one.

**Not deliberate, and it is a backlog.** The studio came later, in `M37`, and
simply got more care. `examples/kiosk/README.md`, `examples/README.md` and
`docs/adr/0035` were searched: **nothing anywhere says the kiosk is plain on
purpose.** An unstated choice and an unfinished job look identical from outside,
which is the same shape as `M38`'s two container names.

## Read first

`examples/kiosk/lib/kiosk_web/layouts.ex` and
`examples/studio/lib/studio_web/layouts.ex`, side by side — that is the whole
brief and it is 161 lines. Then `docs/adr/0032` for why an example may cost
whatever a host costs and why nothing may depend on one, and `docs/design.md` §4
for the sentence that keeps the look out of the library.

`docs/traps.md`'s group `## The examples`, and 108 and 109 in particular: they
are about running an example in a browser, which is the only way to do this
work.

## What is already settled

**1. No shared module, no shared file, no shared stylesheet.** An example is
"copied rather than depended on" and is "allowed to be deleted" — CLAUDE.md,
and `docs/adr/0032` is why. A common CSS module would make neither of the two
deletable on its own, and `examples.sh` reads all five independently. What
crosses between them is text, pasted.

**2. The medium difference is the point and is preserved.** One question per
screen, `18px` base, touch-sized controls. A kiosk that renders like a desktop
tool would be a worse demonstration of what a kiosk is, and this milestone is
not an invitation to redesign it.

**3. What is borrowed is the token vocabulary and the dark-mode block**, not
the layout and not the card treatment. The goal is a kiosk that looks finished,
not a kiosk that looks like the studio.

**4. No bundler, no downloaded asset, no CSS framework.** `KioskWeb.Layouts`
says it today — the scripts come from the dependencies' own `priv/static` and
nothing is fetched at build time — and that survives. A design that needs a
build step is a different milestone and probably a refused one.

**5. `examples/plain`, `examples/branching` and `examples/headless` are not
touched.** None has a browser half.

**6. Nothing here changes what either example demonstrates.** No screen gains
or loses a claim, no check count moves for a reason other than a check being
added, and `test/coverage_test.exs` and the fifteen render clauses are
untouched.

## Scope

In: `examples/kiosk/lib/kiosk_web/layouts.ex`, and whatever of
`examples/kiosk/lib/kiosk_web/fill_live.ex` the classes it names require. One
sentence in `examples/kiosk/README.md` if the result deserves a claim.

Out: `packages/`; a design-system anything; a change to what the kiosk asks or
records; the other three examples; a gate that renders a page, which
`docs/adr/0016` already refused.

## Definition of done

Written before any of the work, in a commit touching this file alone —
`IMPLEMENTATION.md` already carries `→ current` here.

The sentence this file already committed to is the first of them.

**1. It is seen, not inferred.** The kiosk's fill screen is opened in a browser
in **both** colour schemes and read. Nothing in this repository renders a page —
`docs/adr/0016` refused to put a browser in CI and that is not reopened — so a
criterion satisfied by reading the CSS would be satisfied equally by CSS that
does not work. The closing commit says what was looked at and in which scheme.

**2. Dark mode works rather than being declared.** Checked with
`prefers-color-scheme: dark` actually emulated, not by finding the media query
in the file. Both the page background and every control — inputs, the buttons,
the signature `canvas` — legible, because the kiosk's controls currently have no
colours of their own and would otherwise inherit a light-mode default onto a
dark ground.

**3. The tablet shape survives, and it is measured.** The base font stays at
**18px** — the studio is 16px and this difference is the medium, not an
oversight. One question per screen. The submit control is at least 44px tall,
read from the rendered page with `getBoundingClientRect`, not from the padding
in the stylesheet.

**4. No shared file, and neither example names the other in code.** Afterwards
as before: `examples/kiosk` refers to nothing under `examples/studio` outside
prose, and `scripts/examples.sh` still runs all five independently. What crosses
between them is text, pasted.

**5. Only what the kiosk renders is styled.** Its markup vocabulary is twelve
things — `p`, `.hint`, `.error`, `h1`, `h2`, `section`, `fieldset`, `legend`,
`button`, `input`, `code`, `canvas` — read from
`examples/kiosk/lib/kiosk_web/fill_live.ex` on 2026-09-11. The studio's rules
for tables, `ol.ranking`, `select`, `textarea`, `svg` and `a` are **not**
copied: dead CSS in a file whose whole point is that a host writes its own look
would be the opposite of the lesson. If the number has changed by the time the
work starts, the inventory is what is wrong, not this criterion.

**6. Whatever stays different is stated.** This milestone exists because an
unstated choice and an unfinished job look identical from outside. So anything
the kiosk deliberately keeps — its own sizing, a control the studio styles and
it does not — is named in `examples/kiosk/lib/kiosk_web/layouts.ex`'s moduledoc
or in its README, in one sentence. A second reader opening both at once should
find the answer written down rather than have to ask again.

**7. Nothing it demonstrates moves.** `mix demo` still makes 26 checks against a
floor of 26, the three test files still pass, and no screen gains or loses a
claim. A check count that changes means something other than CSS changed.

**8. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list` and `gh run view <id> --json jobs`,
read job by job. `examples.sh` starts the kiosk's endpoint on 4041, so a server
left running from `.claude/launch.json` makes it fail with `:eaddrinuse` —
`M38`'s closing note and traps 108 and 109.

**9. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing under "Decisions taken".

**10. No ADR is expected.** `docs/adr/0032` already settles what an example may
cost and `docs/design.md` §4 already says the look is the host's. If the work
finds itself arguing with either — a shared stylesheet starts looking necessary,
say — that is an ADR and a correction, not a note here, and settled constraint 1
says the answer is no.

**11. `M43` is marked done here and in `IMPLEMENTATION.md`, and the pointer
moves.** The candidates are `M42`, which must not be started before its shape is
agreed, and the four assurance levels in `examples/studio`, which have no id and
no criteria. Naming the successor is part of closing this milestone.

## What these criteria deliberately do not require

**A redesign.** Settled constraint 2. The kiosk asks one question per screen at
tablet size and that is what it is for; a kiosk that renders like a desktop tool
would demonstrate less than it does now.

**Parity with the studio.** The goal is a kiosk that looks finished, not a kiosk
that looks like the studio. Two examples rendering identically would suggest the
library ships a look, which `docs/design.md` §4 spends a sentence refusing.

**A gate.** Nothing here can be checked without rendering a page, and
`docs/adr/0016` declined that. This is the one milestone in the queue whose
evidence is a person looking, which is why criterion 1 asks the closing commit
to say what was looked at — the record is the only artifact.

## Decisions taken

**The milestone found a defect it was not looking for, and fixing it was not
optional.** Criterion 1 asked for a person to open the page, because nothing
here renders one. Opening it showed that **every `boolean`, `consent` and
`select_one` question in this example was unanswerable in a browser**, and had
been since `M31`.

LiveView's `extractMeta` collects every `phx-value-*` attribute into the
payload and then does `meta.value = el.value` for any element whose `value`
property is defined — and a `<button>` with no `value` attribute has
`value === ""`. So the screen sent an empty string where the markup said
`true`, and `Kiosk.Channel` answered *"needs to be yes or no, and this screen
sent \"\""*. The value now travels in the button's own `value` attribute.

This is outside the Scope this file settled, which named a stylesheet and a
README sentence. It is not a widening of choice: **criterion 1 could not be
completed without it.** The screens this milestone had to look at — the text
box, the signature pad — are behind the consent question, and the consent
question could not be answered. Polishing the CSS of a form nobody can fill in
would have been the worse call.

**Why twenty-eight green tests sat on top of it.** `Phoenix.LiveViewTest` does
not reproduce the browser here: `element(...) |> render_click()` reads the
`phx-value-*` attributes and sends them, so the test clicking that exact button
passed while the screen was unusable. Three tests selected
`button[phx-value-value=...]` and now select `button[value=...]`; a new test
asserts the **markup**, which is the only part of this a test can hold, and it
fails against the old attribute. `docs/adr/0016` declined a browser in CI and
this is the bill for that decision — recorded rather than used as an argument
to reopen it, because the alternative is a browser in every build forever.

**`examples/kiosk/README.md` said "Everything else is executed".** It does not
now. That sentence is how the defect stayed invisible: it was true of the
events and false of the screen, and no gate can read the difference. Traps 110
and 111 carry the two halves — the shadowing together with the test blindness,
and a LiveView on `127.0.0.1` refusing a socket opened from `localhost`, which
cost half an hour of this milestone before the server log explained it.

**On the design itself, which is what the milestone was for.** The studio's
tokens and dark-mode block are pasted, not shared — settled constraint 1, and
`scripts/examples.sh` still reads all five examples independently. Twelve
selectors are styled and no more, so the studio's tables, rankings, selects,
textareas, `svg` and links are absent: dead CSS in the one file that exists to
show a host writing its own look would invert the lesson.

What stays different is now **stated** in `KioskWeb.Layouts`' moduledoc, which
was the root cause rather than the symptom: an unstated choice and an
unfinished job look identical from outside, and nothing said the kiosk was
plain on purpose because it was not.

**`/code-review high` found two claims in my own comments** and both were
wrong in the same way — arithmetic and attribution asserted rather than
checked. `rem` resolves against the root element, so `2.75rem` is 44px and not
the 49.5px a comment claimed; the 48px measured comes from content and padding,
and the `min-height` is a floor rather than the thing producing it. And "one
question per screen" is `Kiosk.Form` declaring no sections, not the screen
enforcing anything: `asking/1` draws whatever the page holds.

**CodeRabbit found nothing**, over `f891e8f..4669bcf`.

**The successor is `M44`**, reserved in the closing commit: the studio offers a
choice of assurance level, including `:qualified`, which this library cannot
publish and where the refusal is the demonstration. Not `M42` — criterion 11
said not without its shape agreed first, and it has not been.
