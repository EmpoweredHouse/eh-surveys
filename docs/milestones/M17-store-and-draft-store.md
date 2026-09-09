# M17 — Store, DraftStore and the conformance suite

Phase: 3 · Estimate: 3d · Status: done · Depends on: M16

## Goal

Offer explicit persistence contracts and an implementation against the host
Repo, with a reusable conformance suite for hosts supplying their own stores.

## Read first

`docs/design.md` §2.1–§2.5; M16's decisions and migration API; current
Definition, Draft, Submission, Integrity and FieldType.Loader modules; ADRs 0010
and 0011; `spec/canon-v1.md` §6 and §10.

## Scope

In: core Store/DraftStore behaviours, optional database adapters, reusable
contract tests and lossless struct reconstruction. Out: permissions and grants
(M18), orchestration/HTTP (M19), retention/erasure wiring (M20), results API (M35).

## Definition of done

- [x] Define documented success, not-found, conflict and validation outcomes for every operation; test malformed data without undocumented exceptions.
- [x] Store/load draft and published definitions, including type configuration, option order, entry, edges and host loader support; publishing stores exactly the analyzed content.
- [x] Round-trip all built-in field types and a host type through normalized rows. Rebuild the graph through the current analyzer and protocol declarations.
- [x] Store a completed submission and its children, hashes and optional bytes in one transaction; failure at each stage rolls everything back.
- [x] Define stable submission IDs and retry/idempotency semantics, distinguishing a repeat of the same content from conflicting reuse of an ID.
- [x] Store/load/update/delete drafts with expiry and explicit concurrent-write conflict semantics. A stale write cannot silently overwrite a newer fill.
- [x] Preserve sealed records and published versions; corrections write successors without modifying predecessors. Prevent invalid correction chains and double-successor races.
- [x] Run the same conformance suite against the database adapter and a minimal independent test adapter; core tests never require the optional package.
- [x] Reconstruct records from normalized rows and verify that re-encoding matches stored bytes and digests at sealed assurance.

## Verify

Run the core gates, Store/DraftStore conformance against each adapter and the
optional PostgreSQL suite, including concurrent writers and transaction rollback.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

- ADR 0014 records the contract. Four outcomes and nothing else — success,
  `:not_found`, `{:conflict, reason}` from a closed list of seven, and
  `{:validation, errors}` — with **nothing raising for data**.
  `EhSurveys.Store.outcome?/1` decides it and the conformance suite checks every
  result of every call against it, because an undocumented return value cannot
  be caught by reading. A write returns what the next read returns, and both
  adapters satisfy that by reading the write back rather than predicting it.
- Idempotency is decided over the normalised rows, so it holds at `:plain`
  where there are no bytes to compare: the same id with the same content writes
  nothing and returns the stored record, and the same id with different content
  is `{:conflict, :content_differs}`.
- Drafts are their own behaviour, because a draft is not a record. `Draft`
  gained a storage-assigned `lock_version` beside `:id`; `update_draft/2` is a
  conditional write on it and answers `{:conflict, :stale}` otherwise. Merging
  two devices' answers is a product decision, so the library reloads and
  refuses rather than choosing. An expired draft is still readable — a read
  that hid it would make an expired fill indistinguishable from one nobody
  opened — and `delete_expired_drafts/2` is the sweep a host schedules itself.
- `withdraw_submission/2` is the one write that mutates a stored record, and
  only at `:plain`; above it the answer is `{:conflict, :sealed_record}`, which
  is how "sealed rows are never updated" becomes a documented outcome.
- The normalised row shape lives in the core —
  `EhSurveys.Store.Definition`, `.Submission`, `.Draft` — so two adapters cannot
  normalise a definition two ways, and a store built on something other than
  PostgreSQL refuses what a table would: a dangling edge, a guard outside the
  grammar, an unknown edge attribute.
- `EhSurveys.Submission.load/1` is the third and last way a record comes into
  existence. It checks §6.4.2, §6.6.3 and §6.6.4, re-encodes the projection and
  compares it to the **stored** bytes, and verifies the digest against those
  bytes rather than the reconstruction (§8.2). A record naming an algorithm this
  release cannot compute still loads and reports that it cannot be checked
  (§7.5). `complete/2` now flattens a traversal's `Flow.Step` structs into the
  documented `step/0` maps, so a completed record and the same record read back
  are equal.
- ADR 0013 adds `EhSurveys.FieldType.config/1` to the protocol as the exact
  inverse of each type module's `from_config/1`, and the store checks that
  inverse on every write rather than trusting it. `Loader.option_keys/2` owns
  the name-keyed mapping from an option group to its configuration key, with an
  optional host callback; a host type that declares none keeps its options in
  `questions.config`, which round-trips.
- The same ADR found and fixed a defect the store exposed:
  `FieldType.Text.pattern` held a compiled `Regex`, whose `re_pattern` carries a
  **reference**, so `Definition.checksum/1` was not a function of a
  pattern-bearing definition — it changed between compilations and nodes. The
  field now holds the pattern's source, options go inline (`(?i)`), and the `d2`
  tag is unchanged because the old values were not d2 checksums but noise.
- `EhSurveys.Store.Scope` is the M16-deferred codec: an `ehs1` tag,
  `:deterministic` term format so two equal maps are equal bytes, a data-only
  allow-list on the way in and `:safe` decoding out. An atom is permitted and
  documented as decodable only while the node knows it.
