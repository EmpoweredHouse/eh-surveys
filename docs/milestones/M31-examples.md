# M31 — The four examples, wired into CI

Phase: 8 · Estimate: 5d · Status: in-progress · Depends on: M19, M21, M22, M26,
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

## Definition of done

To be written when the work starts. Whatever else it contains: an example is
**run**, not read, and the one thing this milestone must not produce is four
directories of code that compiles.
