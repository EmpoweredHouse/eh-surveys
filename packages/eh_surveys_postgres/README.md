# eh_surveys_postgres

Optional PostgreSQL persistence for `eh_surveys`: the versioned schema, and
`EhSurveys.Postgres.Store`, which implements `EhSurveys.Store` and
`EhSurveys.DraftStore` over it. Requires PostgreSQL 16+ and a host-owned Ecto
Repo. This package has no application callback, starts no Repo or connection
pool, and is not a dependency of the pure core.

## Install

```elixir
[
  {:eh_surveys, "~> 0.1"},
  {:eh_surveys_postgres, "~> 0.1"}
]
```

The core is not optional: this package is an implementation of
`EhSurveys.Store` and `EhSurveys.DraftStore`, and does nothing without the
library that defines them. Neither is published yet — until the first release
both lines are a `path:` to their directory in a clone of this repository.
`ecto_sql`, `postgrex` and a JSON encoder arrive with this package and stay
inside it, which is how the core keeps its zero.

## Host migration

Call it from an Ecto migration:

```elixir
defmodule MyApp.Repo.Migrations.InstallSurveys do
  use Ecto.Migration

  def up, do: EhSurveys.Migration.up(version: 4, prefix: "public")
  def down, do: EhSurveys.Migration.down(version: 0, prefix: "public")
end
```

The schema must already exist. Prefix defaults to `public`; it is a validated
PostgreSQL identifier. All library tables/functions start with `eh_surveys_`, so
host tables named `questions` or `submissions` do not collide. Ecto's migration
prefix and the explicit prefix should agree for per-schema migration tracking.
Keep Ecto's DDL transaction enabled. Targets name the **state**, not a step: 0
is absent, 1 is the initial schema, 2 adds invitations and the
one-response-per-person slot, 3 adds the tombstone table an erasure leaves
behind, and 4 adds the index a page of results is read through. Asking for a
target several versions away applies every step in between, so a fresh database
at `version: 4` runs all four files.
Omitting `:version` means the newest this release knows, which is what an
unpinned request means; a target already reached — or passed — is a no-op rather
than a downgrade. An unknown version fails.

Down to 0 refuses **any populated library table**. Down to 1 refuses if any
invitation is stored or any record occupies a slot: dropping the column that
records which would erase a fact about rows this library may not change. Down
to 2 refuses if any tombstone is stored, for the same reason at one remove —
a tombstone is the only remaining evidence that the record it names ever
existed. Down to 3 refuses nothing, and is the only one that does not: version
4 adds an index, and an index is derived, so dropping one loses a query plan
and no fact about a row. None of them ever drops the host schema or uses
`CASCADE`.

The SQL for an installed version must remain unchanged. `v01.sql` is
byte-identical to the day it shipped, and each later version's changes live in
its own file: version 2's in `v02.sql`, version 3's in `v03.sql` and version
4's in `v04.sql`. Each of those includes the one `ALTER` it needs to the
migration marker, whose own
`CHECK (version = 1)` would otherwise forbid recording that anything else was
ever installed. The marker holds bookkeeping rather than data, so widening it
is not a change to a row anybody may not touch.

## Storing and reading

Every call takes the Repo, the schema and any host field-type loaders. Nothing
is read from the application environment and nothing is started:

```elixir
opts = [repo: MyApp.Repo, prefix: "public", loaders: [MyApp.SurveyTypes]]

{:ok, draft} = EhSurveys.Postgres.Store.put_definition(draft, opts)
{:ok, published, warnings} = EhSurveys.Postgres.Store.publish_definition("intake", 1, opts)

{:ok, record} = EhSurveys.Postgres.Store.put_submission(record, opts)
{:ok, ^record} = EhSurveys.Postgres.Store.fetch_submission(EhSurveys.Submission.id(record), opts)
```

`EhSurveys.Store` documents the four outcomes every call answers with, and the
contract suite in `EhSurveys.Store.Conformance` runs against this adapter and
against an unrelated in-memory one, so what it asserts is the behaviour's
rather than PostgreSQL's.

Three things are worth knowing about this adapter specifically.

**A write is read back.** Each operation reads its own rows inside the same
transaction and rebuilds the struct from them, so what a write returns is what
the next read returns. For a sealed record that read re-encodes the projection
and compares it to the stored bytes, which is where a value the column could
not carry exactly is caught.

**`jsonb` numbers are encoded by this package, not by the driver.** PostgreSQL
parses a `jsonb` number into `numeric` and prints it back without an exponent,
so a decimal answer of `1.0e10` would return as the integer `10000000000` — and
`canon-v1` §3.2 and §3.3 encode those differently. `EhSurveys.Postgres.Json`
writes floats in plain decimal notation and reads `jsonb` columns as `text`, so
neither direction depends on how the host built its Repo.

**One response per person is an index, not a check.** A grant's `one_per`
resolves into `submissions.dedup_key`, and a partial unique index on
`(definition_slug, dedup_key)` is what makes it true when two writers arrive at
once. Per slug rather than per version, because a person answers a form once. A
correction carries no key, since the record it supersedes holds the slot.