- **A stored record names its flow specification at every level.**
  `submissions.flow_version` is `NOT NULL` by M16's design and `complete/2`
  requires one only from `:sealed` up. Read the other way, §6.3 is the reason to
  require it: a `:plain` record has no bytes to be self-describing, so the
  column is the only place its path can say what produced it. A record without
  one is a validation error; the frozen SQL was not touched. `complete/2` also
  now validates a flow version supplied at `:plain`, which it previously took
  from the options unchecked.
- **`jsonb` numbers are encoded by the adapter, not the driver.** PostgreSQL
  parses a `jsonb` number into `numeric` and prints it back without the
  exponent, so `1.0e10` returns as `10000000000` — an integer, which §3.2
  encodes differently from the §3.3 decimal the record was sealed with.
  `EhSurveys.Postgres.Json` writes floats in plain decimal notation and reads
  `jsonb` columns as `text`, so neither direction depends on which extensions
  the host's Postgrex type module carries. Every jsonb parameter is
  `$n::text::jsonb`, because a bare `::jsonb` cast makes PostgreSQL infer the
  parameter as jsonb and the driver then encodes the text as a JSON *string*.
- Row locks were not enough for publication: a definition version that does not
  exist cannot be locked, so two concurrent first writes would race to `INSERT`.
  Definition writes take a transaction advisory lock keyed by schema, slug and
  version; record writes one keyed by id, with a correction taking its
  predecessor's too in sorted order. Draft writes need none.
- A byte a `text` column will not hold — a NUL, in practice — is data rather
  than a defect, since the core accepts any non-empty binary as a label. It is
  translated into a validation error, and the transaction it happened in has
  already rolled back.
- Two M16 columns are written as null and read as nothing, because the core has
  no field for them: `sections` with every `questions.section_position`, until an
  authoring milestone introduces sections, and `submission_ink.captured_with`,
  which describes the equipment and which §6.7 keeps out of the payload.
  Appending a second digest algorithm is likewise not a store operation yet; a
  read prefers a digest this release can compute.
- The conformance suite ships in `lib/`, not in the library's tests, because a
  host has to be able to run it, and it brings its own host field type —
  `conformance_choice`, carrying both a configuration tail and an option group —
  since a shared suite that cannot prove a store carries an unknown type has not
  tested the extensibility claim. Its own failure paths are tested against four
  deliberately non-conforming stores: a suite nothing can fail reports every
  store as conforming.
- The optional package's gates are now the core's — format, compile, credo,
  tests and dialyzer — because it holds the SQL, the transactions and the store.
  Enabling dialyzer there surfaced 23 findings, all `unmatched_return`, three of
  them in M16's migration; every one is fixed rather than ignored.

### From the closing review

Four findings, all confirmed and all fixed:

- **The two adapters disagreed about one submission id reused across two
  definitions.** The PostgreSQL store compared the stored record against the
  *incoming* record's pinned definition, so the case came back as
  `{:validation, [definition: …]}` — telling a caller to stop retrying
  something that is a genuine collision — while the in-memory store answered
  `{:conflict, :content_differs}`. The store now maps the stored record through
  the definition it actually pinned and compares that.
- **The contract suite could not have caught it**: `record_id_reused` varied
  only the content, never the definition. A second check,
  `record_id_across_definitions`, holds both adapters to the rule; it is a
  separate check because it is a separate way to get it wrong. That is the
  suite doing its job — a contract that only one implementation satisfies is
  not a contract — and it is also the reminder that a two-adapter suite is only
  as good as the cases in it.
- `Submission.load/1` raised `FunctionClauseError` for a stored question
  snapshot whose `type` was not a name, in a function documented never to raise
  for a row it read. The type is now checked before the biconditionals are
  asked about it.
- `Store.Draft.to_row/2` raised `Protocol.UndefinedError` for an outcome that
  was not one of the four, while validating every answer beside it. Outcomes
  are now validated in both directions.

CodeRabbit reviewed all 67 changed and added files and returned one minor
finding, which was correct and is fixed: `Store.Scope`'s data-only allow-list
had no clause for a bitstring that is not a whole number of bytes, because
`is_binary/1` does not cover one — so `encode/1` raised on the way to refusing
it. That is the term an allow-list written in guards forgets, and the module's
own claim is that it "cannot be surprised". Every kind is now enumerated, and
the test names the reason.

## Verification

Core: 815 tests, 169 doctests, 4 properties, 99.8% coverage, clean Dialyzer,
zero runtime dependencies. PostgreSQL 16 and 18: 84 tests and 3 doctests each,
all green, including the 38-check contract suite. The same 38 checks run against
the core's in-memory adapter, which shares no code with the PostgreSQL one.
56 canon and 30 flow vectors green; core-only, conformance, vector-coverage
freshness and scheme-only neutrality all pass.

Commands: `MIX_ENV=test mix gates` in both packages, `scripts/core-only.sh`,
`scripts/conformance.sh`, `python3 scripts/vector-coverage.py --check`,
`NEUTRALITY_NAMES_UNCHECKED=1 scripts/neutrality.sh`, and the PostgreSQL 18 run
with its own isolated database URL. Local runs use Elixir 1.18.4 / OTP 28; CI
covers PostgreSQL 16 / Elixir 1.16 / OTP 26 and PostgreSQL 18 / Elixir 1.18 /
OTP 27, and has not been run remotely.

Both packages' gates were re-run after each round of fixes, and the two
adapters were re-run against PostgreSQL 16 and 18.
