# M37 — A fifth example: the studio, where a definition is built and then filled

Phase: 8 · Estimate: 5d · Status: in-progress · Depends on: M19, M22, M30,
M31 and M36

> This file is a **reservation**, not a work order, and it is written the way
> every one since `M21` has been: the constraints that are already settled are
> recorded, so that the work order written when the work starts inherits them
> rather than rediscovering them. Whoever starts `M37` writes the rest, and
> `CLAUDE.md`'s rule applies — if these reads are not enough to begin, fixing
> this file is the first task. The Definition of done is written **before** any
> of the milestone's content, in its own commit.
>
> Every reservation so far has missed one argument that turned out to matter.
> `M22` missed which action an export asks, `M26` its second carry gate, `M29`
> where the request bytes are posted, `M30` that a gate resting on a missing
> contract checks nothing, `M31` that the invariant it was most likely to break
> was enforced by nobody, `M32` that the package file list it was about to edit
> was already wrong, `M33` that the path checker it was writing could be
> demonstrated rather than argued, `M34` that a version requirement written for
> a released package does not match the one in the tree. Expect one here too.
>
> This one's risk is `M31`'s, sharpened. `M31`'s reservation warned that an
> example could quietly become the thing ADR 0016 refused to ship — a component
> library with a compatibility promise, wearing a directory name. **An
> authoring UI is the most tempting thing in this repository to depend on.** A
> kiosk is visibly one deployment's opinion about a counter, and nobody mistakes
> it for a product. A studio looks like the library's admin panel, and the
> reason to expect that mistake is that it would be a *useful* product. Every
> constraint below that reads like bookkeeping is there because of that
> sentence.
>
> The second risk is different in kind and belongs at the top rather than
> buried: this milestone **reopens a finished plan**. `M34` was the last, and
> `IMPLEMENTATION.md` carried no `→ current` when this file was written. ADR
> 0032 reserved the fifth example to a written decision and said why to be slow
> — *this plan grew by absorbing one more obviously-right thing at a time* — and
> a studio is exactly such a thing. So the first criterion is an ADR, and the
> ADR is permitted to say no.

## Goal

A fifth runnable example in which somebody **builds** a definition and then
fills it, so that the fifteen field types, the assurance ladder and the
verification story are things a reader can cause rather than read about.

Today there is nowhere to look. The four examples render nine of the fifteen
types between them, and none of them lets anybody author: `Kiosk.Form`
hardcodes its consent form and publishes it like a seed, `Kiosk.Access` refuses
all three authoring actions on a device by design, and `KioskWeb.FillLive`
renders `statement`, `boolean`/`consent`, `select_one` and `signature` and
sends everything else to a generic `<input type="text">`. A reader asking *which
type do I use for this, and how do I check the signature verified* has to
assemble the answer from three directories and a moduledoc.

Nothing in the library is missing for it, and that is the point:
`EhSurveys.Authoring.Params` already turns a decoded body into a definition
without creating an atom from data, `EhSurveys.Web.Router` already has the whole
route set from `POST /definitions` to `complete`, and `EhSurveys.Descriptor`,
`EhSurveys.Results`, `EhSurveys.Evidence` and `EhSurveys.Submission.verify/1`
close the loop. The studio is a **loop around existing functions**, which is the
only shape ADR 0016 and ADR 0032 permit it to have.

## Read first

`docs/adr/0032` **in full** — it is this milestone's brief and its gate: what
`examples/` is, what it may cost, what may depend on it, and the paragraph under
"What this does not decide" reserving the fifth to a written decision. Then
`docs/adr/0030`'s section *"What is free, and what the money is actually for"*,
also in full, which is the whole of the timestamping argument below and already
measured the thing a reader will ask about; `docs/adr/0016` (the two tests:
would this still be the right shape for the third consumer, who has a good
network and no tablet — and does that consumer need it to **use** the library or
to **build their product**) and `docs/adr/0006` (the medium test, and why a
signature pad is not the library's); `docs/adr/0026` (a section groups questions
and the record does not know — a builder that cannot group builds definitions
the library can express and the studio cannot); `docs/adr/0019` (the router is
one `Plug` the host mounts) and `docs/adr/0025` (Ecto is a driver).

`docs/design.md` §0, for what the library is for stated positively so it can be
checked in both directions, §4 and §4.1 for the frontend contract — *"no markup,
no CSS classes, no framework assumptions"* — and §6's non-goals, which name what
an example may contain and a package may not.

`docs/traps.md`'s group `## The examples`, all three of it. Trap 90 is
load-bearing here rather than incidental: `String.to_existing_atom/1` on data
from a client raises, and in LiveView that kills the process halfway through a
fill. A builder screen is a form that posts *type names* — fifteen of them, from
a select the reader controls — so this milestone hands that trap more surface
than the whole of `M31` did.

