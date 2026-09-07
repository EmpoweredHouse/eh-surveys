# M03 — Vector corpus, runners red in both languages

Phase: 0 · Estimate: 2d · Status: done · Depends on: M01, M02

## Goal

The frozen conformance corpus, plus a runner in each language that **executes it
and fails**, because nothing is implemented yet. Test-first at the level of the
specification: the corpus is the contract, and both implementations will be
built to satisfy it rather than the corpus being written to describe them.

## Read first

`spec/canon-v1.md` and `spec/flow-v1.md`. They are the only inputs — if a vector
cannot cite a clause, either the vector is invented or the spec is incomplete.

## Scope

In: the fixture format, the corpus itself, and a red runner in ExUnit and in the
JS suite.

Out: any implementation. This milestone ends with failing tests on purpose.

## Deliverables

- `spec/vectors/v1/canon/*.json` — input plus expected canonical bytes and digest
- `spec/vectors/v1/flow/*.json` — definition plus answers plus expected path
- `spec/vectors/README.md` — the fixture format, and the rule that a vector is
  never edited
- `packages/eh_surveys/test/conformance/` — the ExUnit runner
- `js/client/test/conformance/` — the JS runner

## Definition of done

- [x] The fixture format is documented and identical for both languages
- [x] Canon coverage: key reordering · NFC vs NFD diacritics · integer and
      non-integer numbers at precision boundaries · negative and zero · null ·
      empty string, object and array · deep nesting · long text · emoji ·
      every field type · ink at one, two and many strokes
- [x] Flow coverage: every edge kind · a default edge taken · `unknown` guard ·
      converging tails · a pruned abandoned branch · page-level jump ·
      partial answer sets
- [x] Every vector cites the spec clause it exercises
- [x] Both runners discover fixtures from `spec/vectors/` — **no copies**, so the
      two languages cannot drift apart by editing one
- [x] Both runners **fail**, and the failure output names the unimplemented
      function rather than crashing unhelpfully
- [x] CI runs both runners and is expected-red for this milestone only, with the
      expectation recorded here and removed by `M04`

## Verify

    cd packages/eh_surveys && mix test --only conformance   # red, informatively
    cd js/client && npm test                                 # red, informatively

A green run at the end of this milestone means the corpus is not actually being
executed. That is the failure mode to check for.

## Decisions taken

- **83 vectors**: 53 canon, 30 flow. Expected bytes derived by hand from the
  numbered clauses; the `sha256` field computed mechanically from those literal
  bytes, because the digest is not what is under test. Payload vectors are
  assembled from a hand-supplied member order **with an assertion that the order
  is byte-sorted**, so a mistake of mine fails the generator rather than shipping.

- **Triple-derived agreement on the same 651 bytes.** The Appendix A payload was
  hand-written in `M01`, checked there with a throwaway encoder, and independently
  re-assembled here by a different mechanism. All three agree, and the digest
  agrees with `shasum` run outside any project code.

- **The path checker found 11 defects, all in my vectors.** I had written outcome
  `answered` for trailing nodes whose keys were not in `answers`, contradicting the
  fixture rule I wrote myself: a reached node in neither `answers` nor `outcomes`
  is `skipped`. The vectors were wrong and the checker was right; corrected before
  anything was committed.

- **The coverage report found a citation defect** — a flow vector citing a clause
  that exists only in `canon-v1` — and showed that a raw gap count is worthless.
  Of 126 apparent gaps, 117 are prose, policy, or obligations on an implementation
  rather than on the encoding of a value. Each is classified with a reason, so the
  classification can be argued with. **Nine real gaps remain**, six of them shuffle
  (§7), which needs a fixture-format extension and is deferred deliberately rather
  than forgotten.

- **A lone surrogate revealed the limit of a shared corpus.** That vector was
  unloadable in Elixir: a JSON escape for an unpaired surrogate parses in a UTF-16
  runtime and is refused by a UTF-8 one, having no valid UTF-8 form. It did not
  merely fail, it broke the whole corpus load. Removed, and the general rule
  recorded: the fixture format is the **lowest common denominator** of both
  runtimes' JSON, and a rule about input the format cannot express does not stop
  being a rule — it moves to each implementation's own API tests. Duplicate keys
  (§4.1.5) are the other such case.

- **CI asserts the corpus is red, and red for the right reason**, rather than
  tolerating a failure. If the vectors vanish or the loader silently finds nothing,
  the gate goes red too. Writing it surfaced a shell trap worth knowing:
  `printf ... | grep -q` under `pipefail` reports failure precisely when the phrase
  *was* found, because grep exits on its first match and printf takes SIGPIPE.

- **The generators were not committed.** The vectors are the artifact; a committed
  generator invites regeneration, which is the one thing the corpus rule forbids.
  Only `scripts/vector-coverage.py` is kept, because `coverage.md` is explicitly
  regenerated rather than maintained. Same decision as the throwaway encoder in
  `M01` and the throwaway evaluator in `M02`.

## Amendment — the second runner was demoted, not deleted

`docs/adr/0006`, same day: the library is Elixir, and the JavaScript half of this
milestone had been justified by one prospective consumer's network rather than by
anything a library needs. The runner is kept at `spec/vectors/runners-js/` as a
**reference runner**, demonstrating that the corpus is executable outside Elixir
rather than merely claiming it. It is not a package, has no dependencies, and is
red by design.

The DoD above stays ticked as written, because the work was done as specified.
What changed is what the second runner is *for*.
