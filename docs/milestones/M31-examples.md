# M31 — The four examples, wired into CI

Phase: 8 · Estimate: 5d · Status: done · Depends on: M19, M21, M22, M26,
M30, and M35 and M36

> This file is a **reservation**, not a work order, and it is written the way
> `M21`'s, `M22`'s, `M26`'s, `M29`'s and `M30`'s were: the constraints that are
> already settled are recorded, so that the work order written when the work
> starts inherits them rather than rediscovering them. Whoever starts `M31`
> writes the rest, and `CLAUDE.md`'s rule applies — if these reads are not
> enough to begin, fixing this file is the first task.
>
> This one is unusually *constrained* rather than unusually well supplied, and
> the difference matters. `M31` is where four retired milestones went, and each
> was retired with an argument about what the library must not own. So the risk
> here is the opposite of `M30`'s: not that the reservation reads like a design,
> but that an example quietly becomes the thing ADR 0016 refused to ship — a
> component library with a compatibility promise, wearing a directory name.
>
> The pattern's own limit still holds: a reservation records the arguments
> somebody has already had, not a survey of the ones still waiting. `M22`,
> `M26`, `M29` and `M30` each missed one. Expect one here too.
>
> Everything from "What the milestone builds" down was written when the work
> began; everything above it is the reservation, unchanged.
>
> **The one it missed is the same shape as `M30`'s**, which is what makes it
> worth naming twice. This file records "nothing in `packages/` may depend on
> `examples/`" under what is already settled, and treats it as settled because
> somebody argued it — while **nothing in the repository enforces it**. It is
> the invariant `M31` is most likely to break and the only one of `CLAUDE.md`'s
> that no gate reads. `M30`'s miss was a publication gate resting on a contract
> that did not exist; this one is an invariant resting on everybody remembering
> it.
>
> A second, smaller one: the reservation reads as though `examples/` were an
> addition. It is a **repair**. `examples/README.md` already says all four exist
> and are executed in CI, `README.md` and `docs/design.md` §6 both say a
> LiveView reference implementation lives here, and every one of those sentences
> has been false since it was written. Three documents are wrong until this
> milestone lands, which changes what "done" means: not that four directories
> appeared, but that four claims stopped being false.

## Goal

Four runnable examples, each starting in one command and **executed in CI**, so
that the claims the README makes about how this library is used are claims
somebody can run. `examples/README.md` names them: `plain/`, `branching/`,
`kiosk/`, `headless/`.

## Read first

ADR 0016 in full — it is this milestone's brief, because four of the things
`M31` contains are things it retired and each retirement carries the reason.
Then ADR 0006 (the medium test, and why the signature pad moved here), ADR 0005
(delivery is a loop around pure functions, not a plugin surface) and ADR 0019
(the router is one `Plug` the host mounts). `docs/design.md` §4 and §4.1 for
the frontend contract — *"no markup, no CSS classes, no framework
assumptions"* — §5 for what writing a loop looks like, and §6's non-goals,
which name what an example may contain and a package may not. `README.md`'s
"What is not here, deliberately", since an example that contradicts it makes
that section wrong rather than itself right.

Then the surfaces the examples exercise: `EhSurveys.Runner`,
`EhSurveys.Fill`, `EhSurveys.Descriptor`, `EhSurveys.Channel`,
`EhSurveys.Web.Router`, `EhSurveys.Results`, `EhSurveys.Evidence` and — for
the one that needs it — `EhSurveys.Tsa`.

## What is already settled, and is not to be reopened

**An example is copied, not depended on.** `docs/design.md` §6 and ADR 0016:
the LiveView reference implementation lives here precisely so that it carries
no version matrix and no compatibility promise. Nothing under `examples/` is
published to hex, nothing in `packages/` may depend on it, and an example is
allowed to be deleted.

**The kiosk example owns the session, and the signature pad.** ADR 0016 retired
`M28` — a `GenServer` under a `DynamicSupervisor`, registered by device — into
this milestone, and ADR 0006 retired `M06`'s signature pad and RDP reduction
here before that. Both are *delivery*, and delivery is the host's loop. What
the library keeps is the pure half: a draft is a row with `expires_at`, its
activity refresh landed in `M10`, and `EhSurveys.Ink` is the geometry.

