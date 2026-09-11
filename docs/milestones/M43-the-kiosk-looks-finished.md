# M43 — The kiosk looks finished, and the two examples still share no code

Phase: 8 · Estimate: 1d · Status: in-progress · Depends on: M31 for the kiosk, M37 for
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

To be written when the work starts.

Whatever else it contains: the two examples are opened in a browser, in both
colour schemes, and the kiosk is seen — not inferred — to be legible in each.
Nothing in this repository renders a page, so a criterion satisfied by reading
the CSS would be satisfied by CSS that does not work.

## Decisions taken

None yet.
