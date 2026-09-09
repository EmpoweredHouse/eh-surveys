# M20 — Verify, orphans and erasure wiring

Phase: 3 · Estimate: 2d · Status: done · Depends on: M19

## Goal

Expose stored-record verification and orphan reporting, and resolve the
persistence policy for erasure without silently weakening immutable storage.

## Read first

`docs/design.md` §2.3, §2.5 and §2.6; `CLAUDE.md` sealed-row invariant;
current Integrity, Erasure, Erasure.Tombstone and Policy; M16–M19 decisions;
`spec/canon-v1.md` §7–§10.

## Scope

In: verification and orphan tooling, retention checks, tombstone persistence
and an explicit erasure policy. Out: new signers, timestamp clients and evidence
bundles.

## Definition of done

- [x] Resolve the existing contradiction before implementing destructive erasure: design §2.6 says delete sealed content, while CLAUDE.md forbids deleting sealed rows. Do not bypass triggers or invent an exception; record the authorized policy in an ADR and align design/invariants as applicable.
- [x] Verify stored canonical bytes with their named versions/algorithms, and separately report disagreement between normalized rows and bytes. Do not conflate content reconstruction with digest verification.
- [x] Provide documented commands for verification and orphan reporting with nonzero failure exits and no leakage of answer values or opaque identity references into errors.
- [x] Resolve host references through an explicit host-supplied seam; the library must not inspect host identity tables or guess session shapes.
- [x] If the resolved policy permits erasure, authorize it, enforce statutory retention, and persist a minimal tombstone atomically according to the approved policy. Otherwise explicitly refuse sealed erasure and document the supported scope.
- [x] Test missing records, tampered bytes, mismatching normalized content, unsupported algorithm/version, unresolved references, retention refusal and transaction rollback.
- [x] Document operational role requirements, idempotency and concurrency for any approved erasure path; no general-purpose permission to update or delete sealed records.

## Decisions taken

ADR 0022 and ADR 0023 record the two decisions that contradict what was
written. In outline, with the rest:

- **The library refuses to erase a sealed record, and the refusal is not "the
  storage does not support that"** (ADR 0022). Design §2.6 said erasure deletes
  the row and writes a tombstone; the append-only triggers have refused a
  `DELETE` of a finalized row above `:plain` since M16, so §2.6 described an
  operation the application role has never been able to perform. The research
  is what settled the *reasoning*, and it ruled out the obvious defence: the
  EDPB holds that technical impossibility cannot be invoked to justify
  non-compliance, so a design whose answer to an erasure request is its own
  schema is not a compliant design. It is refused because the library cannot
  make the determination — whether the erasure right prevails over Art. 17(3)(b)
  or (e) turns on facts about a dispute that are not here, and for `kind:
  :consent` Art. 7(1) obliges a controller to be able to *demonstrate* consent —
  and because a store whose application role can delete sealed rows has no
  sealed rows. `CLAUDE.md`'s invariant therefore needed no weakening: what was
  wrong was the design document.

- **And the ADR answers §2.6's question rather than leaving it.** A host holding
  an erasure request against a sealed record has three moves, and they are in
  the module documentation where somebody meeting the refusal will read them:
  **unlink** — the mapping from `subject_ref` to a person is in the host's own
  tables and never in these, so deleting it leaves a record naming a token
  nobody can resolve, which is the route the EDPB itself points at and which
  `mix eh_surveys.orphans` audits; **wait, with a date**, which the statutory
  refusal already carries; and **decide, and act with the database owner's
  authority**, which is where an irreversible, individually justified act
  belongs. The first has a limit and the ADR states it: unlinking does not make
  the residue anonymous by itself, because a free-text answer may carry whatever
  the respondent wrote about themselves.

- **A digest is pseudonymous, not anonymous.** `Erasure.Tombstone` claimed a
  digest "is not usefully personal data". Corrected: a hash of personal data is
  treated as pseudonymisation because it is reproducible and a holder of a
  candidate record can confirm a guess against it. Since only `:plain` records
  are erased here and a `:plain` record has no digest, every tombstone the
  library writes has a `nil` one — the member stays for the host that erased a
  sealed record with its own authority, which is the third move.

- **A tenth action, and two sweeps that ask nothing** (ADR 0023). `{:erase, id}`
  is its own authority because nothing about permission to answer, revise or
  export implies permission to remove. Both shipped adapters refused it on the
  day it was added without either file being edited, which is the first time the
  allow-list rule has been collected. Verification and orphan reporting ask
  **nothing**, taking `EhSurveys.Fill.sweep/2`'s reading: they name no fill and
  no actor. What makes that safe is a constraint rather than an observation —
  no answer value, no canonical byte and no projection leaves either one.

