# 0012 — Lock record owners before mutation

Date: 2026-09-08 · Status: accepted · Concerns `M16`

## Context

The design table sketch predates the pure Definition, Draft and Submission
structs. It omits the entry node and terminal target, assumes UUID fill IDs
where the core accepts opaque strings, duplicates built-in options in config,
and leaves scope as a map without a permitted JSONB location.

Row immutability needs more than an UPDATE/DELETE check. A child can be moved
to a mutable parent, inserted after a record is sealed, or written concurrently
with publication. TRUNCATE bypasses row triggers. Sealed rows and their children
must still be assembled in the same transaction as their canonical bytes.

## Decision

`eh_surveys_postgres` is an optional sibling package with Ecto SQL/Postgrex/Jason
runtime dependencies; none enter the core. It starts no Repo or application
supervisor. `EhSurveys.Migration.up(version: 1, prefix: "public")` and
`down(version: 0, prefix: "public")` run inside a host Ecto migration transaction.
Names are prefixed `eh_surveys_` and identifiers are validated before SQL is
queued. The existing host schema is never created or dropped implicitly.

Version 1 is an immutable SQL resource once published. A schema-local marker and
transaction advisory lock serialize up/down, including repeated targets. Empty
down takes exclusive table locks and refuses every nonempty data table, not only
sealed ones. No CASCADE or data deletion is part of migration rollback. Future
versions must be additive for sealed data, with no backfills of sealed rows.

Definitions start as drafts; publication is an UPDATE. Definition content
triggers lock both old and new owners and refuse every mutation involving a
published owner. M17 must acquire that parent lock before loading/analyzing the
draft, keeping analysis and publication in the same transaction.

Submissions have an internal `building`/`finalized` storage state. The writer
inserts normalized data and bytes/hashes before finalizing; a deferred constraint
rejects commit with any building record, and sealed finalization requires bytes
and at least one hash. This internal state is not part of the core or payload.
Finalized sealed parents and children reject UPDATE, DELETE and content INSERT,
including parent reassignment. New digest algorithms may append hash rows over
the same bytes; existing hash rows stay immutable. M17 verifies digest correctness
and canonical agreement rather than delegating those algorithms to SQL.

Child triggers lock old and new parents in ID order and refuse an invisible or
missing parent. This last check is essential: with only an FK, an INSERT can
wait for an uncommitted parent and then succeed after that parent commits sealed.
Tests exercise that race and a writer waiting on a publication lock. Separate
statement triggers refuse TRUNCATE. A non-owner application role is tested with
DML (and deliberately TRUNCATE) grants; ownership/DDL/trigger-management remain
trusted deployment capabilities and cannot be constrained by ordinary triggers.
There is no strict-mode role manipulation or erasure bypass in this migration.

## Representation decisions

- Definitions use identity bigint IDs. Questions use `(definition_id, key)`;
  section/option/edge order is explicit and unique. Composite FKs keep entry,
  node targets, dependency references, answer types and recorded edge ordinals
  in their definition. Terminals are explicit text targets, exclusive with nodes.
- Fill/draft IDs are text, preserving the core's opaque string contract; callers
  may use UUIDs. Submitted/received/published/draft timestamps use timestamptz(6)
  to preserve the core instant before canonical millisecond truncation.
- Validity days and retention years are nullable positive columns, with nil
  retaining the core's absent semantics. State and correction metadata are columns;
  a unique successor reference is a prerequisite for M17 chain semantics.
- Options are normalized rows: `choice` for options/grid columns and `row` for
  grid row definitions. Built-in configs cannot duplicate options/rows/columns;
  M17 reconstructs the full config. `options_present` preserves nil versus empty.
- Scope remains opaque host metadata, outside canonical content. Nullable bytea
  stores a deterministic, version-tagged ETF map; M17 owns the safe data-only
  codec and whole-map equality filters. The library does not interpret its keys
  or serialize survey structure into this column. This is intentionally distinct
  from JSONB, whose five approved locations remain exactly five.
- Canonical bytes are bytea; algorithm/digest/computed-at are separate hash rows.
  Typed answer projections are generated without casting arbitrary host values.
  Selection projections reference declared options; grid values remain in the
  permitted heterogeneous answer JSONB rather than inventing a grid query model.
- A stored record's question presentation is reconstructed from its immutable
  pinned definition and path. M17 must reject mismatching supplied snapshots;
  signed_payload is never used to reconstruct a record.

## Table coverage and deferred contracts

Version 1 provides definitions, sections, questions, question_options, flow_edges,
flow_edge_deps, submissions, submission_hashes, answers, answer_selections,
submission_path, submission_ink and drafts, plus the migration marker.

Requirements are reserved for M27; invitation tables for M18; timestamp evidence
for M30; derived answer_facts only if later analytics needs them. Tombstones are
reserved for M20 because its erasure policy first needs to reconcile design §2.6
with the sealed-row invariant. Their pure shape is already known: optional
submission ID/digest/received time, definition slug/version, assurance, submitted
and erased times, and ground. No erased content or extra JSONB is needed. These
reservations account for every table in the original sketch without freezing
future behaviour prematurely. No shuffle fields or tables exist.

## Validation and limits

The database protects ownership, referential structure and immutability. The
existing core remains responsible for graph analysis, field validation, outcomes,
path completeness and canonical bytes. M17 must combine them transactionally;
M16 does not expose Store operations or claim every arbitrary SQL row is a valid
survey record. The two core specs and all frozen vectors remain unchanged.

The migration follows [Ecto's transactional execution model](https://hexdocs.pm/ecto_sql/Ecto.Migration.html#executing-and-flushing).
Concurrent parent protection uses [PostgreSQL row locks](https://www.postgresql.org/docs/16/explicit-locking.html#LOCKING-ROWS)
and accounts for [trigger visibility](https://www.postgresql.org/docs/16/trigger-datachanges.html).
