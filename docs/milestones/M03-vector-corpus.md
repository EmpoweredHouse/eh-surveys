# M03 — Vector corpus, runners red in both languages

Phase: 0 · Estimate: 2d · Status: todo · Depends on: M01, M02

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

- [ ] The fixture format is documented and identical for both languages
- [ ] Canon coverage: key reordering · NFC vs NFD diacritics · integer and
      non-integer numbers at precision boundaries · negative and zero · null ·
      empty string, object and array · deep nesting · long text · emoji ·
      every field type · ink at one, two and many strokes
- [ ] Flow coverage: every edge kind · a default edge taken · `unknown` guard ·
      converging tails · a pruned abandoned branch · page-level jump ·
      partial answer sets
- [ ] Every vector cites the spec clause it exercises
- [ ] Both runners discover fixtures from `spec/vectors/` — **no copies**, so the
      two languages cannot drift apart by editing one
- [ ] Both runners **fail**, and the failure output names the unimplemented
      function rather than crashing unhelpfully
- [ ] CI runs both runners and is expected-red for this milestone only, with the
      expectation recorded here and removed by `M04`

## Verify

    cd packages/eh_surveys && mix test --only conformance   # red, informatively
    cd js/client && npm test                                 # red, informatively

A green run at the end of this milestone means the corpus is not actually being
executed. That is the failure mode to check for.
