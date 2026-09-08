# M17 — Store, DraftStore and the conformance suite

Phase: 3 · Estimate: 3d · Status: in-progress · Depends on: M16

## Goal

Offer explicit persistence contracts and an implementation against the host
Repo, with a reusable conformance suite for hosts supplying their own stores.

## Read first

`docs/design.md` §2.1–§2.5; M16's decisions and migration API; current
Definition, Draft, Submission, Integrity and FieldType.Loader modules; ADRs 0010
and 0011; `spec/canon-v1.md` §6 and §10.

## Scope

In: core Store/DraftStore behaviours, optional database adapters, reusable
contract tests and lossless struct reconstruction. Out: permissions and grants
(M18), orchestration/HTTP (M19), retention/erasure wiring (M20), results API (M35).

## Definition of done

- [ ] Define documented success, not-found, conflict and validation outcomes for every operation; test malformed data without undocumented exceptions.
- [ ] Store/load draft and published definitions, including type configuration, option order, entry, edges and host loader support; publishing stores exactly the analyzed content.
- [ ] Round-trip all built-in field types and a host type through normalized rows. Rebuild the graph through the current analyzer and protocol declarations.
- [ ] Store a completed submission and its children, hashes and optional bytes in one transaction; failure at each stage rolls everything back.
- [ ] Define stable submission IDs and retry/idempotency semantics, distinguishing a repeat of the same content from conflicting reuse of an ID.
- [ ] Store/load/update/delete drafts with expiry and explicit concurrent-write conflict semantics. A stale write cannot silently overwrite a newer fill.
- [ ] Preserve sealed records and published versions; corrections write successors without modifying predecessors. Prevent invalid correction chains and double-successor races.
- [ ] Run the same conformance suite against the database adapter and a minimal independent test adapter; core tests never require the optional package.
- [ ] Reconstruct records from normalized rows and verify that re-encoding matches stored bytes and digests at sealed assurance.

## Verify

Run the core gates, Store/DraftStore conformance against each adapter and the
optional PostgreSQL suite, including concurrent writers and transaction rollback.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

None yet. This work order was created at the phase-3 boundary; implementation
has not started.