- **Erasure gets no HTTP route.** ADR 0019 requires the router to add no
  capability the Elixir API lacks; it does not require the reverse, and
  `Fill.fields/2` and `Fill.sweep/2` already have none. An erasure is
  irreversible and is carried out on a determination somebody made about one
  person's request, so it is not a `DELETE` in a shipped router. The parity
  test asserts it.

- **The two verification questions are kept apart structurally, not by
  discipline.** The digest check reads the stored bytes and the stored digest
  and nothing else — no projection, no definition, no second table — so it
  cannot be wrong about a driver, a column type or an encoder. Whether the rows
  still encode to those bytes is `Submission.load/1`'s question, asked through
  an ordinary read and reported in its own member of a verdict. Conflating them
  gives a false "fine" exactly when somebody replaced the bytes and left the
  tables alone.

- **A canon version this release cannot encode is not a disagreement.**
  `load/1` re-encoded every stored projection with the `canon-v1` encoder, so a
  record written by a newer node under `canon-v2` would have been reported as
  "the projection and the record disagree" — an incident about a record that is
  fine, during exactly the upgrade when nobody needs one. `EhSurveys.Canonical`
  is now the one place that says which versions this release can encode; §7.5's
  reading of an unknown digest algorithm, applied to the encoder. The digest is
  still verified, because hashing needs no encoder, and the unanswered half is
  reported as `:not_checked` rather than lost.

- **A sweep pages; it does not stream.** Design §5 said `Repo.stream/2` in a
  transaction, and that is corrected there. `EhSurveys.Store` is a behaviour two
  unrelated implementations satisfy, and a lazy cursor whose validity depends on
  an open transaction is not a shape a contract can carry. Keyset paging is also
  the better operation: no transaction is held open while it hashes, and an
  interrupted run resumes from the last id it reported.

- **`EhSurveys.References` is an explicit seam, and there is no fail-closed
  reading of it.** Whether a `subject_ref` still resolves is a question only the
  host can answer — the library holds an opaque token and must not read a host
  table or guess the shape of a session. The module says plainly that this is a
  report and not a gate: an adapter that returns nothing makes every reference
  look orphaned and one that returns everything makes the report silent, so the
  one thing the library can do is refuse an answer that is not an outcome and
  **abandon** the report rather than print one with a gap in it.

- **An orphan is not by itself a failure.** It may be a deployment defect; it
  may equally be an unlinking, where it is the intended outcome and the report
  is its audit trail. So `mix eh_surveys.orphans` exits non-zero when the report
  could not be *produced*, and `--strict` is for a host that treats any orphan
  as a defect — a host that unlinks people would otherwise have a check that
  went permanently red after the first erasure.

- **Schema version 3 is one table and one trigger.** `eh_surveys_tombstones`:
  nine columns, no `jsonb`, no answer content, and no foreign key to the
  submissions table, because the record it names is gone. Written once — its own
  trigger refuses `UPDATE` and `DELETE`. Removing version 3 refuses while any
  tombstone is stored, for the reason removing version 2 refuses while an
  invitation is: it would destroy the only remaining evidence that the records
  it names existed.

- **No new database role and no trigger exemption.** Erasing a `:plain` record
  is an ordinary `DELETE` the M16 triggers already permit; the application role
  needs `DELETE` on the record and its child tables and `INSERT` on the
  tombstone table, and nothing else. A test asserts both halves under a
  downgraded role in one transaction: the sealed record's `DELETE` is refused
  and the `:plain` record's succeeds.

- **The rule lives in `EhSurveys.Store.Erasure`, not in each adapter.** Two
  implementations both checking the sealed-record rule are two places to get it
  wrong, and the conformance suite would then be asserting a property of
  whichever one it ran against. The store also checks that the tombstone
  **describes the record it is deleting**: a store handed a tombstone for a
  different record would otherwise delete this one and record the other, which
  is the one way this operation could lose a record silently.

- **Both refusals are conflicts, and they are two.** `:sealed_record` never
  lapses; `:retained` lapses on a date, and the date is the operation's to
  report — which is the whole reason the decision is made outside the store as
  well as inside it. A caller that goes straight to `erase_submission/3` meets
  neither message and still cannot erase.

- **A `mix` command takes a host module, not flags.** `EhSurveys.Deployment` is
  four lines a host usually already has. `--repo MyApp.Repo` would cover the
  shipped adapter and nothing beyond it, and a command that works for one store
  and not another has quietly stopped being about the behaviour. `Command` is
  where a message template is finally rendered — the end of the line, and
  nowhere earlier.