**The markup is an example's, and the projection is data.** ADR 0016 retired
`M23` on the grounds that handing out the projection as data satisfies the
self-sufficiency claim while markup would contradict §4's own sentence. So an
example may render HTML; `EhSurveys.Evidence.Bundle` still may not.

**The library starts nothing, and an example may start whatever it likes.**
That is the whole point of the boundary. An example that starts a supervisor, a
repo, an endpoint and a timer is an example demonstrating what a host does.

**No PDF.** ADR 0016 retired `M24` outright, and the reason was not that it
belonged in an example: it needs a runtime outside the BEAM. An example that
shells out to a browser puts that runtime in CI.

**CI runs them.** `examples/README.md` says "executed in CI", and an example
nobody runs is documentation that has already drifted. What "executed" means —
a smoke run, an assertion on output, a full suite — is `M31`'s to decide, and
the deciding constraint is that a green build has to mean the example works.

## The decisions this milestone must not make by accident

**Whether the examples share a fixture library.** Four examples that each build
their own definition are four places to get a definition wrong; one shared
`examples/support` is a fifth package that nothing gates. Both readings are
defensible and the choice decides whether an example can be read on its own,
which is most of what an example is for.

**Whether the kiosk example is the offline story.** ADR 0006 retired `M07`'s
offline queue as a host concern, and a kiosk is exactly the medium that wants
one. An example that implements a durable queue is an example teaching
something the library deliberately does not provide — which may be right, and
must be a decision rather than a drift.

**Whether any example stamps.** `M30` shipped `:timestamped`, and an example
that demonstrates it either needs a timestamp authority in CI, a committed
fixture and `EhSurveys.Tsa.accept/3`, or a stub client. The first puts a network
dependency in the build; the third teaches nothing. This is the decision most
likely to be made by whoever writes the example first.

## What the milestone builds, and where each piece lives

Four examples, and each one is a **loop**. That is the organising idea and it is
not a presentation choice: `README.md` claims that "adding a medium — a web
page, a supervised device, a chat application, a voice line — is writing a loop
rather than implementing a plugin interface", and four loops around the same
pure functions is what turns that sentence into something a reader can run. An
example that is a set of components rather than a loop has already become the
thing ADR 0016 refused.

They are ordered by what a reader has to install, and the gradient is itself the
teaching: the first two need nothing at all.

**`examples/plain/` — the smallest loop, and the zero-dependency claim made
physical.** A Mix project whose only dependency is a path to the core. It
authors a linear three-question form in code, publishes it twice — once at
`:plain` and once at `:sealed` — fills both through `EhSurveys.Runner`, and
shows what the second rung buys: canonical bytes, a tagged digest and
`EhSurveys.Submission.verify/1` over the stored bytes. No store, no database, no
process, no supervision tree. It ends by rendering the sealed record to HTML
from `EhSurveys.Evidence.of/1`'s projection and nothing else — the renderer
ADR 0016 said "is about twenty lines in an example", which has been an assertion
since the day `M23` was retired and becomes a file here.

**`examples/branching/` — the graph, and the four things about it that surprise
people.** Also core-only, also no store. Ordered edges and a guard that reads a
sibling's answer; a guard over an unanswered question evaluating to `unknown`
and therefore taking neither branch (`flow-v1` §5.1.3, which `M13` names as the
likeliest way to get this wrong); a respondent revising a branching answer, the
route recomputing with no cursor to invalidate, and the abandoned answer staying
in the draft and being pruned from the record; and a page built by
`EhSurveys.Section` where both questions may be answered in either order while
the path still records traversal order. It then publishes version 2 with one
question's label changed, asks `EhSurveys.Delta.between/2` which answers may be
reused, and seeds the survivors into a new fill.

**`examples/headless/` — the JSON API, over real HTTP.** `EhSurveys.Web.Router`
forwarded from a bare `Plug.Router` inside a Bandit endpoint the example starts
in its own supervision tree, with `EhSurveys.Postgres.Store` behind it and the
host's own migration calling `EhSurveys.Migration.up/1`. The whole run is HTTP
requests to a loopback port: create a definition, publish it, open a fill,
answer, complete, read the four reads back, export the evidence bundle. It
carries a host `Access` adapter that reads a bearer token off the `Plug.Conn`,
which is the demonstration that `context` is `term()` and the library never
looks inside it — and it shows the two answers a reader assumes rather than
checks: a record outside the grant's scope is `404` and not `403`, and a
misspelt filter is `422` and not silently ignored.

