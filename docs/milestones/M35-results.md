# M35 — Results in Elixir and over HTTP

Phase: 3 · Estimate: 3d · Status: todo · Depends on: M20

## Goal

Offer authorized reads of submissions and answers, with correct handling of
corrections and cross-version question identity, through matching Elixir and HTTP
surfaces.

## Read first

`docs/design.md` §2.2, §2.3, §2.7 and §3; M17–M20 contracts and decisions;
current Submission correction semantics and immutable storage constraints.

## Scope

In: Results.submissions, submission, answers and stream; typed filters,
pagination, default supersession handling and matching HTTP routes. Out: general
query languages, charts, scheduled reports, aggregation beyond count and CSV
formatting.

## Definition of done

- [ ] Define documented page and record shapes with deterministic pagination, filters and invalid-input errors; no undocumented exceptions for malformed query values.
- [ ] Authorize every read, including streams and HTTP requests, with explicit resource/scope semantics; denied access must not leak counts, existence or cross-tenant rows.
- [ ] Return only current correction-chain records by default and allow explicit inclusion of superseded records. Define the effect of erasure under M20’s resolved policy.
- [ ] Key cross-version answer queries by question key and include definition version on every row; never imply that unchanged keys have unchanged text.
- [ ] Support column-backed filters for definition version, dates, state, subject, scope and typed question-value equality/range without creating a second query language.
- [ ] Read normalized rows, never signed_payload as a reconstruction shortcut. Preserve option/path order and answer types for a single record.
- [ ] Provide bounded-memory streaming with documented transaction/resource lifetime and the same access/filter semantics as paginated reads.
- [ ] Wire GET /definitions/:slug/submissions, GET /submissions/:id and GET /definitions/:slug/answers to the same Results functions, including errors and pagination.
- [ ] Test correction chains, cross-version labels, empty results, stable pagination, malformed filters, cross-scope denial and stream cleanup. Document count semantics and exports through the stream seam.

## Verify

Run core and optional adapter gates and Results integration tests on real
PostgreSQL. Compare Elixir and HTTP results, and inspect representative query
plans to catch unbounded materialization or avoidable full scans.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

None yet. This work order was created at the phase-3 boundary; implementation
has not started.
