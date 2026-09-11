# M37 — A fifth example: the studio, where a definition is built and then filled

Phase: 8 · Estimate: 5d · Status: done · Depends on: M19, M22, M30, M31,
M36, M39 and M40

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

## What the milestone must show

Eleven, and they are written before any of this example's code exists. ADR 0035
accepted the milestone and narrowed its purpose — *execute claims this
repository makes and nothing runs, rather than display the type set* — so these
are that purpose made falsifiable. Where a criterion would be satisfied by code
that checks nothing, it carries the other half; `M29`'s fourth criterion is the
precedent and the reason is the same.

**1. The round trip, with a comparison that is capable of failing.** A
definition posted to `POST /definitions`, read back, and posted again stores
something byte-identical to the first. Alone that is also true of a system that
faithfully preserves nonsense, so two more: a body with one member changed
stores a **different** definition, and a misspelt member — `signature_requird` —
is refused naming the member rather than accepted with a default. And the pair
`EhSurveys.Authoring.Params`' moduledoc singles out survives both directions:
`sections` as an ordered list, and each question's `section` ordinal, which is
the one shape JSON has no term for.

**2. Fifteen branches, counted against the tree rather than against a number.**
The studio's suite reads
`packages/eh_surveys/lib/eh_surveys/field_type/` and asserts one render clause
per type, excluding `config.ex`, `loader.ex` and `option.ex`. Not a literal
fifteen: a hardcoded count is a count somebody has to remember to update, and
the point of the criterion is that a sixteenth type makes this red without
anybody remembering anything.

**3. There is no catch-all render clause.** A type the studio does not know
raises rather than drawing a text box. This is the criterion with a named
failing case: `KioskWeb.FillLive` sends everything it does not recognise to
`<input type="text">`, which is how six field types stayed unexercised across
four examples that all appeared to render them.

**4. Every type is filled, sealed, verified and read back — not merely
rendered.** One definition carrying all fifteen, one fill answering every one,
sealed; `EhSurveys.Submission.verify/1` returns `:ok`; and `EhSurveys.Results`
reads back the values that were entered. The other half: mutating one stored
byte makes `verify/1` fail. Without it, `:ok` proves that a function returned an
atom.

**5. `attachment` crosses the seam ADR 0035 describes, and the record holds no
file.** The studio stores the file, the answer is the reference string, and the
sealed payload carries that string and no bytes. The other half is a count: the
`jsonb` locations are still five. This is the criterion that would have caught
`AttachmentStore`, which is the whole reason the fifth example was accepted, so
it is the one to write first.

**6. A host posts a TSQ, and the offline branch checks a refusal rather than
skipping.** With `EH_SURVEYS_TSA_URL` set, a sealed record is stamped over real
HTTP, the token verifies at its own `genTime`, and — the half that makes the
first half mean anything — **fails** under a wall clock, which is `M30`'s own
proof shape. With it unset, `EhSurveys.Definition.publish/2` refuses a
`:timestamped` definition and the reason names the missing client. Neither is a
skip: no `:skip` tag and no `exclude:` in the studio's `test_helper.exs`, and
the `EXAMPLES` floor is met with the variable **unset**, because that is what CI
runs.

**7. Publication's refusals are caused, not described.** Three, each reachable
from the builder screen: a `:signed` definition declaring no `:blocking`
`signature` question is refused; an edge guard naming a question that does not
exist is refused; and a warning that does **not** block — a terminal reachable
with a `:required` question unanswered — comes back and the definition publishes
anyway. The third is the one to get right. A builder that swallowed that warning
would teach the opposite of what `Kiosk.Form` documents, which is that a form
unable to express a refusal either loses it or lies about it.

**8. The signature is reduced on the way in and never on the way out.** The
stored strokes are the reduced ones; the verification panel redraws them at two
sizes, neither of which is the size they were captured at; and re-reducing a
stored signature is shown to change the digest, which is why it happens once
(`spec/canon-v1.md` §6.7.6).

**9. Nothing new is spent, and both halves are commands.** `ls priv/static/*.js`
is one file and `diff` against `examples/kiosk/priv/static/pad.js` is clean; and
the studio declares no dependency that `examples/kiosk` and `examples/headless`
do not already declare between them. Stated as commands because every other
phrasing of "keep it small" has no failing case — and if the work needs the pad
to differ, that is a criterion that moved and is named under "Decisions taken"
rather than relaxed.

