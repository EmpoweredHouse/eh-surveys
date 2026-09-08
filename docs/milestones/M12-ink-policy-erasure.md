# M12 — Ink, Policy, Erasure tombstones

Phase: 1 · Estimate: 3d · Status: in-progress · Depends on: M11

## Goal

Signature geometry, the lifecycle policy, and the erasure answer to the
retention-versus-erasure conflict. Phase 1 complete after this.

## Read first

`spec/canon-v1.md` §6.7 (ink) and §6.8. `docs/design.md` §1.3, §2.6.

## Scope

In: `EhSurveys.Ink` (struct, RDP simplification, SVG path, plausibility),
`EhSurveys.Policy` (validity, expiry, withdrawal, `on_abandon`),
`EhSurveys.Erasure` (tombstones, statutory refusal).

Out: signature *capture*, which is a host concern; timestamps (`M29`/`M30`).

## Definition of done

- [ ] `Ink.simplify/2` is deterministic and **idempotent** — a property test
      applies it twice and compares
- [ ] Simplification stays within its epsilon bound — a property test asserts
      maximum deviation
- [ ] Coordinates are normalised `0..1`; out of range is rejected
- [ ] No dynamic property is recorded, and the moduledoc says why plus how the
      extension would work (a new canon version, not a migration)
- [ ] Round trip at a **different size**: store, read back, redraw at another
      dimension with no visible deformation. This is the test that justifies
      normalised coordinates
- [ ] Validity is a field on the definition, counted from the fill; expiry
      **prompts and never blocks**, asserted with an injectable clock
- [ ] Consent has no validity and holds until withdrawn; withdrawal is a **new
      record** at `:sealed`+ and a state change at `:plain`
- [ ] `Erasure.erase/2` deletes and writes a tombstone carrying the digest
- [ ] A definition with `retention: {:statutory, _}` makes `erase/2` **refuse
      with a reason** rather than comply
- [ ] Retroactive sealing is impossible, and a test shows the attempt failing

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates
