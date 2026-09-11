# 0037 — A definition can be read back, and the read asks to edit

Date: 2026-09-11 · Status: accepted · Records the two routes that read a
definition and which action they ask · Concerns `M40`, and `M37` for where it
was found

## Context

`EhSurveys.Web.Json.question/1` has carried this since the definition surface
existed:

> The round trip is the point: what a `POST` sent and what a `GET` of the same
> definition would return are the same document, so a builder can edit what it
> was given.

`EhSurveys.Authoring.Params`' moduledoc promises the same thing in its own
words. **There was no such `GET`.** `EhSurveys.Web.Router` defined sixteen
routes: create, amend, publish and delete a definition; five under `/fills`; a
correction; three reads of the *answers* given to a definition; and two under
`/submissions`. Not one of them answered with a definition.

So the JSON API could create a form, change it, publish it and delete it, and
could read every answer anybody gave it — but could not show you the form. A
host building an authoring UI over this API had to reach past it into
`EhSurveys.Store`, which is the thing ADR 0019 exists to make unnecessary and
the thing `packages/eh_surveys_web`'s own parity suite forbids a route from
doing.

**Why nothing caught it.** Every test that wants a definition is holding one:
it builds the body, posts it, and asserts against what it built. Reading one
back is what a **builder** does, and there was no builder. This is ADR 0032's
closing paragraph a fourth time — *the suite proves the router; only a host
proves the mount* — and the second instance inside `M37`'s first day, after
`M39`.

## Decision

**Two routes**, both answering `EhSurveys.Web.Json.definition/1` unchanged,
because the round-trip claim is about *the same document*:

- `GET /definitions/:slug/:version` — one version, draft or published. What a
  builder editing version 3 asks for.
- `GET /definitions/:slug` — the **published** version, and `404` when the only
  versions are drafts.

Behind them, `EhSurveys.Authoring.fetch_definition/3` and
`fetch_published_definition/2`, so the Elixir API gains exactly what the router
gained and ADR 0019 stays true in the direction nobody checks.

### Both ask `{:edit_definition, slug}`, and no eleventh action exists

This was the decision `M40` reserved, and the evidence that settled it was two
functions above the new ones: **`Authoring.delete_definition/3` asks
`{:edit_definition, slug}`.** Removing a draft — destructive, irreversible for
that version — is already spelled "may change this form". A read is strictly
less than a removal, and giving it its own action while delete has none would
be the vocabulary disagreeing with itself about what it is for.

The `/definitions` family is the **authoring** surface. Its authority is "may
change this form", and `{:publish_definition, slug}` is separate for the reason
`delete_definition/3`'s own documentation gives: publishing is a different
thing from editing. Reading is not.

**What this costs, stated rather than waved past:** a caller granted the right
to read a definition is granted the right to change it. That is a real
widening, and it is safe here for a reason that did not exist a week ago — a
client that merely *renders* a form does not need this route at all. It opens a
fill and reads `EhSurveys.Descriptor`, which since `M39` carries each field
type's own `config`, so a renderer has everything it needs without ever naming
a definition. **The cheap authorisation is safe because ADR 0036 made the
descriptor sufficient.** Before that it would not have been, and a reader
finding this record should know the two decisions are joined.

**What an eleventh action would have cost.** Precision, in exchange for: a line
in `EhSurveys.Access`, a counted claim moving from ten to eleven in
`scripts/docs-check.py`'s fixed set and in `docs/traps.md`, and — the real
price — **every host's `case` gaining a clause it does not have**. Authorization
fails closed, so on the day a host upgrades, every definition read is refused
until somebody writes that clause. ADR 0023 paid exactly that price once, for
`{:erase, id}`, and argued it was worth it because erasure is a thing a host
must decide about deliberately. Reading a form you may already delete is not.

### Order of declaration is part of the decision

`Plug.Router` matches in declaration order, so `GET /definitions/:slug/:version`
is declared **after** `/definitions/:slug/submissions`, `/answers` and `/tally`.
Declared before them it would answer `/definitions/intake/tally` with a `422`
about `"tally"` not being a positive integer. There is a test that asks for all
three, because the failure is silent in the sense that matters: it looks like a
validation bug in a route that is working perfectly.

## What this does not decide

**Whether a rendering client should have a read of its own.** It needs none
today. If a host later wants "may read forms, may not write them" as a distinct
grant, that is the eleventh action and this record is where the cost is written
down, not an argument that it must never happen.

**Anything about the payload, the schema or `spec/`.** A read writes nothing.

## A second finding, recorded as a trap rather than a route

`EhSurveys.Web.Router` reads request bodies **raw**, with
`Plug.Conn.read_body/2`, and a body can be read once. A generated Phoenix
endpoint runs `Plug.Parsers` above its router, so a Phoenix host that follows
ADR 0019 —

> A Phoenix host writes the same `forward` in its own router and nothing else
> changes.

— hands this router an empty body and gets a `422` naming every required member
of a request that carried all of them. `examples/headless` never meets it,
because a bare `Plug.Router` has no parsers; `examples/studio` met it in its
first minute.

ADR 0019 keeps its text: a closed record says what was decided when, and the
sentence is true about the `forward` and incomplete about the endpoint around
it. What this milestone owes is that the next host finds it in a document
rather than in a confusing status code, so it is `docs/traps.md` 107 and a
section in the router's own documentation, where somebody mounting it is
already reading.

## Consequences

`parity_test.exs`'s list of functions the router may call gains two names, in
the same commit as the routes — that assertion is the only thing keeping the
two surfaces from drifting, and it failed the moment the routes were added,
which is what it is for.

The `EhSurveys.Access` action count does **not** move. It stays ten, and
`scripts/docs-check.py`'s counted claim, `docs/traps.md`'s number and every
host's `case` are all untouched. That is the decision's main practical
consequence and the reason it was worth arguing rather than assuming.

`M37` resumes with its criteria unchanged for the second time. Two library
milestones have now come out of one example in a day, neither of them anything
`M37` was allowed to fix itself, and both of them the thing ADR 0035 accepted
the example in order to find. The honest reading is not that the API is now
complete — it is that a surface is only as checked as the widest client anybody
has written, and until this week the widest client of the authoring API was a
test that already knew the answer.
