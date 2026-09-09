# 0016 — A survey engine, not one application's feature set

Date: 2026-09-09 · Status: accepted · Retires `M23`, `M24`, `M25`, `M27`, `M28`
· Amends `docs/design.md` §2.2, §5 and §6, and adds §0 · Extends the test in
ADR 0006

## Context

This library began as the reusable half of an application with a fixed
functional scope. Covering that scope completely was never the goal — and the
distinction was never written down, so the plan kept absorbing that
application's remaining requirements one milestone at a time, each of which
looked like ordinary diligence when it was added.

ADR 0006 caught the first instance and named the mechanism: the drift is not in
an artifact, it is in the reasoning, where one deployment's conditions are
promoted to a library-wide cost. It also left behind the test. Five milestones
in phases 5 and 6 fail it, and they fail it the same way — each is a **medium**
or a **deliverable** of one deployment rather than a capability of a survey
engine.

## What the library is for

Stated positively, because a boundary that only lists exclusions gets argued
back one exception at a time:

**Authoring and versioning definitions, filling them under a recorded graph
traversal, reading the answers back, and — optionally — making the resulting
record provable.**

Everything else stays the host's: identity, transport, supervision, background
work, presentation, and the shape of any document it chooses to produce. That
list is not modesty. Every entry on it is something a host has *already* solved
before it reaches for a survey library, and a library that solves it again is
one they have to fight.

## Decision

Five milestones are retired. Ids are never recycled, so each keeps its row in
`IMPLEMENTATION.md` and points here.

**`M23` HTML render from the record** — retired, absorbed. The claim worth
keeping is that a record is self-sufficient: `canon-v1` §6.3 and §6.5.1 mean a
reader holding only the bytes and the specification can verify and render them.
Handing out that projection as **data** satisfies it, and `M22` does. Markup
does not: §4 promises a frontend contract with "no markup, no CSS classes, no
framework assumptions", so an HTML writer in the library contradicts that
sentence rather than extending it. The renderer is about twenty lines in an
example.

**`M24` PDF backend and Oban workers** — retired outright, and the clearest
case. §6 already holds that a rendered document is not the stored format, so a
PDF is a derived view, and a derived view of a record is a product decision the
way a CSV shape is (§2.7). It is also the only milestone in the plan requiring a
runtime outside the BEAM — a browser, `wkhtmltopdf`, or a PDF writer to maintain
forever. The Oban half fails for the reason already settled about connection
pools: **the library starts nothing.** A host that runs jobs has a queue, a retry
policy and observability of its own; verification is already streamed and
parallel in the core and is called from the host's worker. What remains is a
guide.

**`M25` Reference LiveView components** — retired as a package; the reference
implementation becomes an example under `M31`. Published, it buys a Phoenix and
LiveView version matrix, a compatibility promise across both, and an issue
tracker, in exchange for components §6 already says a host is expected to
replace. As an example it buys none of that and teaches the same thing. §6's
non-goal is sharpened accordingly: not "the components we ship are deliberately
basic" but **no components are shipped**.

**`M27` `Requirement` and `outstanding/3`** — retired outright. "What does this
subject still owe, and how often" is a per-person obligation schedule, and §6
already names **no scheduling** as a non-goal. It also needs the library to hold
a subject as an entity persisting across records, which is the closest any
milestone came to crossing §3's "the library owns no identity".

The part that is genuinely the library's already exists and is enough:
`EhSurveys.Policy.valid_until/2`, `expired?/3` and `review/3` answer *is this
record stale* for a record the host selected. Which records to select, for whom,
and what to do about a gap needs the host's calendar, its tenancy and its notion
of who is owed a form — none of which is here. No `requirements` table is
reserved any more.

**`M28` `Session` as a supervised process** — retired, moved into the kiosk
example under `M31`. A `GenServer` under a `DynamicSupervisor`, registered by
device, one instance per handover, is a delivery loop, and ADR 0005 already
decided that delivery is a loop *around* pure functions rather than a surface the
library owns. Shipping it would make the library own supervision, a registry
keyed on `device_ref` and an idle-timeout policy for exactly one medium, while
the third consumer's medium is a web request whose process lifetime Phoenix
already manages.

The durable half is done and stays: a draft is a row with `expires_at`, its
activity refresh landed in `M10`, and `M19`'s Runner is pure. A crash discarding
in-memory state at no cost to the respondent is a property of *where the draft
lives*, not of a process the library must supply.

This is the move ADR 0006 made with the signature pad, for the same reason —
which is the strongest argument for making it. Treating this case differently
would mean the earlier decision was about a signature pad rather than about a
boundary.

## What this does not change

The frozen specifications, and in particular `channel` and `device_ref` in
`canon-v1` §6.1. Recording the medium a form was presented through is not
operating that medium: §6.2.3 gives `channel` no semantics at all — not
validated against a list, deriving no behaviour — and ADR 0004 settled why a
record must state it. The drift was never that field; it was the library
*driving* the device.

The assurance ladder, unchanged in all five levels. `M22` stays, narrowed to a
data structure and a documented layout rather than an archive writer, and keeps
`{:export_evidence, id}` in the `Access` vocabulary. `M26` stays: graph-aware
delta is pure, needs nothing external, and depends only on the cross-version
`questions.key` that already exists. `M29` and `M30` stay, because `:timestamped`
is a rung of the ladder rather than a medium — with `M30` reduced to requesting,
verifying, archiving and re-stamping on demand, and no scheduler, for the same
reason `M24` has no workers.

## Consequences

Phase 5 is now empty. Phase numbers are stable for the reason ids are:
renumbering would silently move every existing reference to a phase in the
milestone files, so the phase keeps its number and keeps nothing.

The remaining estimate falls from 37 days to about 26. `M31` grows from 3 to 5,
absorbing three things that used to be milestones.

`docs/design.md` gains §0, stating the scope positively; §2.2 stops reserving a
requirements table, §5 loses the kiosk-session paragraph, and §6 gains four
non-goals and sharpens a fifth. `README.md` loses its promise of LiveView
components and the `_render`/`_oban`/`_phoenix` packages from its diagram.
`EhSurveys.Draft.progress/1` pointed at `outstanding/3` in `M27` for deciding
whether a fill is finished; it now points at the graph, which is what actually
answers that.

ADR 0002 reserved the names `eh_surveys_render`, `eh_surveys_oban` and
`eh_surveys_phoenix`; no package will be published under any of them. ADR 0012
reserved a requirements table for `M27`, and `M10` and `M16` name
`outstanding/3` as theirs to call. Those sentences are superseded here rather
than edited there: a closed record keeps its text, because it says what was
decided when, and editing a forward reference inside one makes the record less
useful rather than more accurate. Live work orders and shipped documentation are
the opposite case and were corrected — `M19`'s scope, the PostgreSQL package's
reserved-table list, and `EhSurveys.Draft.progress/1`.

## The test, and a second one

ADR 0006's test — *would this still be the right shape for the third consumer,
who has a good network and no tablet?* — catches a medium. It does not catch a
deliverable: a PDF is not obviously a medium, and an obligation schedule is not
one at all. So a second test, which all five failures share:

**does the third consumer need this to *use* the library, or to *build their
product*?** If the second, it is an example or a guide. Both are cheaper to
write, cheaper to be wrong in, and neither carries a compatibility promise.
