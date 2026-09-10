# M35 — Results in Elixir and over HTTP

Phase: 3 · Estimate: 4d · Status: done · Depends on: M20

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

- [x] Define documented page and record shapes with deterministic pagination, filters and invalid-input errors; no undocumented exceptions for malformed query values.
- [x] Authorize every read, including streams and HTTP requests, with explicit resource/scope semantics; denied access must not leak counts, existence or cross-tenant rows.
- [x] Return only current correction-chain records by default and allow explicit inclusion of superseded records. Define the effect of erasure under M20’s resolved policy.
- [x] Key cross-version answer queries by question key and include definition version on every row; never imply that unchanged keys have unchanged text.
- [x] Support column-backed filters for definition version, dates, state, subject, scope and typed question-value equality/range without creating a second query language.
- [x] Read normalized rows, never signed_payload as a reconstruction shortcut. Preserve option/path order and answer types for a single record.
- [x] Count with `tally/3` over the same filters, authorization and supersession default as the paginated reads: submissions matched, per-key answered/skipped/refused/unpresented, and per-option selections in author-defined order. Never compute a statistic over those counts.
- [x] Provide bounded-memory streaming with documented transaction/resource lifetime and the same access/filter semantics as paginated reads.
- [x] Wire GET /definitions/:slug/submissions, GET /submissions/:id, GET /definitions/:slug/answers and GET /definitions/:slug/tally into `eh_surveys_web` (ADR 0019) over the same Results functions, including errors and pagination. Add routes to that package rather than standing up a second one.
- [x] Test correction chains, cross-version labels, empty results, stable pagination, malformed filters, cross-scope denial and stream cleanup. Document count semantics and exports through the stream seam.
- [x] Assert a tally over a corrected chain counts the correction once, and that a tally spanning versions groups by question key while reporting the versions it spans.

## Verify

Run core and optional adapter gates and Results integration tests on real
PostgreSQL. Compare Elixir and HTTP results, and inspect representative query
plans to catch unbounded materialization or avoidable full scans.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

ADR 0024 records the one decision that had to be made rather than derived, and
the two corrections to §2.7 that came with it. In outline, with the rest:

- **A read is scoped by the grant, and widening it is written by hand**
  (ADR 0024). ADR 0015 left this for this milestone and named it: "cross-scope
  isolation is a filter on a query, and the query arrives with the `Results`
  API". A grant carrying a scope fixes it and a `:scope` filter is then
  refused; a grant carrying **none reads the records that carry none**; and
  `scope: :any` is the one widening, available only to an unscoped grant. The
  convenient reading — an unscoped grant reads everything — is the permissive
  default `CLAUDE.md` forbids, and its failure mode is specific and quiet: one
  `Access` clause written for filling in, later reused for a read, and every
  tenant's answers on one dashboard with nothing erroring. A record outside the
  scope is `:not_found` rather than a refusal, because "it exists, but not for
  you" is the disclosure isolation exists to prevent.

- **`{:read, slug}` reads a collection and `{:read, id}` reads one record.**
  No eleventh action: ADR 0023 closed that set, and a page has no record to
  name — the same way `{:open_draft, slug}` names a slug while
  `{:continue_draft, id}` names a draft. `EhSurveys.Access`'s `t:action/0` now
  says which reference a `:read` carries, and says the consequence: a host
  whose record ids are also valid slugs should mint ones that are not.

- **The five functions take `opts`, not a grant.** §2.7's sketch showed
  `Results.submissions(slug, filters, grant)`. A caller handing in a grant is a
  caller that authorised itself, which is the one thing design §3 does not
  allow; the shape is `Authoring`'s and `Fill`'s — `:store`, `:context`,
  `:config`, and the store's own options passed through untouched.

