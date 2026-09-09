# M35 — Results in Elixir and over HTTP

Phase: 3 · Estimate: 4d · Status: in-progress · Depends on: M20

## Goal

Offer authorized reads of submissions, answers and counts, with correct handling
of corrections and cross-version question identity, through matching Elixir and
HTTP surfaces.

## Read first

`docs/design.md` §0, §2.2, §2.3, §2.7–§2.7.1 and §3; ADR 0017; M17–M20 contracts and decisions;
current Submission correction semantics and immutable storage constraints.

## Scope

In: Results.submissions, submission, answers, tally and stream; typed filters,
pagination, default supersession handling and matching HTTP routes. Out: general
query languages, charts, scheduled reports, statistics beyond counts (ADR 0017)
and CSV formatting.

## Definition of done

- [ ] Define documented page and record shapes with deterministic pagination, filters and invalid-input errors; no undocumented exceptions for malformed query values.
- [ ] Authorize every read, including streams and HTTP requests, with explicit resource/scope semantics; denied access must not leak counts, existence or cross-tenant rows.
- [ ] Return only current correction-chain records by default and allow explicit inclusion of superseded records. Define the effect of erasure under M20’s resolved policy.
- [ ] Key cross-version answer queries by question key and include definition version on every row; never imply that unchanged keys have unchanged text.
- [ ] Support column-backed filters for definition version, dates, state, subject, scope and typed question-value equality/range without creating a second query language.
- [ ] Read normalized rows, never signed_payload as a reconstruction shortcut. Preserve option/path order and answer types for a single record.
- [ ] Count with `tally/3` over the same filters, authorization and supersession default as the paginated reads: submissions matched, per-key answered/skipped/refused/unpresented, and per-option selections in author-defined order. Never compute a statistic over those counts.
- [ ] Provide bounded-memory streaming with documented transaction/resource lifetime and the same access/filter semantics as paginated reads.
- [ ] Wire GET /definitions/:slug/submissions, GET /submissions/:id, GET /definitions/:slug/answers and GET /definitions/:slug/tally into `eh_surveys_web` (ADR 0019) over the same Results functions, including errors and pagination. Add routes to that package rather than standing up a second one.
- [ ] Test correction chains, cross-version labels, empty results, stable pagination, malformed filters, cross-scope denial and stream cleanup. Document count semantics and exports through the stream seam.
- [ ] Assert a tally over a corrected chain counts the correction once, and that a tally spanning versions groups by question key while reporting the versions it spans.

## Verify

Run core and optional adapter gates and Results integration tests on real
PostgreSQL. Compare Elixir and HTTP results, and inspect representative query
plans to catch unbounded materialization or avoidable full scans.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

None yet. This work order was created at the phase-3 boundary; implementation
has not started.