**`examples/kiosk/` — the supervised device, which is three retirements in one
directory.** A `Registry` and a `DynamicSupervisor`, one session `GenServer` per
`device_ref` with an idle timeout (`M28`); an `EhSurveys.Channel` implementation
declaring what the medium can present and that it can capture handwriting; a
signature pad whose strokes arrive as normalised coordinates and are reduced
once, before the digest, with `EhSurveys.Ink.simplify/2` (`M06`); and a
`Phoenix.LiveView` screen that renders from `EhSurveys.Descriptor` and from
nothing else (`M25`). It fills a `:signed` definition, so it also shows the two
things `:signed` needs at once — `subject_ref` on the grant and `signer_role` at
completion. `EhSurveys.Postgres.Store` is behind it, because the claim the
example exists to make requires a durable draft.

**`scripts/examples.sh`** — the gate. **`.github/workflows/ci.yml`** gains a
twelfth job. **`examples/README.md`** stops being a stub. **`docs/adr/0032`**
records what an example is, because four Mix projects with hex dependencies
inside a repository whose central claim is that it has none will be asked about,
and because the answer is what stops the next one from growing a compatibility
promise.

## How an example is run, and what "executed in CI" means

The reservation left this open and named the deciding constraint: a green build
has to mean the example works. Three readings were available — a smoke run, an
assertion on output, a full suite — and the trouble with all three is the same.
A suite proves the code a suite calls. A smoke run proves a process started. An
assertion on stdout proves a string was printed. None of them proves that **the
command the document tells a stranger to type does what the document says**,
which is the only claim an example makes.

So:

**One command, and it is `mix demo`.** From the example's own directory, and
defined as an alias in the example's own `mix.exs`, so that a reader who copies
the directory into their own repository keeps it.

**The demo checks its own claims.** Every step that teaches something asserts
it — the next question is `guardian`; the sealed record's bytes re-digest to the
stored digest; the resumed session is at the question the killed one was at — and
a failed check raises, so the command exits non-zero. The demo is not a
narration with a test file beside it; it is the proof, and the test file covers
the branches the demo does not walk.

**The demo says how many checks it made, and the gate reads the number.** Each
run's last line is `ok — <n> checks`, and `scripts/examples.sh` requires both
that the line is present and that `<n>` is at least a floor named in the script.
This is `M29`'s trap 57 and `M30`'s trap 79 in a third costume: a conditional
assertion that quietly stopped comparing anything is indistinguishable from a
passing one unless something counts. The floors live in the gate rather than in
the example, so lowering one is a diff in a script whose only job is to be
unfoolable.

**The gate runs the reader's command, not a proxy for it.** `examples.sh`
executes `mix demo` — the literal string `examples/README.md` prints — followed
by `mix test`, `mix format --check-formatted` and `mix compile
--warnings-as-errors`.

**Credo, Dialyzer and coverage are not gates on an example, and that is a
decision.** Coverage is meaningless where the demo *is* the exercise. Dialyzer
would want a PLT per example — four more caches keyed on the core's sources
(traps 1, 67 and 70) — to type-check code that no other code calls; the
contracts it would protect are the packages', and the packages already have it.
Credo enforces the conventions of a codebase somebody maintains, and an example
is read once, by a stranger, in one pass. What is *not* negotiable is
`--warnings-as-errors`: an example that compiles with a warning is an example
teaching the warning.

## What the milestone must show

Nine claims, and each is asserted by a demo or by an example's own test rather
than stated in a moduledoc.

1. **A fill needs nothing installed.** `examples/plain/` and
   `examples/branching/` declare exactly one dependency each — a path to
   `eh_surveys` — and run with no database, no server, no process and no
   supervision tree.

2. **The bottom of the ladder is a real difference, not a label.** The same
   content, published at `:plain` and at `:sealed`, produces one record with no
   bytes and one whose stored bytes re-digest to the stored digest, and
   `verify/1` is run on it.

3. **A record renders from itself.** HTML built from `EhSurveys.Evidence`'s
   projection alone, carrying the pinned text the respondent saw, in about
   twenty lines and with no markup from the library. ADR 0016's estimate is
   either right or it is corrected here, in writing.

4. **An unknown guard takes neither branch**, and a revised branching answer
   reroutes with nothing invalidated — with the abandoned answer present in the
   draft and absent from the completed record's path.

