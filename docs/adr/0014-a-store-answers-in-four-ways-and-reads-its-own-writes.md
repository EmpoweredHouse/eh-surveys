# 0014 — A store answers in four ways, and reads its own writes

Date: 2026-09-09 · Status: accepted · Concerns `M17`

## Context

`docs/design.md` §2.1 offers a host three levels of involvement, the third of
which is "implement `EhSurveys.Store`" and get "anything; the behaviour's
contract has a shared test suite". M16 put the immutability rules in the
schema. What was missing was the contract itself: which operations exist, what
each one answers, and what a second implementation would have to do to be one.

Three questions had no settled answer, and each of them decides something a
caller cannot work around later.

**What does a refusal look like?** A caller retrying a write has to tell "there
is no such thing" from "there is, and somebody else got there first" from "what
you gave me is not a definition". Collapsing any two produces a retry loop that
either never terminates or gives up on the case that would have worked.

**Is a returned value the one that was handed in?** Rows collapse differences a
struct can carry: an edge with `guard: nil` and one with no `:guard` key are
the same edge, and a moment at second precision and the same moment at
microsecond precision are the same moment. A caller that assumes otherwise
compares two definitions and concludes they differ.

**Which of two records under one id is the record?** A host mints the
identifiers, so a retry, a redelivery and a genuine collision all arrive as the
same id twice.

## Decision

**Four outcomes and nothing else.** `{:ok, value}` (or `:ok`), `{:error,
:not_found}`, `{:error, {:conflict, reason}}` from a closed list of seven
reasons, and `{:error, {:validation, errors}}` carrying the changeset-shaped
list the rest of the library uses. **Nothing raises for data**: a malformed row,
a scope naming an unknown atom, a classification the running code no longer
has, a field type that cannot be read back, a byte a `text` column will not
hold — all validation errors. `EhSurveys.Store.outcome?/1` decides the
question, and the conformance suite checks every result of every call against
it, because an undocumented return value cannot be caught by reading.

**A write returns what the next read returns**, and an implementation is
expected to read the write back rather than predict it. That makes the
normalisation visible instead of surprising, and for a sealed record the
read-back re-encodes the projection and compares it to the stored bytes — so a
value the column could not carry exactly is refused at the write rather than
discovered by whoever reads next.

**Idempotency is decided over content.** The same id with the same content is
`{:ok, stored}` and writes nothing; the same id with different content is
`{:conflict, :content_differs}`. Sameness is the normalised row set, so it
holds at `:plain`, where there are no bytes to compare. Two different records
under one id is the one thing that must never be resolved by guessing.

**Drafts are a separate behaviour.** A record is immutable, pinned and
digestible; a draft changes on nearly every interaction and has a TTL. A host
may reasonably store them in different places, and one behaviour covering both
would force a single answer. `EhSurveys.DraftStore` carries a `lock_version`
token: `update_draft/2` writes only if the stored version still matches, and
answers `{:conflict, :stale}` otherwise. Merging two devices' answers to one
question is a product decision, so the library reloads and refuses rather than
choosing. `EhSurveys.Draft` gained the field, beside `:id`, for the same reason
`:id` is there: it is assigned by whatever stores the draft.

**`withdraw_submission/2` is a store operation.**
`EhSurveys.Policy.withdraw/2` decides which of the two shapes a withdrawal
takes and says persisting it is the store's job; this is the `:plain` half. At
`:sealed` and above it answers `{:conflict, :sealed_record}`, which is how the
"sealed rows are never updated" invariant becomes a documented outcome rather
than a rule somebody remembers.

**The suite ships in the library and runs against two unrelated adapters.**
`EhSurveys.Store.Conformance` is in `lib/`, not in the library's own tests,
because a host has to be able to run it. It runs against the optional
PostgreSQL adapter and against a small in-memory one that shares nothing with
it — no SQL, no transactions, no triggers. Anything only the first satisfies
would be PostgreSQL's guarantee rather than the behaviour's. The suite brings
its own host field type, because a shared suite that cannot prove a store
carries a type the library has never seen has not tested the extensibility
claim.

## The row shape is the library's, not the adapter's

`EhSurveys.Store.Definition`, `EhSurveys.Store.Submission` and
`EhSurveys.Store.Draft` map the structs to normalised rows and back, in the
core, with no dependencies. Two adapters cannot normalise a definition two
ways, and a store built on something other than PostgreSQL refuses the same
things a table would: an edge pointing at a question the definition does not
declare, a guard outside the grammar, an edge attribute the library does not
know. Reconstruction of a record's question snapshot comes from the pinned
definition and the path, per ADR 0012, and a supplied snapshot that disagrees
is rejected.

`EhSurveys.Submission.load/1` is the third and last way a record comes into
existence, after `complete/2` and `correct/3`. It checks the biconditionals of
§6.4.2, §6.6.3 and §6.6.4, then re-encodes and compares to the stored bytes and
verifies the digest against those bytes — never against the reconstruction,
which §8.2 forbids. A record naming a digest algorithm this release cannot
compute still loads: §7.5 makes adding one additive, and an older release must
say "this cannot be checked here" rather than "this record is broken".

## Two limits that came out of the schema

**A stored record names its flow specification at every level.**
`submissions.flow_version` is `NOT NULL` by M16's design, and
`EhSurveys.Submission.complete/2` requires one only from `:sealed` up, because
§6.3 puts it in the payload. Read the other way, that clause is the reason to
require it: a `:plain` record has no bytes to be self-describing, so the column
is the only place its path can say what produced it, and §11.3 obliges a reader
to apply the version the record names. A record with no flow version is a
validation error rather than a null column. The frozen SQL was not touched.

**`jsonb` numbers are encoded by the adapter, not by the driver.** PostgreSQL
parses a `jsonb` number into `numeric` and prints it back without the exponent,
so `1.0e10` returns as `10000000000` — an integer, which §3.2 encodes
differently from the §3.3 decimal the record was sealed with.
`EhSurveys.Postgres.Json` writes floats in plain decimal notation, and reads
`jsonb` columns as `text` so that neither direction depends on which extensions
the host's Postgrex type module happens to carry.

## Consequences

Publication is a store operation rather than a write of a definition somebody
published in memory: `publish_definition/3` reads, analyses and freezes the
draft in one transaction holding its lock, which is what ADR 0012 asked for.
Row locks alone were not enough, because a version that does not exist cannot
be locked, so definition writes also take a transaction advisory lock keyed by
schema, slug and version, and record writes one keyed by id.

`M18` puts `Access.authorize/2` in front of these functions; nothing here is
guarded, and a store that decided permissions would be a second authorisation
model in a library that owns no identity. `M35` reads answers back through the
same tables and will need filters, paging and the superseded-record rule, none
of which is here. `M20` still owes the erasure reconciliation before any
destructive storage operation exists: `withdraw_submission/2` changes a state,
and nothing in this milestone deletes a record.
