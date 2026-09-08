# eh_surveys_postgres

Optional PostgreSQL migrations for `eh_surveys`. Requires PostgreSQL 16+ and a
host-owned Ecto Repo. This package has no application callback, starts no Repo
or connection pool, and is not a dependency of the pure core. Store operations
arrive in M17; this milestone provides the schema and database guarantees.

## Host migration

Add this package alongside the core, then call it from an Ecto migration:

```elixir
defmodule MyApp.Repo.Migrations.InstallSurveys do
  use Ecto.Migration

  def up, do: EhSurveys.Migration.up(version: 1, prefix: "public")
  def down, do: EhSurveys.Migration.down(version: 0, prefix: "public")
end
```

The schema must already exist. Prefix defaults to `public`; it is a validated
PostgreSQL identifier. All library tables/functions start with `eh_surveys_`, so
host tables named `questions` or `submissions` do not collide. Ecto's migration
prefix and the explicit prefix should agree for per-schema migration tracking.
Keep Ecto's DDL transaction enabled. Targets are 1 (installed) and 0 (absent);
repeating a target is harmless, an unknown version fails, and down refuses **any
populated library table**. It never drops the host schema or uses `CASCADE`.
The SQL for an installed version must remain unchanged; future releases add
version files and dispatcher steps.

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
and child reparenting. For publication, M17 must lock the draft definition
**before** loading/analyzing it and publish within that transaction. The database
enforces relationships and immutability; it does not implement the graph
analyzer or the canonical encoder a second time.

A submission is assembled with `storage_state = 'building'`, its rows, bytes and
hashes written, and then set to `finalized`, all in **one transaction**. A deferred
constraint refuses a transaction that commits a building record. Sealed
finalization requires bytes and a digest row. Once finalized, sealed records
and their children cannot change or receive new content. Parent locks serialize
writes against finalization; an invisible parent is refused rather than relying
on a foreign key that might wait and later accept a now-sealed parent.

New digest algorithms may append rows to `submission_hashes` over the same
immutable bytes; existing digest rows cannot change. The later Store must verify
the digest/bytes relationship and ensure normalized data encodes to those bytes.
These database constraints do not prove a digest is correct. Plain records remain
mutable but retain their definition and assurance ownership. Correction links
are stored on successors, with at most one successor per predecessor; M17 owns
semantic chain validation and idempotency. There is no sealed erasure escape
hatch, nor a role setting that disables these guards.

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
  duplicated option members; M17 reconstructs field configuration from both.
- JSONB exists only in question config, edge guard, answer value, ink strokes
  and transient draft state. Whole definitions/submissions are never blobs.
  `scope` is an exception in kind, not another JSON document: it is opaque
  **host metadata**, stored as a nullable bytea term envelope. M17 must encode a
  deterministic version-tagged ETF map and decode only safe data terms. Scope
  equality compares the whole envelope; there is no library query language for
  arbitrary host map contents. No scope codec is implemented in M16.
- `signed_payload` is opaque bytea. Hashes use separate algorithm/digest rows.
  Typed answer columns are generated for number, boolean and date values; host
  strings are never cast speculatively. Selection rows reference declared options.
- Question text/options for a record are reconstructed from its pinned immutable
  definition and path. M17 must reject caller-supplied snapshots that disagree
  with that definition; canonical bytes are never a reconstruction shortcut.
- `drafts.lock_version` supports M17 optimistic writes; expiry remains a column.
  `sections` is ready for authoring; it is presentation, not a graph node.

Tables reserved for later milestones: requirements (M27), tombstones (M20, after
resolving the erasure invariant), submission timestamps (M30) and optional
answer facts (only if needed by later analytics). M16 introduces no speculative
columns for those future contracts. Tombstones already have a pure struct:
submission ID, definition slug/version, assurance, digest, submitted/received/
erased timestamps and ground; their future schema needs no answer content or
JSONB. Invitation persistence belongs to M18. No shuffle tables are planned.

## Verification

Use a **disposable** PostgreSQL database. Tests create/drop isolated schemas,
test-only non-login roles, and an empty default-prefix installation. The database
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

For an isolated local database matching the default test URL:

```sh
docker run --detach --rm --name eh-surveys-m16-postgres \
  -e POSTGRES_PASSWORD=local_m16_only -p 127.0.0.1:55436:5432 postgres:16
EH_SURVEYS_DATABASE_URL=ecto://postgres:local_m16_only@127.0.0.1:55436/postgres ./scripts/postgres.sh
docker stop eh-surveys-m16-postgres
```

The password above is a disposable test fixture, not a deployed credential.
For PostgreSQL 18, use image `postgres:18` and a different container name/port.