- **`stream/3` answers `{:ok, stream}`.** §2.7 had it returning the enumerable
  directly, which leaves a refusal nowhere to go. Authorisation is asked
  **once**, before the stream exists: per page would let a host change its
  answer halfway and produce a partial export that looks whole. What remains to
  fail during enumeration is the store, and that raises
  `EhSurveys.Results.Interrupted` carrying the cursor it reached — because a
  refusal emitted as an element would be counted by `Enum.count/1` and written
  by a CSV writer.

- **A page carries no label, and one record carries its own.** §2.7 requires
  the version on every cross-version row; this takes it in both directions. A
  label belongs to a definition version, so a page spanning three of them would
  be printing one of three — and no page, answer row, tally question or tally
  option carries one. `Results.submission/2` is the exception and the only place
  text is a fact rather than a guess, because a record carries the pinned
  snapshot that respondent actually saw (`canon-v1` §6.5.1).

- **A page is columns; a record is a record.** `Results.Summary` is the
  submission's own columns with no answers, no path and **no canonical byte**;
  `Results.submission/2` returns `t:EhSurveys.Submission.t/0` through
  `Store.fetch_submission/2`, which re-encodes the projection and compares it
  to the bytes as it rebuilds. A page of a thousand full records would
  re-encode a thousand projections to answer "how many came in last month", and
  reading the bytes to build a summary would make §8.2's forbidden shortcut the
  convenient one.

- **`:keys` chooses columns and `:answers` chooses respondents.** The two are
  easy to conflate and are not the same filter: `keys: ["colour"]` with
  `answers: [{"consent", :eq, true}]` returns the colour answers of everybody
  who consented. Stated in three places, because reading it the other way makes
  an answer page silently narrower.

- **A typed condition names its type; the library never guesses.** In Elixir
  the caller's own term carries it — `18` reads `value_number` and `"18"` reads
  `value_text` — and over HTTP the grammar is `key:op:type:value`, split on the
  first three colons so a value may contain as many as it likes. `18` is a
  different question of a `number` key and a `text` key, and a guess answers
  the other one without saying so. **A condition never matches an answer whose
  column is absent, including `:ne`**, which is SQL's three-valued comparison
  and is documented rather than left to be discovered.

- **A filter the library does not know is refused, not dropped.** So is one
  that cannot mean anything for the read it was sent to: `:keys` on a page of
  records, `:limit` or `:after` on a tally. An ignored filter widens the read
  and the answer is a plausible page of the wrong rows.

- **A page cannot exceed `Filters.max_limit/0`, and is not clamped to it.** A
  caller that asked for ten thousand rows and received a thousand would read
  them as all of them.

- **Absent, `nil` and empty are three different requests.** `subject_ref: nil`
  asks for the anonymous records and an absent `:subject_ref` asks for all of
  them; over HTTP an **empty** `?subject_ref=` is the anonymous request, because
  a sentinel word collides with any word a host might use as a reference. The
  cursor is the one place an empty parameter is a *missing* one rather than an
  absent one — read as absent it would answer the first page to a request that
  asked for the third, and a client looping on `next` would loop forever with a
  200 every time.

- **The date range is half-open**, `>=` then `<`, so consecutive ranges tile
  without overlapping. A range that runs backwards is refused rather than
  answered with nothing: a reader who wrote the bounds the wrong way round gets
  a plausible zero.

- **A withdrawn record is not hidden by default.** Supersession has a stated
  default and state does not; hiding a withdrawn record would be the same silent
  wrongness in the other direction. Every row carries its `state`.

- **An empty tally counts nothing rather than zero of something.** The span is
  what the *records* span, so nothing matched means `versions: []` and
  `questions: []` — including when the read named a version. Within a non-empty
  tally the reverse holds: every key the span declares appears, and every option
  it declares appears with its count, because "nobody chose blue" and "blue was
  never offered" are different findings.

- **The five outcomes sum to the matched total.** `submission_path` records
  four — answered, skipped, refused, and `presented` for the node that solicits
  nothing — and `unpresented` is the rest. `Tally.Question.reached/1` plus
  `unpresented` equals `submissions` for every key, and the suite asserts it for
  every key of every tally it builds rather than trusting the arithmetic.