- **The conformance suite gained ten checks, and is now sixty-three.** Erasure
  and its five refusals, a spent id, seal paging, a plain record's seal, and
  references. Both adapters satisfy all of them.

### From the suite, before any reviewer

One defect, and it is the one worth recording: **`Submission.load/1` put the
encoder's own message into a read-path error.** `canon-v1` §2.4 rejections
interpolate the value they refused, and on the read path that value is somebody
else's stored answer — which `EhSurveys.Verification` then reports onward to an
operator and to a `mix` command's terminal. That is precisely the leak the
milestone's definition of done forbids, arriving through a function that had
looked fine since M11. The read path carries the **clause** now and not the
message; `complete/2` still carries the message, because there the caller
supplied the value a moment ago. A test asserts the answer does not appear.

### From the closing review

Three findings, all fixed:

- **The orphan report accumulated with `++` per page**, which is quadratic in
  the number of orphans — and the case that produces a large orphan set is the
  one the module documents, an adapter that answers with nothing. It prepends
  and reverses once, which is what `Verification.Report` already did.
- **`list_seals/3` fetched digest rows one record at a time**, so a page of a
  hundred cost a hundred and one round trips in the hot path of the operation
  this milestone exists to provide. One `ANY($1)` per page now.
- **`:concurrency` defaulted to the machine's core count**, which is a number
  with no relation to the connection pool it draws on: each concurrent check is
  one read and, in the PostgreSQL adapter, one transaction. A sixteen-core host
  with a pool of ten would have failed on the pool. The default is four, and the
  option says it must not exceed the pool.

### From CodeRabbit

Seven findings over 48 reviewed files. Five were correct and are fixed; two are
answered here.

- **An erased id could be claimed again, and the two adapters disagreed about
  it.** This is the one worth the whole review. A tombstone is written once and
  says the record with that id existed and is gone; storing a new record under
  the same id makes that a permanent, undeletable assertion about a record that
  is there. Worse, erasing the *second* record then violated the tombstone
  table's primary key, so PostgreSQL raised a `Postgrex.Error` out of a function
  documented to answer in four ways — while the in-memory store silently
  overwrote the first tombstone. Two adapters disagreeing is exactly what the
  conformance suite exists to catch and did not, because no check reused an
  erased id. `put_submission/2` now refuses with `{:conflict, :erased}` while
  holding the id's own lock, both adapters implement it, and a sixty-third check
  asserts it.
- **`:kinds` accepted a duplicate**, so `kinds: [:subject, :subject]` counted
  every reference twice and reported every orphan twice. Deduplicated rather
  than refused: a caller who named a kind twice has said one thing twice.
- **`docs/design.md` §5 still led with "Verification is a stream"** above a
  paragraph correcting it to keyset paging, and both READMEs repeated it.
- **The PostgreSQL README still listed tombstones as reserved for a later
  milestone** and its migration example still pinned version 2.

**Answered rather than fixed:** two findings asked for the ADRs' `Status:
accepted` to become `proposed`, or for the date to be corrected, on the reading
that the date is in the future. It is today's date, and it matches the
convention every ADR in `docs/adr/` uses. Nothing changed.

## Verification

Core: 1186 tests, 249 doctests, 4 properties, 99.8% coverage, clean Dialyzer,
zero runtime dependencies. `eh_surveys_postgres`: 132 tests and 3 doctests on
PostgreSQL 16 **and** 18, including the now 63-check contract suite, which the
core's in-memory adapter also passes. `eh_surveys_web`: 49 tests and 4
doctests, clean Dialyzer, no new route. 56 canon and 30 flow vectors green;
core-only, conformance, vector-coverage freshness and scheme-only neutrality
all pass.

Commands: `MIX_ENV=test mix gates` in all three packages,
`scripts/core-only.sh`, `scripts/conformance.sh`,
`python3 scripts/vector-coverage.py --check`,
`NEUTRALITY_NAMES_UNCHECKED=1 scripts/neutrality.sh`, `scripts/web.sh`, and
`scripts/postgres.sh` against both database versions. Local runs use Elixir
1.18.4 / OTP 28. All three packages' gates and both database versions were
re-run after each round of fixes; CI has not been run remotely.

Direct SQL, under a downgraded application role in one transaction: `DELETE`
of a sealed record and of its child rows is refused with a check violation, and
`DELETE` of a `:plain` record and its children succeeds — which is the whole of
the permission an erasure needs. `UPDATE`, `DELETE` and `TRUNCATE` of a
tombstone are refused.

CodeRabbit ran after explicit M20 disclosure authorization.