5. **A delta carries one answer and refuses another**, for the reason ADR 0029
   gives, across a version bump the example publishes itself.

6. **The JSON API is exercised over a socket.** Real requests to a loopback
   port, against `EhSurveys.Postgres.Store`, including the `404`-not-`403` and
   the `422` on an unknown filter.

7. **The kiosk session is memory and the draft is a row.** The demo kills the
   session process and re-attaches the same `device_ref`; the fill resumes at
   the same question with the same answers. This is `M28`'s retirement stated as
   a test rather than as an argument, and it is this milestone's proof proper.

8. **The LiveView reference renders from the descriptor.** A
   `Phoenix.LiveViewTest` run drives the screen headlessly: it answers a
   question, submits ink, and completes — with no browser, no bundler and no
   asset pipeline anywhere in the build.

9. **No package depends on an example**, and a script says so rather than a
   sentence in `CLAUDE.md`.

## The decisions the reservation reserved, taken here

Argued in "Decisions taken" and, where they are decisions about the repository
rather than about an example, in ADR 0032.

**The examples do not share a fixture library.** Each builds its own definition,
in its own file, in full.

**The kiosk example is not the offline story.** No durable queue, no replay, no
outbox.

**No example stamps.** `:timestamped` is demonstrated where it already is —
`eh_surveys_tsa`'s suite and `spikes/m29-rfc-3161/` — and the examples that
could reach for it say where instead.

## Scope

**In**: four Mix projects under `examples/`, each with a `mix demo` and a test
file; `scripts/examples.sh`; a twelfth CI job with a PostgreSQL service;
`examples/README.md` written properly; ADR 0032; the corrections to
`README.md` and `docs/design.md` that the three reserved decisions require, if
they require any; `IMPLEMENTATION.md`; and `M32`'s file as a reservation.

**Out**: anything published to hex from `examples/` — no `package:` key, and the
gate checks. Any change to `packages/`, unless an example finds a defect, in
which case the defect is fixed in the package with the finding recorded here.
Any change to `spec/canon-v1.md`, `spec/flow-v1.md` or `spec/vectors/`. A
browser, a bundler, `npm`, `esbuild` or any asset pipeline: LiveView and Phoenix
ship prebuilt JavaScript in `priv/static`, three `<script>` tags reach it, and a
build step that downloads a binary is the runtime outside the BEAM that ADR 0016
retired `M24` to avoid. A timestamp authority, a stub timestamp client, or a
committed token fixture. A durable offline queue. A shared `examples/support`
package. A fifth example, however obviously a chat or voice loop would fit —
`examples/README.md` names four, and the way this repository has grown a
milestone is by absorbing one more obviously-right thing at a time.

## Definition of done

An example is **run**, not read, and the one thing this milestone must not
produce is four directories of code that compiles.

1. **The criteria were written first, and it is provable rather than
   asserted.** Everything from "What the milestone builds" to here is committed
   **before any of this milestone's code exists**, in its own commit. Criteria
   3, 7 and 8 could otherwise be chosen to fit whatever the examples turned out
   to do — an HTML renderer is twenty lines or it is ninety, and only one of
   those numbers is in ADR 0016. A criterion the work then wanted changed is
   named under "Decisions taken", with what it was and why it moved.

2. **All four examples exist, and `mix demo` is the command.** Named in
   `examples/README.md`, defined in each `mix.exs`, and executed by
   `scripts/examples.sh` as the literal command a reader is told to type.

3. **Every demo counts its checks and the gate reads the count.** `ok — <n>
   checks` on the last line, floors in the script, and the floors are confirmed
   to bite by lowering a demo's check count and watching the gate go red.

4. **Criterion 7 is one test that fails the other way too.** The kiosk fill
   resumes after its session is killed *because* the draft is a row, and a run
   with the draft held only in the process loses it — asserted, not narrated,
   because a resume that would have worked anyway proves nothing about where the
   draft lives.

5. **The LiveView reference is executed headlessly**, and the one part of it CI
   does not execute — the pad's JavaScript, which needs a browser — is named in
   the example's README as unexecuted rather than left to look tested.

6. **`packages/` depends on nothing under `examples/`, and a gate reads it.**
   Not `mix.exs` alone: an example's module namespace appearing anywhere under
   `packages/` fails too, and the check is confirmed to bite by adding a
   dependency and watching it fail. No `package:` key in any example's
   `mix.exs`.

