# M16 — Migrations and the table set

Phase: 3 · Estimate: 3d · Status: in-progress · Depends on: M15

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

- [ ] Choose and document the optional package boundary and migration API; the library never starts a Repo or connection pool.
- [ ] Reconcile the design table sketch with current structs before writing the first migration: entry node, node versus terminal edge targets, edge ordinal, timestamps, scope, and tombstone shape must have explicit representations.
- [ ] Normalize definitions, questions/options, edges/dependencies and submissions/answers/path/ink/hashes. Account for every table in design §2.2, explicitly recording any table reserved for a later milestone. No shuffle tables or fields.
- [ ] Keep JSONB confined to the five permitted locations. Resolve the design’s map-shaped scope and field configuration/option ownership without a sixth JSONB escape hatch; record any design correction in an ADR.
- [ ] Enforce same-definition edge/entry references, unique question keys and stable edge/option positions. Test invalid direct SQL writes, not only changesets.
- [ ] Protect published definition content and sealed submission children against updates/deletes, including reassignment of a child to a different parent. Test with the intended non-owner application role.
- [ ] Provide a digest relation from version one and atomic storage prerequisites for rows and optional canonical bytes. Do not reconstruct records from signed_payload.
- [ ] Test fresh migration, supported upgrade/down behavior, non-default prefix and schema isolation on PostgreSQL. A downgrade must not silently destroy sealed records; define refusal semantics.
- [ ] Add the database integration CI job while preserving core-only. Document the exact commands and database prerequisites.

## Verify

Run the core closing gates and the new optional package's format, compile,
tests and database integration checks. Exercise actual PostgreSQL constraints
and triggers with independent SQL, including the application role.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

None yet. This work order was created at the phase-3 boundary; implementation
has not started.