**10. A respondent cannot reach the builder, and an author cannot read a record
back.** The studio is the first example holding both roles in one application,
so it is the first place the split has to be enforced by a screen rather than by
which token a script sends. `Studio.Access`'s last clause refuses, and both
refusals are exercised — the second is the one `examples/headless` records as
the surprising half: the respondent who made the record does not have
`{:read, id}`.

**11. The gate reads the studio, demonstrated rather than asserted.**
`scripts/examples.sh` carries `studio` with its own check floor, `studio` in
`NEEDS_DATABASE`, and `Studio` in the forbidden-namespace alternation — and the
third is shown by making the gate **red** with a package file naming
`Studio.Form`, then reverting. Trap 2 records that same gate reporting "all
green" over a package that called `Kiosk.Form`. A regex nobody has made fail is
a regex nobody has checked.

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

**1. The criteria were written first, and it is provable rather than asserted.**
This section and the eleven above are committed in a commit that touches one
file, at a revision where `examples/studio` does not exist — because the one
discipline a milestone about *showing a reader how to check things* cannot skip
is being checkable itself, and a criterion committed alongside the code it
judges cannot show which came first. A criterion the work then wanted changed is
named here under "Decisions taken", with what it was and why it moved, rather
than quietly rewritten.

**2. The ADR came before the criteria, which reverses `M29`'s order and has a
reason.** `M29` wrote criteria, then gathered evidence. Here the ADR was a
go/no-go on whether the milestone happens at all, and criteria for work that
might be refused are criteria written to be met. ADR 0035 is that record; this
criterion is already discharged, and criteria 2, 3 and 9 are its narrowing —
*a branch earns its place by executing a claim, not by completing a set* — made
checkable.

**3. All gates green, locally and in CI**, and the second half is not a
formality: `mix gates` in every package, then `neutrality.sh`, `core-only.sh`,
`conformance.sh`, `tsa.sh`, `examples.sh`, `guides.sh`, `docs.sh`, `adopt.sh`,
`vector-coverage.py --check` and `adr-index.py --check`; then
`gh run list --branch main --limit 3` and `gh run view <id> --json jobs`. `M29`
was closed reporting every gate green on local runs while `main` was red on four
jobs, and neither review caught it because both read the diff rather than the
repository.

**4. `/code-review` over the milestone's changes, before committing.** Every
finding is either fixed or answered in writing under "Decisions taken". A
finding left neither fixed nor argued with is an open defect and the commit
waits. What the gates cannot see is what a review catches, and this milestone
has more of that surface than most: eleven render branches none of Credo,
Dialyzer or coverage will look at, because ADR 0032 exempts `examples/` from all
three.

**5. The counted claim moves, and the prose no gate reads moves with it.**
`examples` goes from four to five, which turns `README.md` and
`examples/README.md` red until their gated sentences change — and in the same
commit, the eight sentences nothing counts: `README.md`'s three remaining
mentions, `CLAUDE.md`'s and `CONTRIBUTING.md`'s command comments,
`examples/README.md`'s three prose uses, `.github/workflows/ci.yml`'s job
comment and `scripts/examples.sh`'s own header. `docs/adr/` and
`docs/milestones/` keep their "four": a closed record keeps its text, and trap
98 says why.

**6. The two documents ADR 0035 corrected gain their `examples/studio`
pointer.** That record deliberately left them pointing at itself rather than at
a directory that did not exist, and said this commit adds it. Trap 106 is the
general form.

**7. Anything that cost a day becomes a trap**, in the group it belongs to, with
the next free number and the count sentence in `docs/traps.md` updated in the
same commit. Trap 105 applies to any number this milestone cites from code.

**8. `M37` is marked done, `→ current` moves to `M38`**, whose file flips from
`todo` to `in-progress`, and `IMPLEMENTATION.md`'s status table and its
reopened-plan paragraph agree with both.

## Decisions taken

`docs/adr/0035` is this milestone's own record and was written before any of its
code. `M39`, `M40`, `docs/adr/0036` and `docs/adr/0037` are what the work found
and are closed separately, because ADR 0032 says an example does not change
packages.

### The one the reservation missed, and it is a shape rather than an argument