- **Where two versions order options differently there is no author order, and
  the tally says so.** Within one version, or where the versions agree, the
  order **is** the author's (§4.1, ADR 0011). Across versions that disagree it
  is the newest declaring version's position then the value, and each option
  names the versions that declared it, so a reader can see a merge happened
  rather than reading a merge as one author's intent.

- **How many said yes is a filter and then a count, not a statistic.** A
  boolean's true/false split is `answers: [{"agree", :eq, true}]` and then
  `submissions`. That is what keeps ADR 0017's line where it is: adding a
  per-value count for `boolean` invites one for `number` and then for free
  text, which is an unbounded group-by and an analytics engine.

- **Three store callbacks, one request struct.** `list_submissions/2`,
  `list_answers/2` and `tally/2`, all taking `EhSurveys.Store.Filters` — built
  and checked in the core, so two adapters cannot disagree about what a filter
  meant, and a tally cannot disagree with the page it is drawn beside. The
  store returns three flat lists of counts and the core sorts and completes
  them, so an implementation counts and never decides what the author's option
  order was. Seventeen callbacks now, and `list_seals/3` stays the deliberately
  non-general listing it was: the general one has arrived, and it has scope
  isolation in it.

- **Schema version 4 adds one index and nothing else**, and it is the first
  version whose removal needs no emptiness check — an index is derived, so
  dropping one loses a query plan and no fact about a row. `removable/3` has a
  clause saying that, rather than falling through to "not implemented".

- **The generated columns' rule lives in the core, once.**
  `Store.Filters.column/3` is the schema's `CASE` expressions read back into
  Elixir, so the in-memory store answers a typed filter the way the generated
  column does. Both adapters run the same conformance check over all four
  columns; a rule each of them implemented separately is two rules that agree
  until they do not.

- **The router accepts no `scope`, and that is not an oversight.** A scope is
  an opaque host map, and encoding one into a query string would be a second
  serialisation format for it invented in the HTTP package. Every read through
  the router is scoped by the grant, which means no client can widen a read by
  editing a URL. ADR 0019 requires the routes to add no capability the Elixir
  API lacks and does not require the reverse (ADR 0023 says so in as many
  words), and `stream/3` has no route for the same reason.

- **The conformance suite gained eleven checks, and is now seventy-four.**
  Paging and its exclusive cursor, supersession in both directions, each column
  filter, a typed condition on each of the four generated columns, scope
  isolation including `:any`, answer pages, three tallies, an empty read, and an
  erased record leaving every read. Both adapters satisfy all of them.

### From the query plans, which the definition of done asked for

Two defects, both invisible until the table is large, both found by explaining
the statements the adapter actually sent — captured from the repo's own
telemetry rather than retyped — over four thousand records on PostgreSQL 16 and
18.

- **The default page sorted the whole slug.** Writing supersession as one
  `LEFT JOIN … WHERE succ.id IS NULL` and selecting `succ.id` as
  `superseded_by` means the join's right side is *needed*, so PostgreSQL cannot
  turn it into an anti-join: it read every record of the slug, sorted it, and
  then applied the limit. The default read now uses `NOT EXISTS` and a literal
  `NULL` for the column — every row of that read has no successor by
  construction — and the chain read keeps the join, which plans as a nested
  loop over the ordered index and stops at the limit. Measured: a first page
  went from a sequential scan and a top-N sort of all 4,080 rows to a nested
  loop anti join reading 102, and from 5.9 ms to 0.26 ms.
- **A resumed answer page read every answer.** Its order spans two tables, so
  `(s.submitted_at, s.id, a.question_key) > (…)` is a predicate over the join
  and not something the submissions index can seek to. The sargable half is now
  stated as well — `(s.submitted_at, s.id) >= (…)`, implied by the comparison
  beside it and adding no rows — which turns a scan of 8,160 answer rows into
  an index scan of 80 records. 4.96 ms to 0.55 ms.

