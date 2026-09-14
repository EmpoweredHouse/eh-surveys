# eh_surveys_web

The optional JSON API for `eh_surveys`: **a `Plug` router the host mounts**, not
a server. It starts no endpoint, no acceptor, no socket and no pool — the same
rule that keeps the `Repo` the host's. `Plug` and a JSON encoder are its
dependencies and they stay inside it, so the core keeps zero and a consumer
whose delivery loop is a chat adapter, a voice line or a `mix` task never
installs this.

There is no framework in the name because there is no framework in the package
(`docs/adr/0019`).

## Install

```elixir
[
  {:eh_surveys, "~> 0.1"},
  {:eh_surveys_web, "~> 0.1"}
]
```

The core is not optional: every route here is one call into it. Neither is
published yet — until the first release both lines are a `path:` to their
directory in a clone of this repository. `plug` and a JSON encoder arrive with
this package and stay inside it.

## Mounting it

```elixir
forward "/surveys",
  to: EhSurveys.Web.Router,
  init_opts: [
    store: MyApp.Surveys.Store,
    draft_store: MyApp.Surveys.Store,
    channel: "web",
    mint_id: &MyApp.ids/0,
    ttl: {:hours, 4},
    repo: MyApp.Repo,
    prefix: "public",
    loaders: [MyApp.SurveyTypes]
  ]
```

A plain `Plug.Router` application mounts it the same way. Every option is
checked when the router is mounted rather than when a request arrives, so a
misconfiguration is a boot failure naming what is missing —
`EhSurveys.Web.Options` says what each one is and why none of them has a
default. Anything the router does not recognise is passed to the store
untouched, which is how `:repo`, `:prefix` and `:loaders` travel.

**`:mint_id` is required because the library mints no identifiers**, and a
client-supplied one would be worse than none: with `EhSurveys.Access.Public`
the draft's identifier is the only thing between one respondent and another's
half-finished answers, so it has to be unguessable and the host is the only
party that knows what it uses.

## Authentication is in front of it, and it never learns who is calling

Authorisation reaches `EhSurveys.Access.authorize/2` with the `Plug.Conn` as its
`context`, which the library never inspects. So this package carries no notion
of identity, no session and no token, and a host puts its own authentication in
front of the router and changes it later without touching anything here. A host
with an actor already in `conn.assigns` supplies `:context` and reaches for it:

```elixir
init_opts: [context: fn conn -> conn.assigns.current_actor end, ...]
```

With no `EhSurveys.Access` implementation configured, every route answers `403`.

## The routes

| Method | Path | Action asked |
|---|---|---|
| `POST` | `/definitions` | `{:create_definition, slug}` |
| `PATCH` | `/definitions/:slug/:version` | `{:edit_definition, slug}` |
| `POST` | `/definitions/:slug/:version/publish` | `{:publish_definition, slug}` |
| `DELETE` | `/definitions/:slug/:version` | `{:edit_definition, slug}` |
| `POST` | `/definitions/:slug/fills` | `{:open_draft, slug}` |
| `GET` | `/fills/:id` | `{:continue_draft, id}` |
| `POST` | `/fills/:id/answers` | `{:continue_draft, id}` |
| `POST` | `/fills/:id/outcomes` | `{:continue_draft, id}` |
| `POST` | `/fills/:id/signatures` | `{:continue_draft, id}` |
| `POST` | `/fills/:id/complete` | `{:complete, id}` |
| `POST` | `/submissions/:id/corrections` | `{:correct, id}` |
| `GET` | `/definitions/:slug/submissions` | `{:read, slug}` |
| `GET` | `/definitions/:slug/answers` | `{:read, slug}` |
| `GET` | `/definitions/:slug/tally` | `{:read, slug}` |
| `GET` | `/submissions/:id` | `{:read, id}` |
| `GET` | `/submissions/:id/evidence` | `{:export_evidence, id}` |

`EhSurveys.Web.Router` documents the request and response shapes, and
`EhSurveys.Web.Query` the filters a read accepts.

**Editing a published version creates the next one.** A published version is
immutable, so a `PATCH` naming one derives the next version as a draft, applies
the changes and stores that — and the version in the answer is the one that was
written, not the one that was asked for.

**A completion answers with the record's identity and its digest, not with its
answers.** Reading them is `{:read, id}`, a different authority from
`{:complete, id}`, and `GET /submissions/:id` is where it is asked.