**A read is pushed into SQL, and its plans were measured.** `list_submissions/2`,
`list_answers/2` and `tally/2` take one `EhSurveys.Store.Filters` and turn it
into one `WHERE`, so a page and the tally beside it cannot disagree about which
records they are about. Two shapes in there are the way they are because of
what an `EXPLAIN` said over four thousand records rather than because they read
well: the default supersession rule is a `NOT EXISTS` and a literal `NULL`
rather than a `LEFT JOIN` whose selected column defeats the anti-join, and a
resumed answer page states the sargable half of its cursor beside the exact
one. `EhSurveys.Postgres.Store`'s reading section carries both measurements.
Nothing in any of them reads `signed_payload`: the bytes are for proving and
the rows are for reading.

**An invitation is redeemed by a conditional `UPDATE`, in one statement.**
Expiry, revocation and the remaining uses are conditions in the `WHERE` clause
rather than checks before it: two holders of a one-use token both pass a check,
and only one can win an update. A second read afterwards says which of expired,
exhausted or revoked it was, because a host tells a holder three different
things. Only the token's digest is ever stored, and nothing returns a token.

**A stored record names its flow specification at every level.**
`submissions.flow_version` is `NOT NULL`, and a `:plain` record has no
canonical bytes to be self-describing, so the column is the only place its path
can say what produced it. A record with no flow version is refused with a
validation error rather than stored with a null.

## Writing safely

Use a dedicated non-owner application role. The migration owner is a separate
trusted deployment role. The application needs schema USAGE, SELECT/INSERT/
UPDATE/DELETE on the 13 data tables listed in `priv/sql/v01.sql`, and USAGE on
the definitions identity sequence. Do not grant ownership, schema CREATE,
TRUNCATE, trigger management, or access to the version marker/schema_migrations.
There are no blanket grants in the migration. Parent UPDATE permission is needed
for the row locks taken by content triggers. The integration tests additionally
grant TRUNCATE to prove that its trigger still refuses it.

Published definitions and their content reject insertions, updates, deletions
and child reparenting. `publish_definition/3` locks the draft definition
**before** loading and analyzing it and publishes within that transaction. The
database enforces relationships and immutability; it does not implement the
graph analyzer or the canonical encoder a second time.

Row locks are not enough on their own: a definition version that does not exist
yet cannot be locked, so two concurrent first writes would race to `INSERT`.
Every definition write therefore also takes a transaction advisory lock keyed by
schema, slug and version, and every record write one keyed by its id — with a
correction taking its predecessor's too, in sorted order so two corrections
cannot deadlock. Draft writes need none: `update_draft/2` is a conditional
`UPDATE` on `lock_version`, which is one statement.

A submission is assembled with `storage_state = 'building'`, its rows, bytes and
hashes written, and then set to `finalized`, all in **one transaction**. A deferred
constraint refuses a transaction that commits a building record. Sealed
finalization requires bytes and a digest row. Once finalized, sealed records
and their children cannot change or receive new content. Parent locks serialize
writes against finalization; an invisible parent is refused rather than relying
on a foreign key that might wait and later accept a now-sealed parent.

New digest algorithms may append rows to `submission_hashes` over the same
immutable bytes; existing digest rows cannot change. Appending one is not a
store operation yet — it belongs with the algorithm that needs it — and a read
prefers a digest this release can actually compute, so an older release meeting
a newer algorithm reports "cannot be checked" rather than "corrupt". These
database constraints do not prove a digest is correct: the store verifies the
digest against the stored bytes and re-encodes the normalized rows to compare.

Plain records remain mutable but retain their definition and assurance
ownership, and `withdraw_submission/2` is the one write that uses that: it sets
`state` on a `:plain` record and refuses a sealed one, where the correct
withdrawal is a new record. Correction links are stored on successors, with at
most one successor per predecessor; the store refuses a correction naming an
unstored record or one that already has a successor, and the unique index is
the backstop for a concurrent pair. There is no sealed erasure escape hatch,
nor a role setting that disables these guards.

## Representation

- Graph identity is `(definition_id, question_key)`, with ordered edge ordinals;
  an edge has exactly one node target or terminal. Entry and all references stay
  within the definition. Question keys also identify answers across versions.
- Definition validity is nullable days; retention is nullable statutory years.
  Question/option/edge positions are nonnegative and unique in their owner.
  Arbitrary labels/references use `text`; dates use `timestamptz(6)`.
- IDs of fills/drafts remain opaque strings as the current core allows. UUIDs
  can be supplied by a host; the database does not narrow core IDs to UUID syntax.
- Built-in options live only in `question_options`: `choice` for presented
  options/grid columns, `row` for grid row definitions. `options_present`
  distinguishes nil from an empty ordered list. Built-in configs reject their
  duplicated option members, and the store reconstructs a full configuration
  from the two. A host field type may instead keep its options inside
  `questions.config`, which round-trips and needs no library change; declaring
  where they live — `EhSurveys.FieldType.Loader`'s optional `option_keys/1` —
  is what buys the foreign key from a recorded selection to a declared option.
