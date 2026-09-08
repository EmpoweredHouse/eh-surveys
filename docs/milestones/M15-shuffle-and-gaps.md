# M15 — Gap-closure field types, validators, recorded shuffle

Phase: 2 · Estimate: 3d · Status: in-progress · Depends on: M14

## Goal

The parts of phase 2 the two gate-driven milestones deferred: shuffle groups end
to end, the guard support a host-registered field type needs, and the corpus
gaps that can honestly be closed. Phase 2 complete after this.

"Gap closure" is taken to mean the gaps this project has **measured**, not gaps
in general: the nine in `spec/vectors/coverage.md`, six of which are §7, and the
one `M13` creates deliberately by refusing a guard on a field type it does not
recognise.

## Read first

`spec/flow-v1.md` §7 and §4.3. `spec/canon-v1.md` §6.5.3 (option order is
recorded, including where it was randomised) and §6.6 (the path).
`spec/vectors/README.md` for the fixture format and `spec/vectors/coverage.md`
for the nine gaps. `docs/design.md` §4 — the descriptor carries "the shuffle
order in effect".

## Scope

In: shuffle groups (§7) — declaration, the per-fill permutation, §7.5 as a
publish error and the fewer-than-two warning in the `M14` analyzer; the fixture
format extension and the **new** vectors that close `7.1`–`7.6`; the
compatibility question moving from a name lookup onto the field type, so a host
type can be branched on; the validators that follow from it.

Out: shuffling the options *within* a question, which is `canon-v1` §6.5.3 and
was recorded by `M09` and `M11` already. Anything needing storage — `M16`.

## Definition of done

- [ ] A shuffle group is declared on the definition, and the graph refuses a
      group whose nodes are not an unguarded linear chain (§7.1)
- [ ] The permutation is **supplied to** traversal rather than drawn inside it.
      A pure function that called a random source would make a record
      irreproducible from its own inputs, and §7.2's "chosen by the
      implementation" is a statement about who decides, not about where the
      call sits
- [ ] The permutation is recorded by path order **alone**: no new member appears
      anywhere, asserted by encoding a payload and comparing the member set with
      an unshuffled one (§7.3, §12.6)
- [ ] An unrecorded randomised order is impossible to produce through the public
      API, which is what §7.4 is for
- [ ] A guard referencing a node in the same shuffle group is a publish error
      (§7.5); a group of fewer than two nodes is a warning (§9.2)
- [ ] The flow fixture format gains exactly what §7 needs, documented in
      `spec/vectors/README.md`, and **new** vectors close `7.1`–`7.6`. No
      existing vector is edited — a correction to a vector is a new vector and
      an ADR, and this is not even a correction
- [ ] `coverage.md` is regenerated and the three canon gaps — `6.2.3`, `6.7.4`,
      `6.7.6` — are either covered by a vector or classified with a reason that
      can be argued with
- [ ] A host-registered field type can appear in a guard: the §4.3.1 table is
      asked of the type rather than looked up by name, and a test defines a host
      type with a `defimpl` and branches on it **with no library change**
- [ ] `M13`'s fail-closed refusal of a guard on an unrecognised type is replaced
      by that, and the test asserting the refusal is rewritten to assert what
      has not changed rather than deleted
- [ ] The validators a host type needs to be guardable are shipped, each with a
      failing case

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates
    ./scripts/conformance.sh
    python3 scripts/vector-coverage.py --check

## Decisions taken
