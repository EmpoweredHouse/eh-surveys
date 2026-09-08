# eh_surveys

The core library: versioned definitions, answer-driven branching, and an
optional tier of evidentiary guarantees. **Zero runtime dependencies**, at
every assurance level — a CI job builds this package and runs its whole suite
with no optional package present.

Pre-alpha, and not yet published to Hex. The repository root README explains
what this is and what it deliberately is not; `IMPLEMENTATION.md` there tracks
what exists so far.

## What is here so far

- `EhSurveys.Assurance` — the five levels, their ordering, and what each costs
- `EhSurveys.Definition` — a draft or a frozen published version, and the
  draft / publish / restore / duplicate lifecycle
- `EhSurveys.Canonical.V1` — the `canon-v1` byte encoding; all 53 canon vectors
  pass
- `EhSurveys.Submission` — the record: pruned, canonicalised, digested
- `EhSurveys.Integrity` — tagged digests and verification
- `EhSurveys.FieldType` — the protocol, and the fifteen specified types
- `EhSurveys.Question` — key, label, hint, gate, and the type that decides what
  an answer may be
- `EhSurveys.Draft` — a fill in progress, with a TTL and retained answers on
  abandoned branches
- `EhSurveys.Ink` — signature geometry, and the reduction that runs once
- `EhSurveys.Policy` — validity, withdrawal, and what becomes of an abandoned
  draft
- `EhSurveys.Erasure` — tombstones and the statutory refusal
- `EhSurveys.Flow` — the graph, the guard language and the three-valued
  evaluator; `compile/1` refuses a definition `flow-v1` §9.1 says must not be
  publishable, and `traverse/3` produces the path
- `EhSurveys.Gate` — how strongly a question is required
- `EhSurveys.Outcome` — answered, skipped, refused, presented
- `EhSurveys.Validator` — the three shipped rules: length, range, pattern
- `EhSurveys.Key` — identifiers, per `canon-v1` §5.1
- `EhSurveys.Config` — configuration, resolved once into a struct

The canonical byte encoding and the flow evaluator are both implemented, and
the whole conformance corpus — 53 canon vectors and 30 flow vectors — runs in
every `mix test`.

## Running the gates

    mix gates        # format, compile, credo, coverage, dialyzer

## Licence

Apache-2.0.