And two directories rather than documents. `examples/kiosk` in full, because it
is the pattern being copied: how `Phoenix.LiveViewTest` drives a fill
server-side with no browser and no bundler, how `phoenix.js` and
`phoenix_live_view.js` are served from their own packages' `priv/static`, and
how `Kiosk.Pad` reduces ink on the way in and never on the way out. Then
`examples/headless/lib/headless/client.ex` — `:httpc`, because these are real
requests, and the studio makes two kinds.

Current `EhSurveys.Authoring.Params` — **read the moduledoc; it is the brief for
the authoring half** — `EhSurveys.Web.Router`, `EhSurveys.Descriptor`,
`EhSurveys.FieldType.Loader` and `EhSurveys.Tsa`.

## What is already settled, and is not to be reopened

**1. It is an example, and ADR 0016's second test says which kind.** A studio is
what the third consumer needs in order to *build their product*, not to *use the
library*, which makes it an example or a guide. It cannot be a guide: every
```` ```elixir ```` block in `guides/` is executed against the core alone by
`guides.sh`, and this needs Phoenix, LiveView and a database. So it is an
example, it is copied rather than depended on, it is published nowhere, and it
is allowed to be deleted.

**2. Nothing in `packages/` may depend on it, and `Studio` enters the namespace
regex in the same commit.** `scripts/examples.sh` reads
`(Plain|Branching|Kiosk|Headless)\.[A-Z]`. A fifth namespace absent from that
alternation leaves the invariant unenforced for exactly the new code — which is
the miss `M31`'s reservation made, named, and recorded in the ledger above.
Adding a directory means editing that line, the way adding a script means
editing `CLAUDE.md`'s gate list.

**3. It carries no version matrix and no compatibility promise, and the
`examples/README.md` row says so in ADR 0032's own words.** This is constraint 1
restated as a document, and it is separate because the temptation is separate: a
reader who finds an authoring UI in a library's repository will ask whether it
is supported before they ask whether it is good, and the answer has to be
written where they are looking.

**4. "Minimal render" is a countable property, not a taste judgement.** Fifteen
branches is the goal; "minimal" is what stops it becoming a product. The
boundary: studio ships **no new JavaScript**. Exactly one file matches
`priv/static/*.js` and it is `pad.js` copied from `examples/kiosk`. Everything
else is server-rendered over LiveView events — `grid` is a radio matrix,
`ranking` is up-and-down buttons, `select_many` is checkboxes, `scale` is
radios, `attachment` is a LiveView upload. `ls priv/static/*.js | wc -l` is the
check, and the reason to state it as a command is that every other phrasing of
"keep it simple" has no failing case.

**5. Authoring goes over HTTP; filling goes through LiveView.** Not a taste: the
claim that earns the split is in `EhSurveys.Authoring.Params`' own moduledoc —
*a definition posted and then read back carries the same two members, so a
builder edits what it was given.* Today that sentence stands in a moduledoc and
nothing in the repository executes it. A builder screen that loads a draft,
changes one question and posts it back **is** that round trip, which makes the
studio the first test of a claim the library already makes.

**6. `:timestamped` is wired, against a free authority, and the example names no
provider in code.** ADR 0030 settled every part of this and this milestone
inherits it rather than re-arguing it. The protocol is free; a token from
`https://freetsa.org/tsr` verifies through exactly the same eight checks as any
other, and the spike already fetched one, which is
`spikes/m29-rfc-3161/fixtures/live.tst`. What money buys is a trust anchor
somebody else will accept: freetsa runs its own root, that root is **in no
operating-system trust store** — measured, and asserted in
`Spike.InteropTest` — it is not a qualified trust service under eIDAS, and it
undertakes nothing about existing in thirty years, which is the interval the
rung is for. ADR 0030 closes on *"`M30` names no provider and recommends
none"*, and an example that hardcodes a hostname recommends one, in the
directory a reader copies. So: the URL arrives in `EH_SURVEYS_TSA_URL` with **no
default**, the way `:access` has no permissive default; `examples/studio/README.md`
names freetsa as one thing a reader may type, with that caveat in one sentence;
and nothing under `lib/` contains a hostname.

**7. The demo branches on the network and skips nothing.** With
`EH_SURVEYS_TSA_URL` set, the studio stamps a sealed record for real and the
demo checks the token verifies at its own `genTime`. Without it, the demo checks
the **refusal**: `EhSurveys.Definition.publish/2` refuses a `:timestamped`
definition until a timestamp client is configured. Both branches count toward
`ok - <n> checks`, and neither is a skipped test — a claim that stops being
checked is the failure mode this repository gates against everywhere else, and a
tagged `@moduletag :skip` would be that failure mode wearing a network cable.
CI runs the offline branch, because a gate that needs a third party is a gate
that goes red on somebody else's Tuesday.

**8. The studio supplies the transport, because ADR 0030's seam falls there.**
That was `M29`'s missed argument — *where the request bytes are posted* — and it
is the reason `eh_surveys_tsa` builds and verifies tokens but performs no HTTP.
The studio is the first place in this tree where a **host** posts a TSQ over the
wire, which makes it the first demonstration of the seam rather than a second
description of it. `:httpc`, as `Headless.Client` does, and it lives in the
example where it costs a package nothing.

**9. Publication's own refusals are the demo, not an error path.** A `:signed`
definition declaring no `:blocking` `signature` question is refused at authoring
time rather than discovered at the counter — that is `Kiosk.Form`'s moduledoc,
and in a studio it is something a reader can *cause* and watch, which is a
different quality of evidence. The same for `:timestamped` without a client, for
a guard naming a question that does not exist, and for the warnings `publish`
returns **without** blocking: a terminal reachable with a `:required` question
unanswered is deliberate, and a builder that hid that warning would teach the
opposite of what `Kiosk.Form` documents.

**10. It needs PostgreSQL.** Authoring over HTTP goes through the store, so
`NEEDS_DATABASE` in `scripts/examples.sh` gains `studio`. CI's `examples` job
already provides the service and `EH_SURVEYS_DATABASE_URL`, and its cache key
already globs `examples/*`, so the workflow needs no edit for the run itself —
only its stale comment.

**11. Credo, Dialyzer and coverage are not gates on an example**, and ADR 0032
argues why: coverage is meaningless where the demo *is* the exercise, Dialyzer
would want a PLT per example to type-check code nothing calls, and Credo
enforces the conventions of a codebase somebody maintains. `mix format
--check-formatted` and `mix compile --warnings-as-errors` **are** gates, because
an example that compiles with a warning is an example teaching the warning. And
`mix demo` must print `ok - <n> checks` against a floor added to `EXAMPLES`.

## The decision this milestone must not make by accident

**Whether `EhSurveys.AttachmentStore` exists.**

`packages/eh_surveys/lib/eh_surveys/field_type/attachment.ex` says an `attachment`
answer is an opaque host reference recorded "behind an `AttachmentStore`
behaviour — with no shipped implementation, stated explicitly rather than
implied", and `docs/design.md` §6 says the same thing in almost the same words.
`grep -rn "defmodule EhSurveys.AttachmentStore" packages/` finds nothing. There
is no such module.

Nothing has needed one, because `attachment` is one of the six types no example
renders, and a type nobody renders has nowhere to put a file. The studio is the
first thing in this tree that would: fifteen branches includes `attachment`, and
an upload has to land somewhere before a reference can be recorded.

The sharper point, and the reason this is a decision rather than an oversight:
**the library would never call it.** An `attachment` answer is an opaque string
the host supplies; the host puts the file wherever it likes and hands back the
reference; nothing in `eh_surveys` opens, reads, moves or deletes a file. A
behaviour nobody calls is documentation with a compile-time check attached,
which is a legitimate thing to ship and a different thing from what these two
sentences describe.

So there are two honest outcomes and the accident is a third. The accident is
the studio defining `Studio.Attachments` with callbacks of its own invention
while both documents go on describing a behaviour nobody wrote — which is how a
document stays wrong for a year. The outcomes are: the core gains the behaviour,
which costs no dependency and to which ADR 0025's argument for `Store` applies
unchanged, but which is **core work and its own milestone** rather than an
example's side effect; or both sentences are corrected to say this is a seam the
host fills and is not a behaviour. **ADR 0035 picks. This file does not.**

Either way, one thing is settled: whatever the studio puts behind an upload is
the thing a host swaps for S3, so its callbacks are named for that and its
README says where S3 goes. An example whose file handling could not be replaced
is an example teaching the wrong seam.

**And the softer one: whether the fifth example happens at all.** This
reservation does not presuppose it. ADR 0032 deferred the count to a written
decision and gave a reason to be slow that applies to this milestone by name. If
ADR 0035 comes out no-go, `M37` is retired the way nine ids before it were
retired — it keeps its row, keeps its id, and points at the decision that
retired it — and the six unrendered types become a `docs/traps.md` entry or a
paragraph in a guide instead.

## Scope

In: one Mix project at `examples/studio`, starting in one command, with a
builder screen that authors over the JSON API and a fill screen in LiveView;
fifteen render branches; the assurance ladder including a wired `:timestamped`;
a verification panel; `Studio.Access` refusing by default; a demo that checks
its own claims; the three lines in `scripts/examples.sh`; and the counted claim
plus every stale "four" in prose a gate does not read.

Out: any change to `spec/`; a sixth `jsonb` location; any dependency added to
any package; a real object store; an identity model — `Studio.Access` is a
module, a `@behaviour` and a `case` whose last clause refuses, as
`Headless.Access` is; and `docker-compose.yml` and `.claude/launch.json`, which
are `M38` because they change commands three existing examples already tell a
reader to type.

## Definition of done

To be written when the work starts, and committed **on its own, before any of
this example's code exists** — because a criterion chosen to fit fifteen
branches that already render is not a criterion, and a milestone about showing a
reader how to check things cannot be the one that asserts its own results.

Whatever else it contains, it contains an ADR amending `docs/adr/0032`: that ADR
reserved this decision to a written one, and this milestone does not get to take
it by building something. The ADR may say no.

## Decisions taken

None yet.
