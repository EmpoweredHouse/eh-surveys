# branching — the graph

One booking form, filled four times, each fill showing something a graph does
that a list of questions cannot.

```bash
mix demo
```

Still nothing to install: one dependency, no database, no server, no process.

## The graph

```
traveller ──"with_others"──▶ party_size ──gt 4──▶ group_contact ─┐
    │                            │                              │
    │ (default)                  │ (default)                    │
    ▼                            ▼                              │
stay_nights ◀────────────────────┴──────────────────────────────┘
    │
    ▼
[ room_type · quiet_room ]   one page, section 0
    │
    ▼
newsletter ──▶ terminal "booked"
```

## What it shows

**Publication reads the graph, and says what it found.** Two warnings come back,
neither of them blocking: a `:blocking` question sitting behind a guard can be
bypassed by some routes, and edge 0 of `party_size` reads a question the
respondent may decline, so that guard **may evaluate to `unknown`**. The
analyser knows both before anybody fills anything in.

**`unknown` is not `false`.** The second fill declines `party_size` on purpose.
The guard is then neither true nor false, so it takes neither branch and the
traversal falls through to the unguarded edge. `flow-v1` §5.1.3 names collapsing
`unknown` to `false` as the likeliest way to get a three-valued evaluator
wrong — it lands in the same place here and in the wrong place elsewhere, which
is why the demo checks where it landed.

**A section is a page.** `room_type` and `quiet_room` are asked together and may
be answered in either order; the path still records them in traversal order,
because the path comes from walking the graph and never from the sequence of
calls. A page is well defined only where no edge inside it carries a guard, and
publication refuses one that does.

**There is no cursor, so there is nothing to invalidate.** The third fill gives a
party of six, answers the group contact, and then revises the party to two. The
route recomputes from the new answers; the group contact's answer stays in the
draft, costing the respondent nothing, and completion prunes it out of the
record. Revise it back to six and the work is still there.

**A returning respondent is two questions, not one.** The fourth fill publishes
version 2 and asks `EhSurveys.Delta.between/2` what may be reused:

| question | what changed | decision |
|---|---|---|
| `traveller` | nothing | `:carried` |
| `quiet_room` | nothing | `:carried` |
| `room_type` | gained an option | `:changed` |
| `stay_nights` | gained `max: 14` | `:unacceptable` |

The last two are refused for different reasons, and that is the point. A record
carries the question's **text** (`canon-v1` §6.5.1) but not its
**configuration**, so a reworded question has a moved snapshot and a valid old
answer, while a tightened one has an unmoved snapshot and an answer that no
longer casts. One gate would catch whichever half the implementer thought of.
`docs/adr/0029`.

## What it does not show

Persistence, authorisation and HTTP — `examples/headless`. A signature and a
supervised device — `examples/kiosk`.

## Files

    lib/branching/form.ex     two versions of one definition, and the graph
    lib/branching.ex          four fills
    test/branching_test.exs   the refusals, and two graphs publication rejects
