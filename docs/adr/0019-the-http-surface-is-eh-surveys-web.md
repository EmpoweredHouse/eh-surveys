# 0019 — The HTTP surface is `eh_surveys_web`, and it is a router, not a server

Date: 2026-09-09 · Status: accepted · Corrects one consequence of ADR 0018
· Concerns `M19` and `M35`

## Context

`M19`'s eighth criterion requires the HTTP and JSON dependencies to live in an
optional package: the core has zero runtime dependencies at every assurance
level, and a JSON API cannot be written without at least a router and an
encoder. `M35` then adds the read routes to that same surface.

No name was left for it. ADR 0002 reserved `eh_surveys_phoenix`, and ADR 0018's
consequences called that name dead alongside `eh_surveys_render` and
`eh_surveys_oban`, on the grounds that ADR 0016 retired the work rather than the
name. True of the other two, and **false of this one**: ADR 0016 retired `M25`,
the reference LiveView components, while the JSON API is `M19` and was never in
question. The two were only ever going to share a package by accident of
framework, and one sentence treated them as one thing.

## The decision

The HTTP surface is **`eh_surveys_web`**: an optional package on `Plug`, mounted
by the host with `forward`.

Not `eh_surveys_phoenix`. A framework in the name promises that framework and
its version matrix, and the package needs neither — Phoenix mounts a `Plug`
router, and so does a plain `Plug.Router` application. The name should describe
what exists, which is the rule ADR 0018 was written on.

`Plug` and a JSON encoder are its dependencies and they stay inside it. The core
keeps zero, `core-only.sh` keeps proving it, and a consumer whose delivery loop
is a chat adapter, a voice line or a `mix` task never installs it.

**Availability, checked 2026-09-09.** `hex.pm/api/packages/eh_surveys_web`
returns 404. `plug` returns 200 from the same endpoint, so the check is a real
one and not an endpoint that has moved. The name is free.

## A router, not a server

The library starts nothing: no endpoint, no acceptor, no socket, no pool — the
same rule that keeps the `Repo` the host's (§5). What `eh_surveys_web` ships is
a router the host mounts inside its own endpoint, so the host keeps its TLS, its
logging, its rate limiting and its error tracker, and keeps them configured in
one place rather than two.

This does not contradict §4's "transport stays out entirely. No behaviour, no
adapter, no socket." What that paragraph rejects is a transport *behaviour* — a
plugin surface through which every future capability would then have to be
expressed (ADR 0005). A concrete router in an optional package is the opposite
of that: one implementation, in one place, which a host can ignore or replace
with thirty lines of its own.

`Plug.Conn` reaches authorization the way any host term does — as the `context`
of `Access.authorize/2`, which the library never inspects, with a test asserting
the suite passes with a term it has no clause for. So the package carries no
notion of who is calling, which is precisely what lets a host put its own
authentication in front of the router and change it later without touching this.

The routes add no capability the Elixir API lacks. That is not a modesty either:
it is the only thing that keeps two surfaces over one domain from drifting
apart, and it is checked by testing the same scenario through both (§2.7).

## Consequences

ADR 0018's consequence sentence is corrected here. `eh_surveys_render` and
`eh_surveys_oban` are dead names; `eh_surveys_phoenix` is a name not used,
because the surface it would have carried is called something else;
`eh_surveys_sign` stays dead for 0018's own reason, which was that it would hold
nothing. ADR 0002's availability check stands as history.

`M19`'s eighth criterion names the package. `M35` adds routes to it rather than
standing up a second one, which is what keeps `GET /definitions/:slug/tally`
from diverging from `Results.tally/3`.

Three optional packages: `eh_surveys_postgres`, which exists; `eh_surveys_web`,
which `M19` creates; and `eh_surveys_tsa`, which waits on `M29`'s verdict. None
is required to use the library, and only the last one costs money.