- JSONB exists only in question config, edge guard, answer value, ink strokes
  and transient draft state. Whole definitions/submissions are never blobs.
  `scope` is an exception in kind, not another JSON document: it is opaque
  **host metadata**, stored as a nullable bytea term envelope.
  `EhSurveys.Store.Scope` is the codec: a `ehs1` tag, deterministic Erlang term
  format, and a data-only allow-list on the way in with `:safe` decoding on the
  way out. Scope equality compares the whole envelope; there is no library
  query language for arbitrary host map contents.
- `signed_payload` is opaque bytea. Hashes use separate algorithm/digest rows.
  Typed answer columns are generated for number, boolean and date values; host
  strings are never cast speculatively. Selection rows reference declared options.
- Question text/options for a record are reconstructed from its pinned immutable
  definition and path, and a caller-supplied snapshot that disagrees with that
  definition is rejected; canonical bytes are never a reconstruction shortcut.
- `drafts.lock_version` carries the optimistic-write token; expiry remains a
  column, and `delete_expired_drafts/2` is the sweep a host schedules itself.
  `sections` and `questions.section_position` carry the page grouping M36
  introduced: a section is written and read with the questions it groups, its
  ordinal is the identity a question names, and none of it reaches a record —
  the payload is frozen and a section's title is not one of its members.
  `submission_ink.captured_with` is still null, and for a related reason: it
  describes the equipment, `canon-v1` §6.7 keeps it out of the payload, and the
  record struct has no field for it to be read back into.

Version 2 adds `eh_surveys_invitations` and one nullable column on
`eh_surveys_submissions`. There is no foreign key from an invitation to a
definition: `definition_slug` names a slug rather than a version, and a slug is
not unique in `eh_surveys_definitions`. Its shape is checked instead, with the
same identifier rule the rest of the library uses.

Version 3 adds `eh_surveys_tombstones`: submission id, definition slug and
version, assurance, digest, the submitted, received and erased moments, and the
ground. Nine columns, none of them `jsonb`, no answer content and no foreign
key to `eh_surveys_submissions` — the record it names is gone, which is the
whole point of it. It is written once: its own trigger refuses `UPDATE` and
`DELETE`, and the shared one refuses `TRUNCATE`. ADR 0022 says why the library
writes one only for a `:plain` record, and why the digest column is `nil` in
every tombstone it writes.

Version 4 adds one index, `eh_surveys_submissions_results` on
`(definition_slug, submitted_at, id)`, and no table and no column. It is what
makes a page of a slug's records an ordered index scan that stops at the page
rather than a sort of every record the slug has: `eh_surveys_submissions_lookup`
has the version between the slug and the moment, so it can only be seeked into
when a read names a version. See `EhSurveys.Postgres.Store`'s reading section
for the plans that were measured.

Tables reserved for later milestones: submission timestamps (M30) and optional
answer facts (only if needed by later analytics). No requirements table is
reserved — ADR 0016 retired the obligations model, and no shuffle tables are
planned. Version 1 introduces no speculative columns for any of them.

## Verification

Use a **disposable** PostgreSQL database. Tests create and drop isolated
schemas, a test-only login role for the application-role case, and an empty
default-prefix installation. The database
user needs schema and role creation privileges; the application-role cases
explicitly downgrade privileges inside their transactions.

```sh
export EH_SURVEYS_DATABASE_URL=ecto://postgres:postgres@127.0.0.1:5432/eh_surveys_test
cd packages/eh_surveys_postgres
mix deps.get
MIX_ENV=test mix gates
```

Without that variable, tests use the development-only container on
`127.0.0.1:55436` with the credentials in `test/test_helper.exs`. No existing host
Repo is discovered automatically. `scripts/postgres.sh` requires an explicit
URL, making the database prerequisite visible in CI and automation.

The gates for this package are `format`, `compile --warnings-as-errors`,
`credo --strict`, `test --warnings-as-errors` and `dialyzer`.

The core is a **path dependency**, so its modules live in this package's PLT,
and dialyxir keys that PLT on `mix.lock` — which a path dependency's source
changes do not touch. After changing the core, delete
`priv/plts/*deps-test.plt*` before trusting a dialyzer run here; CI hashes the
core's source into its cache key for the same reason. The suite is the
contract suite plus this adapter's own cases: malformed rows written with
direct SQL, a transaction that fails part-way through, racing writers, prefix
isolation, and the non-owner application role.

For an isolated local database matching the default test URL, from the
repository root:

```sh
docker compose up -d --wait
EH_SURVEYS_DATABASE_URL=ecto://postgres:local_test_only@127.0.0.1:55436/postgres ./scripts/postgres.sh
docker compose down -v
```

The password in `docker-compose.yml` is a disposable test fixture, not a
deployed credential. For PostgreSQL 18, run a second container of your own on
another port and point `EH_SURVEYS_DATABASE_URL` at it — the compose service is
the one CI's matrix does not cover, and giving it a second service would be a
second way to reach one state.
