# M16 — Migrations and the table set

Phase: 3 · Estimate: 3d · Status: done · Depends on: M15

## Goal

Establish the optional PostgreSQL persistence package and a versioned schema
that can represent the existing pure structs without storing whole definitions
or submissions as JSON. Do not change the core's zero-runtime-dependency rule.

## Read first

`docs/design.md` §2.1–§2.5, `docs/adr/0006-the-library-is-elixir-the-spec-is-language-neutral.md`,
ADRs 0010 and 0011, and `spec/canon-v1.md` §6 and §10. Read the current Definition,
Question, Draft, Submission and Erasure.Tombstone structs before choosing columns.

## Scope

In: the optional persistence package, host-supplied Repo, versioned migrations,
configurable PostgreSQL prefix, normalized tables/constraints/indexes and database
immutability enforcement. Out: Store operations (M17), authorization (M18),
Runner/API (M19), erasure execution (M20), signers and renderers.

## Definition of done

- [x] Choose and document the optional package boundary and migration API; the library never starts a Repo or connection pool.
- [x] Reconcile the design table sketch with current structs before writing the first migration: entry node, node versus terminal edge targets, edge ordinal, timestamps, scope, and tombstone shape must have explicit representations.
- [x] Normalize definitions, questions/options, edges/dependencies and submissions/answers/path/ink/hashes. Account for every table in design §2.2, explicitly recording any table reserved for a later milestone. No shuffle tables or fields.
- [x] Keep JSONB confined to the five permitted locations. Resolve the design’s map-shaped scope and field configuration/option ownership without a sixth JSONB escape hatch; record any design correction in an ADR.
- [x] Enforce same-definition edge/entry references, unique question keys and stable edge/option positions. Test invalid direct SQL writes, not only changesets.
- [x] Protect published definition content and sealed submission children against updates/deletes, including reassignment of a child to a different parent. Test with the intended non-owner application role.
- [x] Provide a digest relation from version one and atomic storage prerequisites for rows and optional canonical bytes. Do not reconstruct records from signed_payload.
- [x] Test fresh migration, supported upgrade/down behavior, non-default prefix and schema isolation on PostgreSQL. A downgrade must not silently destroy sealed records; define refusal semantics.
- [x] Add the database integration CI job while preserving core-only. Document the exact commands and database prerequisites.
- [x] Complete CodeRabbit review and resolve every finding before closure.

## Verify

Run the core closing gates and the new optional package's format, compile,
tests and database integration checks. Exercise actual PostgreSQL constraints
and triggers with independent SQL, including the application role.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

- ADR 0012 reconciles the old table sketch with current pure structs and updates
  design.md. The optional `eh_surveys_postgres` package owns versioned SQL,
  dependencies and migrations; the host owns its Repo, schema and transaction.
- `up(version: 1)` installs; `down(version: 0)` removes only empty tables. Both
  serialize by prefix; down locks the tables and refuses any data. Existing host
  objects survive. No schema or table is dropped with CASCADE by library code.
- Composite question/edge identities keep all graph and recorded-path references
  in their definition. Entry and terminal targets are explicit. Opaque fill IDs
  remain text; validity/retention and timestamps follow the existing structs.
- Definition and sealed submission guards lock both old/new parents, prevent
  insertion/reassignment as well as update/delete, and block TRUNCATE. A missing
  or invisible parent fails closed: otherwise an FK could wait for a transaction
  and then admit a late child after sealed finalization. A regression proves it.
- Internal submission building/finalized state enforces atomic assembly through
  deferred constraints. Sealed bytes and a digest are required at finalization;
  new algorithm hashes may append, while all existing sealed content is immutable.
  Store-side canonical/digest agreement and domain validation belong to M17.
- Built-in option data has one owner in normalized option rows. Scope is opaque
  host metadata in a nullable, version-tagged deterministic ETF bytea envelope;
  M17 must implement safe data-only encoding/decoding. This does not serialize
  definition/response structure or create a sixth JSONB location.
- All original table names are accounted for: 13 data tables ship now; requirements
  (M27), invitations (M18), tombstones (M20), timestamp evidence (M30), and optional
  derived answer facts stay with their owning contracts. Tombstones need no JSONB;
  the erasure contradiction remains an explicit M20 prerequisite. No shuffle.
- PostgreSQL constraints, projections, privileges, prefix isolation, transaction
  rollback and concurrent writers are tested using direct SQL, including an
  actual non-owner application role. CI adds PostgreSQL 16/18 without changing
  the core-only job. Test containers contain no host data.
- CodeRabbit reviewed all 15 changed/new implementation, SQL, test, CI and
  documentation files. Its one minor finding concerned stale README corpus
  counts and persistence status; corrected to 86 total / 56 canon / 30 flow
  and distinguished available migrations from M17 Store operations. The same
  documentation pass corrected the package name and graph-analysis status.

## Verification

PostgreSQL 16 and 18 integration: 17 tests each, all green; core: 593 tests, 154 doctests, 4 properties, 99.7% coverage, clean
Dialyzer, zero runtime dependencies, and 56 canon + 30 flow vectors all green.
Scheme-only neutrality, vector coverage freshness and diff whitespace checks pass.

Commands: `MIX_ENV=test mix gates` in both packages, `scripts/core-only.sh`,
`scripts/conformance.sh`, `python3 scripts/vector-coverage.py --check`,
`NEUTRALITY_NAMES_UNCHECKED=1 scripts/neutrality.sh`, and the PostgreSQL 18 suite
with its isolated database URL. CI covers PostgreSQL 16/Elixir 1.16/OTP 26 and
PostgreSQL 18/Elixir 1.18/OTP 27; local runs use Elixir 1.18.4/OTP 28. CI itself
has not been run remotely.

CodeRabbit completed successfully after explicit M16 disclosure authorization: one
minor documentation finding, fixed and checked against the corpus and milestone
status. No code or SQL findings. The review correction changes documentation only;
the implementation tested above is unchanged.
