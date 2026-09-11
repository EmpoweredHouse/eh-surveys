# headless — the JSON API, over a socket

A host with no frontend at all. Every step is an HTTP request to a port this
example is listening on, answered by `EhSurveys.Web.Router` mounted inside the
example's own endpoint, backed by `EhSurveys.Postgres.Store` against a real
database.

```bash
mix demo
```

You need PostgreSQL. It reads `EH_SURVEYS_DATABASE_URL` and otherwise expects
`ecto://postgres:local_test_only@127.0.0.1:55436/postgres`, which is the
optional package's own test default:

```bash
docker compose up -d
```

That is the repository's one database, from the repository root. If you started
it for `CONTRIBUTING.md` or for another example, it is already running and this
does nothing.

The example installs its schema into `eh_surveys_example`, dropping it first, so
running it twice is the same as running it once. A host does not do that: a
sealed row is never updated, deleted or backfilled, and a host migrates forward.

## What it shows

**A router, not a server.** `eh_surveys_web` starts no acceptor, no socket and
no pool, so the endpoint, the Bandit acceptor and the Repo are all in
`Headless.Application` and `Headless.Endpoint`, where you can see them and
change them. A Phoenix host writes the same `forward` in its own router.

**The conn is the context, and the library never looks inside it.**
`Headless.Access` is the only file in the example that knows a bearer token
exists. It is a module, a `@behaviour` and a `case`, and its last clause refuses
everything — so an action added to `EhSurveys.Access` in a later release is
refused here on the day it is added rather than the day somebody remembers this
file.

**Four parties, four different yeses.**

| token | may |
|---|---|
| `author` | create, edit and publish a definition |
| `respondent` | open, continue and complete a fill — and **not** read one back |
| `clerk_north` | read and export the north branch |
| `clerk_south` | the same, for the south branch |
| anything else | nothing |

**A record outside the grant's scope is `404`, not `403`.** The south clerk asks
for a north record by its exact id and is told it is not there, because "it
exists, but not for you" discloses that it exists.

**A misspelt filter is `422`.** `?limitt=5` is refused rather than ignored: a
parameter silently dropped would widen a read without anybody noticing.

**A tally counts outcomes, and `unpresented` is what makes it honest.** One
respondent was never asked how long they waited, which is a different fact from
waiting zero minutes and from declining to say.

**The export is not a fifth read.** `GET /submissions/:id/evidence` asks
`{:export_evidence, id}` and nothing else — the widest yes in the vocabulary,
and the respondent who made the record does not have it.

## What it does not do

**No timestamp authority.** `:timestamped` needs one, and an example that
reached for it would put either a network call or a frozen token corpus into a
directory that is allowed to be deleted. The runnable proof lives where the
cryptography does: `packages/eh_surveys_tsa`'s suite, and `spikes/m29-rfc-3161`.
A host wiring one sets `:timestamp_client` in `config/config.exs` beside
`:access`, and `EhSurveys.Definition.publish/2` refuses a `:timestamped`
definition until it has.

No signature, no supervised device — `examples/kiosk`.

## Files

    config/config.exs         where :access is configured, which is the fail-closed switch
    lib/headless/access.ex    the host's authorisation: a module, a behaviour and a case
    lib/headless/application.ex  what the host starts, which is everything the library does not
    lib/headless/endpoint.ex  the mount
    lib/headless/ids.ex       identifiers, and why the library mints none
    lib/headless/schema.ex    the host migration
    lib/headless/form.ex      the definition, as the JSON a client posts
    lib/headless/client.ex    :httpc, because these are real requests
    lib/headless.ex           the run