7. **The core stays at zero runtime dependencies and the conformance corpus
   stays green.** `core-only.sh`, `conformance.sh`, `tsa.sh` and
   `vector-coverage.py --check` are unaffected by anything in `examples/` — and
   `neutrality.sh` covers the new tree, which it does by walking `git ls-files`
   and therefore needs no change, confirmed rather than assumed.

8. **All gates green in all four packages, both PostgreSQL versions, and every
   script — locally *and* in CI.** `gh run list --branch main` and `gh run view
   --json jobs`. If `neutrality` is still red because the `NEUTRALITY_DENYLIST`
   secret is empty, that is written into "Verification" rather than omitted: the
   gate is working as designed, the fix is the secret, and it is never the
   script. No `TODO`/`FIXME` in shipped code and no public function without
   documentation — in the examples too, which is where the temptation to leave
   one is highest.

9. **`/code-review high` and CodeRabbit both answered in writing.** Every
   finding fixed or argued with under "Decisions taken". Two milestones running,
   CodeRabbit's best finding has been about an overstated *claim* rather than
   about code, and this milestone is almost entirely claims: `examples/README.md`
   and four example READMEs are documents asserting that something runs.

10. **ADR 0032 exists and takes the decision the reservation's risk names.**
    What an example is, what it may cost, what may depend on it, and that it may
    be deleted — so that the next person adding one has to argue against a
    record rather than against a directory name.

11. **`M31` is marked done, `→ current` moves to `M32`**, whose file is written
    as a reservation, and `IMPLEMENTATION.md`'s status table agrees.

## Decisions taken

ADR 0032 records the one that is about the repository rather than about an
example. The rest are here, with what the reviews changed.

### The three the reservation reserved

**The examples do not share a fixture library.** Each of the four builds its own
definition, in its own file, in full. The reservation put both readings fairly —
four places to get a definition wrong against a fifth package nothing gates —
and the tie-break is what an example is *for*: it is read once, by a stranger,
who should not have to open a second directory to find out what the form is.
A shared `examples/support` would also be the first thing under `examples/` that
something else depends on, which is the shape ADR 0032 exists to refuse. The
duplication is real and is paid down by each demo checking its own claims: four
definitions that are all exercised are cheaper than one that is imported.

**The kiosk example is not the offline story.** No durable queue, no replay, no
outbox. ADR 0006 retired `M07`'s offline queue as a host concern and a kiosk is
exactly the medium that wants one, so this had to be decided rather than
drifted into. What the example shows instead is the thing that makes an offline
queue less necessary and is genuinely the library's: the draft is a row, the
session is memory, and killing the session mid-fill costs the respondent
nothing. An example that implemented a queue would teach a reader that the
library expects one.

**No example stamps.** `:timestamped` needs a timestamp authority, and the
reservation named the three ways an example could reach for one: a real
authority puts a network call in the build; a committed token needs a pinned
clock, a local CA and a frozen fixture corpus living inside the one directory
this repository says may be deleted; a stub teaches how to write a stub. None of
those is worth what it costs, and the rung's runnable proof already exists
somewhere better — `eh_surveys_tsa`'s suite reads a token back out of PostgreSQL
and verifies it at its own `genTime`, and `spikes/m29-rfc-3161` is kept runnable
for exactly this reason. `examples/headless` says where instead, in the place a
reader looks for it.

The cost is real and is recorded rather than argued away: a reader who wants to
see how a host wires `:timestamp_client` finds a sentence, not a file. If `M32`
finds itself writing the same three lines twice, ADR 0031 §5 says what that is
evidence for.

### The ones the reservation did not name

**What "executed in CI" means, decided before any code.** Three readings were
available and all three prove the wrong thing: a suite proves the code a suite
calls, a smoke run proves a process started, an assertion on stdout proves a
string was printed. So the command is `mix demo`, the demo checks its own claims
and exits non-zero when one does not hold, and `scripts/examples.sh` runs the
literal string each README tells a reader to type.

**The demo counts its checks and the gate reads the count.** `ok - <n> checks`
on the last line, with the floors in the script. This is `M29`'s trap 57 and
`M30`'s trap 79 in a third costume: a check that quietly stopped comparing
anything is indistinguishable from a passing one unless something counts. All
four floors were confirmed to bite by raising one and watching the gate go red.

