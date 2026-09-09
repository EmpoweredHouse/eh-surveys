# M20 — Verify, orphans and erasure wiring

Phase: 3 · Estimate: 2d · Status: in-progress · Depends on: M19

## Goal

Expose stored-record verification and orphan reporting, and resolve the
persistence policy for erasure without silently weakening immutable storage.

## Read first

`docs/design.md` §2.3, §2.5 and §2.6; `CLAUDE.md` sealed-row invariant;
current Integrity, Erasure, Erasure.Tombstone and Policy; M16–M19 decisions;
`spec/canon-v1.md` §7–§10.

## Scope

In: verification and orphan tooling, retention checks, tombstone persistence
and an explicit erasure policy. Out: new signers, timestamp clients and evidence
bundles.

## Definition of done

- [ ] Resolve the existing contradiction before implementing destructive erasure: design §2.6 says delete sealed content, while CLAUDE.md forbids deleting sealed rows. Do not bypass triggers or invent an exception; record the authorized policy in an ADR and align design/invariants as applicable.
- [ ] Verify stored canonical bytes with their named versions/algorithms, and separately report disagreement between normalized rows and bytes. Do not conflate content reconstruction with digest verification.
- [ ] Provide documented commands for verification and orphan reporting with nonzero failure exits and no leakage of answer values or opaque identity references into errors.
- [ ] Resolve host references through an explicit host-supplied seam; the library must not inspect host identity tables or guess session shapes.
- [ ] If the resolved policy permits erasure, authorize it, enforce statutory retention, and persist a minimal tombstone atomically according to the approved policy. Otherwise explicitly refuse sealed erasure and document the supported scope.
- [ ] Test missing records, tampered bytes, mismatching normalized content, unsupported algorithm/version, unresolved references, retention refusal and transaction rollback.
- [ ] Document operational role requirements, idempotency and concurrency for any approved erasure path; no general-purpose permission to update or delete sealed records.

## Verify

Run the core and persistence gates, command integration tests and direct
SQL checks showing immutable storage enforcement still holds outside any
explicitly approved erasure operation.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

None yet. This work order was created at the phase-3 boundary; implementation
has not started.
