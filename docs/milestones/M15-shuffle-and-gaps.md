# M15 — Guardable host field types, validators and corpus gaps

Phase: 2 · Estimate: 3d · Status: done · Depends on: M14

## Goal

Finish phase 2 with guard support for host field types and validators for their
declarations, and account honestly for the measured corpus gaps. Shuffle has
been removed from product scope, not postponed (ADR 0011). The filename remains
stable so existing references continue to resolve.

## Read first

`spec/flow-v1.md` §4.3 and §7; `spec/canon-v1.md` §6.2.3, §6.5.3, §6.6 and
§6.7. `spec/vectors/README.md` and `spec/vectors/coverage.md` for fixture scope.
`docs/design.md` §4 and `docs/adr/0011-author-defined-order-without-shuffle.md`
for the decision to remove random presentation.

## Scope

In: move guard compatibility from Expr's name table to the FieldType protocol;
validate declarations; prove a host type branches using the existing evaluator;
cover or classify the three canon gaps; remove the shuffle sketch and promises.

Out: question and option randomization, shuffle declarations, per-fill
permutations, shuffle fixture extensions and storage. No later milestone is
assigned the removed feature. The six shuffle corpus gaps remain visible.

## Definition of done

- [x] Remove the shuffle module and graph field; document author-defined order
      in an ADR and design.md. Reject unsupported graph attributes instead of
      ignoring shuffle declarations, including malformed or empty declarations.
- [x] A host-registered field type can appear in a guard: compatibility is
      declared by the type, with a test publishing and traversing a host type
      through a `defimpl` and the existing evaluator.
- [x] Preserve fail-closed refusal of an unknown name without a declaration,
      and test successful and unsupported operators with an explicit declaration.
- [x] Validate operator names, literal kinds and evaluator-compatible families;
      test malformed types, including improper lists, without exception paths.
- [x] Regenerate coverage.md. Cover canon §6.2.3 and §6.7.4 with new vectors;
      classify §6.7.6 with a reason. Preserve existing vectors and specifications.
- [x] Closing gates pass for the revised scope.
- [x] CodeRabbit review complete; every finding resolved.

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates
    ./scripts/core-only.sh
    ./scripts/conformance.sh
    python3 scripts/vector-coverage.py --check

Run scripts from the repository root. Local scheme-only neutrality uses
`NEUTRALITY_NAMES_UNCHECKED=1 ./scripts/neutrality.sh`.

## Decisions taken

- Remove shuffle completely, including option randomization, per the product
  decision in ADR 0011. This replaces the original shuffle requirements of M15
  and corrects design.md. No new checksum format is needed for this removal.
- FieldType declares compatibility through `guard_operators/1`; all fifteen
  built-ins implement it. Host declarations restrict the existing evaluator's
  operators and literal families, never supply code or a second evaluator.
- Declarations are validated even if no guard uses them. Unknown operators,
  invalid kinds, improper lists, empty/duplicate kind lists, mixed scalar
  families, scalar/container combinations and built-in overrides are refused.
- Three new canon vectors cover opaque channels and rejection of point/capture
  dynamics. §6.7.6 is a producer/storage ordering obligation: an encoding
  fixture cannot observe a later write or second reduction. Six flow §7 gaps
  remain actual corpus gaps, outside this library's optional feature subset.
- CodeRabbit reviewed all 37 changed/new M15 files with
  `review --agent --uncommitted --include-untracked` after explicit authorization
  of the external review. It completed with zero findings; none remain open.
- The phase boundary creates work orders for all of phase 3: M16–M20 and M35,
  as required by IMPLEMENTATION.md. No phase-3 code was implemented. M20 must
  first resolve the existing erasure/append-only contradiction instead of
  quietly bypassing database protections. The new work orders were checked
  locally for dependencies, scope and invariant consistency. An additional
  external review of those later-created documents was denied by automatic
  approval review as outside the authorized M15 disclosure; they were not sent.
- Dialyzer initially read a stale generated consolidated FieldType beam after
  the protocol change. Removing that build artifact restored a clean result
  without suppression or source-level workarounds.

## Verification of the revised scope

`mix gates`, core-only, conformance, coverage freshness, `git diff --check` and
scheme-only neutrality passed: 593 tests, 154 doctests, 4 properties, 99.7%
coverage, clean Dialyzer, 56 canon and 30 flow vectors. Existing vectors and
both frozen specifications are unchanged. CodeRabbit completed with zero findings.