Every reservation since `M21` has missed one argument that mattered. This one
missed something different in kind: **three of its own criteria were unmeetable
or wrong the day they were written**, and none of the three was softened to fit
what got built — each is recorded here with what it was.

That is a limit of the discipline worth stating, because the discipline does not
cover it. Committing criteria first stops them being chosen to fit the result.
It does nothing about a criterion that could never have been met, and `M40` hit
the same thing in the same week. A reservation records the arguments somebody
has already had; it cannot check that the criteria are *possible*.

- **Criterion 8 moved: the studio does not supply the transport.** It said the
  example would post the TSQ itself, because ADR 0030 put the seam at transport
  and `M29` missed where the request bytes go. But `EhSurveys.Tsa.Client.Httpc`
  already exists, handles a stopped `:inets` and checks the content type RFC
  3161 §3.4 names — a worse copy in an example would teach the wrong lesson. The
  claim that was genuinely unexecuted is narrower and still true: the package's
  suite drives that client against a **loopback listener speaking canned
  bytes**, so nothing in this tree had ever posted a TSQ to a real authority and
  verified what came back. That is what `Studio.Timestamps` does.

- **Criterion 9's second half contradicted criterion 6.** It said the studio
  would declare no dependency `examples/kiosk` and `examples/headless` do not
  already declare between them. It declares one: `eh_surveys_tsa`. Criterion 6
  requires a real RFC 3161 round trip, which requires that package, and
  `examples/headless` declined timestamping for a reason it states. The two
  criteria could not both hold. The first half — `ls priv/static/*.js` is one
  file, `diff` against the kiosk's pad clean — holds exactly, and both were
  checked as commands rather than read.

- **Criterion 2 counts types, not clauses.** It said "one render clause per
  type". `boolean` and `consent` share a clause, as they do in
  `examples/kiosk`, because they are the same widget. `test/coverage_test.exs`
  therefore compares the set of type **names** the clauses match against the
  set of files in `packages/eh_surveys/lib/eh_surveys/field_type/`, which is
  the property the criterion was reaching for. Fourteen clauses, fifteen types,
  no fallback.

### What the work found, and what it cost

- **`EhSurveys.Descriptor.Field` carried no `config`**, so `grid` and `scale`
  could not be drawn at all and `ranking` could be drawn wrongly. `M39`,
  ADR 0036. Found in the first hour.

- **No route read a definition back**, though two documents said one did.
  `M40`, ADR 0037. Found the same day.

- **`EhSurveys.Web.Router` reads the raw body**, so a Phoenix host following
  ADR 0019 gets an empty one. `docs/traps.md` 107, and
  `StudioWeb.Endpoint` is the reference implementation `M40`'s criterion 7
  asked for and could not have.

- **`Fill.complete/2` needs a record identifier of its own**, and the screen
  did not mint one. Found by `test/fill_live_test.exs`, not by the demo, which
  had already been fixed — the same defect twice in one example, once in each
  loop, which is an argument for both loops existing.

- **A guard may not split a page.** The catalogue's first shape put
  `first_visit` and both its branch targets in one section, and publication
  refused it by name with the two nodes it reached. Four pages rather than two,
  and the paging is now the graph's shape rather than a tidy grouping.

### What only a browser found, and it was not in this example

Four defects came out of opening the page, and three of them are
`examples/kiosk`'s as much as this one's. That directory has told readers since
`M31` to run `mix phx.server` and click through it, and doing so produces a
page that flickers several hundred times a second and responds to nothing. No
gate saw it, because `scripts/examples.sh` runs `mix demo` and
`Phoenix.LiveViewTest` drives the view without a socket. **The one file CI does
not execute turned out to be the one holding everything together.**

- **`:protect_from_forgery` was missing from the `:browser` pipeline.** No
  session is written without it, so the socket's join cannot be verified,
  LiveView answers `stale`, and the client reloads — for ever, with no error in
  the server log. Fixed here **and in `examples/kiosk`**, which is outside this
  milestone's scope and done deliberately: shipping the fix for one while
  leaving a shipped example knowingly broken is worse than the scope. Trap 108.

- **`StudioWeb.ErrorHTML` and `KioskWeb.ErrorHTML` did not exist**, though
  `config.exs` names them. Every `404` — `/favicon.ico` on each page load — was
  a stack trace. Trap 109.