**The marker line is ASCII, and the criterion moved.** The Definition of done
above says `ok — <n> checks`, with an em-dash. `LANG` unset makes Erlang's IO
escape anything outside latin1, so `IO.puts` printed `ok \x{2014} 13 checks` on
a developer's machine and `ok — 13 checks` on a runner — a gate whose grep
depends on the reader's locale. The marker is `ok - <n> checks`, every example
prints ASCII only, and each example's suite has a test asserting it. This is the
one criterion the work wanted changed, and it is named here rather than quietly
rewritten.

**Credo, Dialyzer and coverage are not gates on an example.** Argued in ADR 0032
and in "How an example is run" above. `mix format --check-formatted` and `mix
compile --warnings-as-errors` are, because an example that compiles with a
warning is an example teaching the warning.

**`examples/plain` carries the HTML renderer, and ADR 0016's estimate holds.**
"About twenty lines in an example" had been an assertion nobody could check
since `M23` was retired. It is twenty-four lines, `test/plain_test.exs` counts
them against a ceiling of twenty-eight, and `README.md` says "about twenty" and
points at the test rather than repeating a number no gate pins.

**`examples/kiosk` needs a database and `examples/plain` needs nothing, and the
gradient is the teaching.** Two of the four need PostgreSQL. That is not a
compromise: a host has a database, and an example that hand-rolled an in-memory
store would spend three hundred lines teaching a reader to hand-roll an
in-memory store. The first two examples need nothing at all, which is the
zero-dependency claim made physical, and they are first for that reason.

### The defect an example found, which is the first thing an example has been for

`EhSurveys.Web.Router`'s own documentation showed a host mounting it with
`Plug.Router`'s `forward/2`, and said a plain `Plug.Router` application mounts it
the same way. It does not: `forward/2` calls the target's `init/1` at **compile
time** and stores the result in a module attribute, and
`EhSurveys.Web.Options.validate!/1` put an anonymous function in it for
`:context`. The documented four-line mount raised at compile time, with a
message about `@plug_forward_opts` rather than about an option.

Ninety-five tests missed it because every one of them mounts the way a test
mounts — `Router.call(conn, Router.init(opts))` — which never touches the
compile-time path a host uses. The fix is one capture: `&Function.identity/1`
is the same function and is escapable. `packages/eh_surveys_web/test/mount_test.exs`
is a compile-time assertion before it is a test, confirmed to bite by putting
the anonymous function back.

This is the only change to `packages/` in the milestone, and it is the evidence
that "the suite proves the router; only a host proves the mount" is a real
distinction rather than a slogan.

### What `/code-review high` and CodeRabbit changed

**`/code-review high` found five, and the two that mattered were gates that did
not bite.** `KioskWeb.FillLive` called `String.to_existing_atom/1` on a value the
client sends, which **raises** rather than refusing — a stale page kept open
across a deploy would have killed the view mid-fill. It is three mapped strings
and a refusal now, with two tests, and the statement clause gained the error
line it was missing (which is how the first of those tests failed at first).
`scripts/examples.sh` enumerated with `git ls-files`, so a package file naming
an example passed as long as it had not been committed — which is exactly the
moment the gate exists for; confirmed by writing that file and watching it
report all green. Three smaller ones: a comment claiming the session's idle
timeout was shortened for the demo when it is five minutes and the demo never
touches it; a check asserting the registry's contents by equality against
process-global state; and a README pinning the renderer at twenty-four lines
while the test allows twenty-eight.

**And CI found the one neither review could.** Both reviews read a diff; only
the repository knows what a fresh clone looks like. `scripts/examples.sh`
matched `path: *"` against every `mix.exs`, which also matches
**`plt_local_path: "priv/plts"`** — the key is a suffix of it — and then
resolved each match with `cd`, so a path that does not exist was
indistinguishable from one outside the tree. `priv/plts` exists the moment
dialyzer has run once and does not exist on a fresh clone, so the gate passed
locally and failed on the runner, having spent its entire life checking the
dialyzer's PLT directory rather than a dependency. The rule is now exact — a
path dependency is `../<name>` and `packages/<name>/mix.exs` is there — and it
needs nothing to exist in order to be checked. Confirmed by moving every
`priv/plts` aside and running it. This is trap 66 happening inside a gate whose
whole job is to be unfoolable, which is why criterion 8 requires CI and not a
local run.

