# M08 — Assurance ladder, Definition, publish

Phase: 1 · Estimate: 3d · Status: in-progress · Depends on: M00–M03

## Goal

The first real code. A published definition exists as an immutable, checksummed
struct with a declared assurance level, and `publish/1` refuses anything that
cannot honour what it declares. No flow evaluation yet (`M13`), no persistence
yet (`M16`) — structs and pure functions only.

## Read first

`docs/design.md` §1 (the ladder) and §5 (Elixir idioms). `spec/canon-v1.md` §6.2
and §6.9 for what a definition contributes to a payload. Nothing else.

## Scope

In: `EhSurveys.Assurance`, `EhSurveys.Definition`, `EhSurveys.Gate`, the
draft/publish/restore/duplicate lifecycle, the definition checksum, and the
publish checks that do not need the flow graph.

Out: field types (`M09`), drafts (`M10`), canonicalisation (`M11`), the flow
graph and its analyser (`M13`), any database (`M16`).

## Deliverables

- `lib/eh_surveys/assurance.ex` — levels, ordering, `satisfies?/2`,
  `below_current/2`, `cost_profile/1`
- `lib/eh_surveys/definition.ex` — the struct, `draft_from/1`, `publish/1`,
  `restore/2`, `duplicate/2`
- `lib/eh_surveys/gate.ex` — `optional` / `required` / `blocking`
- tests for each, at the §12.0 coverage bar

## Definition of done

- [ ] The five levels are ordered, and `satisfies?/2` is total over every pair
- [ ] `assurance` is a field on the **definition**, not global configuration —
      a test constructs a `:plain` and a `:signed` definition side by side
- [ ] `publish/1` freezes: a published struct cannot be mutated through any
      public function, and this is asserted rather than assumed
- [ ] `publish/1` computes a checksum over a canonical serialisation of the
      definition, and the docs state it is **not load-bearing** for verifying a
      submission (a submission carries its own question text)
- [ ] `publish/1` refuses `:timestamped` with no timestamp client configured,
      with an error naming the config key to set **or** the level to drop to
- [ ] `publish/1` warns, without refusing, when the level is lower than the
      previous version's
- [ ] `draft_from/1` on a published version yields an editable draft; the
      original is unchanged
- [ ] `restore/2` and `duplicate/2` each have a test showing what they do to
      `slug` and `version`
- [ ] `@enforce_keys` covers every field that must be a decision rather than a
      default; a test asserts construction fails without them
- [ ] `Assurance.below_current/2` finds a record sealed at a lower level than its
      definition's current one
- [ ] Errors are `{field, {message, opts}}`, and one test shows `opts` carrying
      an interpolation value rather than a pre-formatted string
- [ ] No runtime dependency added — `./scripts/core-only.sh` still passes

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates
    ./scripts/core-only.sh

The conformance corpus stays red: nothing in this milestone touches
canonicalisation. `./scripts/conformance-expected-red.sh` must still pass.

## Decisions taken

(fill in during the work; anything contradicting `docs/design.md` goes to
`docs/adr/` and back into that document, never only here)