- **The three screens were not in a `live_session`**, so `<.link navigate>`
  from the fill to the record was an `unauthorized live_redirect`. This one is
  studio's alone; kiosk has a single screen and nothing to navigate to.

- **The builder only worked on an empty database.** It posted version 1 every
  time, so on any database where `catalogue` was already published it answered
  `conflict: published_definition` — the library telling the truth and the
  screen not listening. It now reads the published version through `M40`'s new
  route and builds the next one, which demonstrates the immutability rule
  rather than tripping over it.

The lesson is `docs/adr/0032`'s, one layer further down. That record says an
example is **run, not read**, and built a gate that runs it. What runs is the
demo and the server-side tests; the browser half has never been run by
anything, and three of these four defects lived there from the day `M31`
closed.

### What the reviews changed

`/code-review high` found three, and the first is the one worth reading:

- **`Studio.Attachments.fetch/1` escaped its own directory.** The reference is
  joined onto the upload root, and an `attachment` answer is *any non-empty
  string* — `cast/2` says so and is right to, because the library has no idea
  what a host's references look like. So a respondent posting
  `file://../../../../etc/hosts` to `POST /fills/:id/answers` stores that, and
  anything resolving it reads the file. I ran it: 213 bytes of `/etc/hosts`.

  This is the module the README tells a host to copy and swap for S3, so the
  traversal is the part that would have been copied. The digest is now matched
  against the shape this host mints and anything else is refused before a path
  is built, and the moduledoc says the obligation survives the swap: a key from
  an answer is a key an attacker chose.

- **A refusal check never went through the route it named.** "A respondent's
  context is not what the authoring pipeline puts on the conn" called
  `Studio.Access.authorize/2` and the one HTTP request it made went as the
  **author**. It now asks the respondent's context for both an authoring action
  and a fill — the second is what makes the first a refusal rather than a
  broken context — and the author's `201` is separate.

- **The timestamp refusal could pass for the wrong reason.** `refusal/0`
  discarded the create's status and returned `{:error, _}` for anything that
  was not `200`, so a create that failed for any reason left the publish
  answering `404` and the check passing. It now requires the `201`, requires
  the refusal to be a `422`, and the demo asserts the reason **names the
  timestamp client**. This is the branch CI runs, which is why it is the one
  that must not be able to pass emptily.

CodeRabbit, run afterwards over `39d363b..63fab79`, found one — and writing the
test for it found a second that it had walked past.

- **A refusal partway down a page threw away the moves the page had made.**
  One page is several `EhSurveys.Fill.answer/4` calls, and the reduce in
  `handle_event("page", …)` halted on the first refusal with the refusal alone.
  `moved/2` then assigned errors and left `socket.assigns.descriptor` as the
  one the submit **started** from — so a respondent who filled a name and
  mistyped the wait time was shown the name box empty again, while the store
  held the name. The screen was drawing a fill that was behind the draft.

  The halt now carries the descriptor the accepted fields produced, and
  `moved/2` assigns it before rendering the error. The regression test asserts
  both halves the milestone's own criteria would ask for: the value is in the
  re-rendered box, **and** `Fill.descriptor/2` read fresh agrees — which is what
  makes it a defect rather than a preference about rendering.

- **No reprompt on this screen was ever a reprompt.** `Studio.Channel` answered
  `{:reprompt, "a sentence"}`, and `EhSurveys.Channel`'s `t:normalized/0` is
  `{:reprompt, {template, bindings}}`. The contract check refused all three of
  them, so a respondent typing `thirty-five` met an inspected
  `{:validation, [channel: …]}` term attached to the *fill* where a message
  attached to the *question* was meant, and `moved/2`'s reprompt clause was
  dead code in this example. `examples/kiosk` had the shape right; this one
  never did.

  What is worth recording is why nothing said so. The test named "a reprompt
  writes nothing and asks again" asserted `html =~ "is not a number"`, and that
  passed — because `inspect/1` of the wrapper quotes the sentence inside it.
  The assertion could not distinguish the reprompt it was named for from the
  contract violation it actually got. It now refutes `normalize/2` and
  `:validation` in the rendered page, which is the shape rather than the
  wording, and it fails against the old channel.

  The three templates also stopped interpolating what the respondent typed —
  trap 58, and the reason the two fixes are one commit: the wrong shape was
  reached by building a sentence out of the answer in the first place.