Every sequential scan that remains is inside a tally, which counts every
matching record and therefore must read them all. The one page whose work is
proportional to the matches rather than to the page is a typed condition that
selects most of the table; that is inherent, and the planner chooses between
driving from the answer index and driving from the ordered scan.

### From the closing review

Four findings, all fixed.

- **An empty `after_submitted_at` dropped the whole cursor.** The presence
  check passed because the key was there, the moment reader answered `:absent`
  as it does for every other empty parameter, and the cursor vanished — so
  `?after_submitted_at=&after_id=r_41` answered the **first** page with a 200. A
  client whose template renders an empty moment on the first iteration would
  page forever over page one. An empty cursor member is now a missing one.
- **`LIMIT` was interpolated into the statement** while every other value in
  these reads is a bound parameter. `EhSurveys.Store.Filters.new/4` validates
  it, but `list_submissions/2` is a public callback and the struct is public, so
  a host assembling filters by hand puts a request value where the statement
  text goes. Bound as `$n`.
- **`Json.page/2` claimed a client pages "by copying" the cursor's members.**
  They are `submitted_at`, `id` and `question`, and the parameters are
  `after_submitted_at`, `after_id` and `after_question`. An implementer
  following the sentence gets a 422 from two parameters that are not filters.
  The mapping is stated.
- **The contract did not say whose ordering orders a page.** PostgreSQL orders
  `id` and compares a `:text` value by the database collation; an in-memory
  store does both by Erlang term comparison, and the two differ for mixed case
  and punctuation. Each store is consistent with itself, so paging is sound
  either way — what a host must not assume is that two implementations order
  one page identically, and that is now written in both the behaviour and the
  filters.

### From CodeRabbit

Two findings over 35 reviewed files, both fixed — and the first is the one
worth the review, because the fix is neither what the code did nor what the
review suggested.

- **A short page ended the pagination.** The store contract requires a full
  page unless the result is exhausted, so the read inferred the end from a
  page holding fewer rows than the limit — which means a store that answers
  short for its own reasons silently truncates a read, and truncates it as a
  plausible number. CodeRabbit's suggestion, a cursor on every non-empty page,
  removes the truncation and costs a trailing empty page on every result while
  making `Page.more?/1` mean "perhaps". Neither is necessary: **the read now
  asks its store for one row more than the page it will answer with and throws
  the extra one away**, so `next` means a row exists after this page, `more?/1`
  is exact, an exact multiple of the limit costs no empty page, and a store
  answering short truncates nothing. The contract keeps its requirement and
  nothing depends on it any more.
- **A tally's question order was broken by the version, not the key**, which
  the comment beside it said it was. Two versions can put two different keys at
  the same ordinal, and ordering those by which version declared one makes the
  order of a tally depend on a fact about the definitions rather than on the
  questions being reported. The key breaks the tie, as written.

## Verification

Commands, all green:

    MIX_ENV=test mix gates                      # in all three packages
    ./scripts/core-only.sh
    ./scripts/conformance.sh
    ./scripts/web.sh
    python3 scripts/vector-coverage.py --check
    NEUTRALITY_NAMES_UNCHECKED=1 ./scripts/neutrality.sh

Core: 1,284 tests, 275 doctests, 4 properties, 99.8% coverage, clean Dialyzer,
zero runtime dependencies. `eh_surveys_postgres`: 146 tests and 3 doctests on
PostgreSQL 16 **and** 18, including the now 74-check contract suite, which the
core's in-memory adapter also passes. `eh_surveys_web`: 83 tests and 8
doctests, clean Dialyzer, four new routes and the parity suite extended to run
the same read through both surfaces. 56 canon and 30 flow vectors green;
core-only, conformance, vector-coverage freshness and scheme-only neutrality
all pass. Representative query plans inspected on both PostgreSQL versions —
see "From the query plans" above.