**The four reads are `EhSurveys.Results` and add nothing to it.** A superseded
record is excluded by default and every body says which it is; the grant's
scope is the read's scope, so there is **no `scope` parameter** and no client
can widen a read by editing a URL, and a record outside the scope is a `404`
rather than a `403`. A page carries no label, because a label belongs to a
definition version; `GET /submissions/:id` carries the record's own pinned
snapshot, which is the text that respondent actually saw. A query parameter
this router does not know is a `422`, because an ignored filter widens a read.

**The evidence export is not a fifth read.** `GET /submissions/:id/evidence`
is one call to `EhSurveys.Evidence.export/2` and asks `{:export_evidence, id}`
— not `{:read, id}`, and not both, so that no host has to grant a collection
read in order to permit one export. It is the widest yes in the vocabulary: the
answers, the pinned question text, the signature strokes and the canonical
bytes, base64 encoded, with a documented layout saying which members the digest
covers. A reader hashes the bytes and compares them to the digest, which is
`canon-v1` §8.1 and needs nothing from this library. The grant's scope applies
exactly as it does to a read, and a `:plain` record exports with no bytes and a
`"seal"` of `"not_sealed"` rather than a failure.

Erasure has no route, deliberately (ADR 0023), and neither does
`Results.stream/3`: an export is a loop a host runs, and ADR 0019 requires the
routes to add no capability rather than to carry every one.

## Error mapping

| Outcome | Status | Body |
|---|---|---|
| authorisation refused | `403` | `{"error": "forbidden"}` |
| not stored | `404` | `{"error": "not_found"}` |
| a store conflict | `409` | `{"error": "conflict", "reason": "stale"}` |
| the request is not acceptable | `422` | `{"error": "validation", "errors": [...]}` |
| the answer was not an answer | `422` | `{"error": "reprompt", "errors": [...]}` |
| a body that is not JSON | `400` | `{"error": "malformed_body"}` |
| a body over 1 MB | `413` | `{"error": "body_too_large"}` |
| no such route | `404` | `{"error": "no_route"}` |

A refusal says only that it was refused. The reason `EhSurveys.Access` carries
is the *host's* own term and may be a struct, a changeset or an internal
explanation nobody meant a client to read; a host that wants to tell a client
why has the reason and its own error handler.

A reprompt shares its status with a validation error and is told apart by
`"error"`, because they are the same HTTP situation and two different
application ones: a reprompt means ask the respondent again, a validation error
means fix the request.

**An error message is a template and is not interpolated.** `"is above %{max}"`
goes out with `{"max": 120}` beside it, because the library's convention is
that messages are never pre-formatted so a host translates them in its own
domain — and that convention would be worth nothing if this package rendered
them into English on the way out.

## It adds no capability the Elixir API lacks

Every route is one call to `EhSurveys.Authoring`, `EhSurveys.Fill` or
`EhSurveys.Results` and nothing else. That is not modesty: it is the only thing
keeping two surfaces over one domain from drifting apart, and
`test/parity_test.exs` checks it by running the same fill through both and
comparing the records — the path, the answers, the questions, the canonical
bytes and the digest — and then running the same **read** through both and
comparing the page, the answers, the counts and the record.

A host authoring over JSON can only name a **classification** its own code
already mentions: `kind` becomes an atom through `String.to_existing_atom/1`,
never `String.to_atom/1`, because an unbounded atom table is a way to bring a
node down. That is a real limit and it is the safe direction of one.

## Verification

```sh
cd packages/eh_surveys_web
mix deps.get
MIX_ENV=test mix gates
```

The gates are `format`, `compile --warnings-as-errors`, `credo --strict`,
`test --warnings-as-errors` and `dialyzer`. No database is needed: the suite
runs against the core's in-memory store, which is compiled into this package's
test build rather than copied into it — a copy would be a third implementation
to keep in step, and the point of testing this router is that it runs the same
domain the core's own tests run.

The core is a **path dependency**, so its modules live in this package's PLT,
and dialyxir keys that PLT on `mix.lock` — which a path dependency's source
changes do not touch. After changing the core, delete
`priv/plts/*deps-test.plt*` before trusting a dialyzer run here; CI hashes the
core's source into its cache key for the same reason. A gate that reports a
false failure is worth no more than one that reports a false pass.