**CodeRabbit found eight, seven were real and one was arithmetic.** The two that
matter are in `priv/static/pad.js`, the one file CI does not execute, which is
the only place a reviewer could have found them: `setPointerCapture` keeps
delivering `pointermove` after a finger leaves the canvas, so a signature drawn
off the edge produced a coordinate outside `0..1` and `canon-v1` §6.7.1 refuses
the **whole** capture — a respondent told their signature is invalid because
they signed too near the border. It clamps now. And the hook registered a
`resize` listener on `window` and never removed it, leaking one per screen on a
device that is never reloaded; it has a `destroyed/0`.

Both examples interpolated a caller-supplied schema name into DDL without
checking it. Nobody passes a hostile prefix to an example, which is precisely
why it was worth fixing: `EhSurveys.Migration` validates the `:prefix` it is
given, and an example that skipped the check teaches the habit rather than the
rule. A test asserted `html =~ "No pressure…" or html =~ "no pressure"`, which
passes on either half. Two documentation claims were wrong in the way this
project keeps finding them wrong — the kiosk router's moduledoc promised a
health-check route it does not have, and `branching`'s said the delta carries
one answer when it carries two — and one doc reference named `version_two/0` for
a function of arity one.

The eighth is refused in writing: it said `Branching.run/0` returns 22 checks so
a floor of 23 cannot hold. The demo prints `ok - 23 checks` and the test passes.
Nothing changed.

## Verification

Local, on `15ef463`:

- **the four examples**, run by `scripts/examples.sh` the way a reader runs
  them: `plain` 13 checks and 10 tests, `branching` 23 checks and 10 tests,
  `headless` 26 checks and 14 tests, `kiosk` 26 checks and 28 tests. Every demo
  is the literal `mix demo` its README prints, and every one of them exits
  non-zero when a check does not hold.
- **all four examples green against PostgreSQL 16 and 18.** CI runs them on 16;
  18 was run by hand, because the examples are the first thing in this
  repository whose CI job is single-version.
- **the layering gate bites**, confirmed six ways: a path dependency on an
  example in a package's `mix.exs`, one naming a sibling that is not there, a
  package source naming an example's module (tracked *and* untracked), a
  `package:` key under `examples/`, and a floor raised above what a demo makes.
  It was also run with every `priv/plts` moved aside, which is what a fresh
  clone looks like and is what CI caught the gate on.
- core: 321 doctests, 4 properties, 1484 tests, Dialyzer clean, credo clean,
  zero runtime dependencies.
- `eh_surveys_web`: 8 doctests and **98** tests — three more than `M30`'s 95,
  all of them `mount_test.exs`. Dialyzer clean.
- `eh_surveys_postgres`: 3 doctests and 177 tests on PostgreSQL 16 **and** 18.
- `eh_surveys_tsa`: 182 tests, offline, no hex dependency.
- `core-only.sh`, `conformance.sh`, `tsa.sh`, `web.sh`, `postgres.sh`,
  `vector-coverage.py --check` and scheme-only `neutrality.sh`: green.
- no `TODO` or `FIXME` in shipped code; every public function documented, in the
  examples too.

In CI: **eleven of twelve jobs green, and `neutrality` red.** It is red for the
reason it has been red since the job was written, and it is not a defect in this
milestone or in the script: the `NEUTRALITY_DENYLIST` secret in the repository
is empty, and the gate fails rather than passing on the identifier-scheme check
alone — `CLAUDE.md`'s "a gate protecting a public repository does not pass by
default". The fix is `gh secret set NEUTRALITY_DENYLIST`, and it is nothing in
this tree. Recorded here rather than omitted, because `M29` was closed reporting
every gate green while `main` was red on four jobs.

**The proof proper.** `M29` verified a token at its own `genTime` and refused it
by a wall clock; `M30` read one back out of PostgreSQL. This milestone's bar is
different in kind and was written down before the code: **the example runs, and
the command that runs it is the command the document tells a stranger to type.**
`scripts/examples.sh` executes that string, reads the count of checks the demo
made against a floor kept outside the demo, and then runs the suite. The
sharpest single assertion under it is `examples/kiosk`: the session is killed
mid-fill, the same device attaches again, and the respondent is at the question
they were at — with the counterfactual beside it in `test/kiosk_test.exs`, where
the same fill driven through `EhSurveys.Runner` in memory leaves no row for
anything to come back to. A resume that would have worked anyway is not evidence
about where the draft lives.
