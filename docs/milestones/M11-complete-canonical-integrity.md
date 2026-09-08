# M11 — GATE: `complete/2`, Canonical, Integrity

Phase: 1 · Estimate: 4d · Status: in-progress · Depends on: M10

## Goal

**The gate milestone.** The canonicaliser satisfies every frozen canon vector.
Everything downstream of the byte encoding depends on this holding.

## Read first

`spec/canon-v1.md` **in full** — this milestone implements it. `docs/design.md`
§5 for the iodata and `Inspect` decisions.

## Scope

In: `Canonical.V1.encode/1`, `Integrity`, `Submission.complete/2` and
`correct/3`, the `Inspect` redaction.

Out: ink geometry (`M12`), the flow half of the corpus (`M13`), persistence
(`M16`).

## Definition of done

- [ ] **Every `canon` vector passes.** 53 of them. This is the gate.
- [ ] `mix test` runs the canon corpus **by default** — the exclusion in
      `test_helper.exs` is removed for canon, and
      `scripts/conformance-expected-red.sh` is updated to expect the canon half
      **green** and the flow half still red
- [ ] `encode/1` returns **iodata**, flattened once by the caller
- [ ] Decimals go through a scaled integer: a test asserts `-0.00005` encodes as
      `-0.0001`, which is the rule two runtimes disagree on
- [ ] Key ordering is over UTF-8 bytes: the astral-key vector passes, and a test
      shows a UTF-16 code-unit sort would fail it
- [ ] No serialiser dependency is introduced — `./scripts/core-only.sh` passes
- [ ] Digests are algorithm-tagged from the first record
- [ ] `verify/1` reads only the stored bytes; a test mutates the projection and
      shows verification still passes, then mutates one byte of the payload and
      shows it fails
- [ ] `complete/2` prunes off-path answers, and `@opaque t()` means a submission
      cannot be hand-built
- [ ] `correct/3` supersedes with a reason and both records remain readable
- [ ] `defimpl Inspect` redacts `answers`, `ink` and `signed_payload`; a test
      asserts the redaction rather than trusting it

## If the corpus cannot be satisfied

**The specification is wrong and phase 0 is reopened** — do not adjust a vector
to match the implementation. Raise an ADR, correct `canon-v1` as a new version if
it is already published, and regenerate. A vector is never edited.

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix test --only conformance
    ./scripts/conformance-expected-red.sh

## Decisions taken

- **The reference runner in a second language left CI.** `docs/adr/0006` kept
  `spec/vectors/runners-js/` to *demonstrate* that the corpus is executable
  outside Elixir; it did not say the demonstration had to be repeated on every
  build. `conformance-expected-red.sh` was asserting a suite red that can never
  be anything else, because nothing is implemented on that side and nothing will
  be — which is not a test, and which trains a reader to expect red from the one
  gate whose entire job is to make red mean something. The runner stays in the
  tree, documented as run by hand. The Node toolchain step went with it, since
  it existed for nothing else.
