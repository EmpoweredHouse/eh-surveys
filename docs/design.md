# Design reference

What a builder needs that is not in the specifications. The specifications
(`spec/`) are normative and frozen; this document is design intent and may be
revised, with a decision record when it is.

Invariants that must never be broken are in `CLAUDE.md`. Read that first.

---

## 0. What this library is for

A survey engine, and three things it is for:

- **templates** — authoring definitions, versioning them, and freezing a
  published version so that a historical answer never changes meaning;
- **answers** — filling a definition under a recorded graph traversal, and
  reading the results back, counts included (§2.7);
- **signing** — an optional ladder of evidentiary guarantees over the resulting
  record, declared per definition rather than per application (§1).

The third is a ladder a consumer opts into, not a property of the product, and
its free rungs need no package at all (ADR 0018).

This is stated because the library began as the reusable half of an application
with a fixed functional scope, and covering that scope completely was never the
goal. With the boundary unwritten, the plan absorbed that application's
remaining requirements one milestone at a time — a PDF backend, a
supervised-device session, a per-subject obligation schedule — each looking like
diligence when it was added. ADR 0016 retired them and records the mechanism.

What the host owns stays the host's: identity (§3), transport (§4),
supervision, background work, presentation, and the shape of any document it
produces. Every entry on that list is something a host has already solved before
it reaches for a survey library.

Two questions decide a proposed capability. The second exists because the first
catches a medium and misses a deliverable:

- would this be the right shape for the third consumer, who has a good network
  and no tablet? (ADR 0006)
- does that consumer need it to **use** the library, or to **build their
  product**? If the second: an example or a guide. (ADR 0016)

---

## 1. The assurance ladder

Five levels, declared **per definition** — not per application. One application
legitimately runs a `plain` satisfaction survey beside a `signed` consent.

| Level | Adds | Proves | External service | Cost per document |
|---|---|---|---|---|
| `:plain` | nothing | an answer is stored | none | zero |
| `:sealed` | canonical bytes, tagged digest, append-only, immutable versions | the content has not changed since it was recorded | none | zero |
| `:signed` | a captured signature with `signer_role` and `identity_method` | a declaration of intent, attributable through the host's identity process | none | zero |
| `:timestamped` | an RFC 3161 token over the digest, with archived certificate chain | the content existed no later than a stated moment, within a stated tolerance — and **not** that the authority was in good standing at that moment; a legal presumption where the authority is a qualified one, and ordering evidence otherwise | a timestamp authority | **non-zero** |
| `:qualified` | a qualified electronic signature | written form under eIDAS | a trust provider | non-zero, **seam only and refused at publication** (§6, ADR 0039) |

`:plain` through `:signed` are entirely free, and entirely in the core: nothing
about signing is an optional package (ADR 0018). Only the top two cost money, and
neither is in the core — `:timestamped` is one optional package, `:qualified` a
documented seam.

### 1.1 What each level does *not* prove

Belongs near the top of the README, not in an appendix.

| Question | Answered by |
|---|---|
| Has the content changed since it was recorded? | the digest — `:sealed` |
| Is the document antedated? | a third-party timestamp — `:timestamped`. Nothing below it. |
| Did this specific person draw this signature? | **nothing this library collects.** |
| Was that person there at all? | **the host's identity process.** Not the library. |

Two things the top rung does not prove either, and both are properties of RFC
3161 rather than of this library.

**The moment is a moment plus a tolerance, or a moment with no stated tolerance
at all.** A token states its `genTime` **and** an `accuracy`, and an authority
may state no accuracy — the public one `M29` measured against states none. So
"no later than a stated moment" means no later than `genTime` plus whatever
tolerance the token carries, and where it carries none the only bound is the
authority's own policy. A reader that reported `genTime` as exact would be
claiming a precision the token declined to.

**The presumption is the authority's, not the protocol's.** The protocol is
free: a token from a free authority verifies through exactly the same checks,
and `M29` verified one. What a paid authority sells is a trust anchor a future
reader will accept and an undertaking to exist when the record is finally
disputed — and the free authority `M29` used runs its own root, which is in no
operating-system trust store. Below a qualified provider the rung buys ordering
evidence rather than a presumption, which is a legitimate thing to want and a
different thing to claim. The library names no provider and recommends none.
ADR 0030 records both measurements.

**It does not prove the authority was in good standing at that moment.** A
token binds a digest to a `genTime` and a signer; it says nothing about whether
that signer's certificate had been revoked before it expired. **A revocation
list consulted later cannot settle it either**, and the reason is worth stating
precisely rather than as folklore: a CRL speaks for the moment it was issued,
and RFC 5280 §5 permits a CA to drop an entry once the certificate it names has
expired. So a later CRL that lists the certificate proves it *was* revoked,
while one that does not list it proves nothing at all — which is the direction
that matters here. Only evidence captured at the moment of stamping settles it,
which is what the long-term validation profiles archive and what this library
does not: capturing it is an HTTP fetch, and transport is not the library's
(§4). So the rung is what it is, said out loud rather than implied, and ADR 0031
records the decision, why the alternative was refused, and the three things a
host that needs the stronger claim does instead — the first of which is buying
from an authority whose own undertaking is the presumption.

A perfect digest over a fabricated record is a perfect proof of a fabrication.
Which is why `identity_method` is required with **no default**: a library cannot
supply a process, but it can refuse to let the field be forgotten. That
requirement holds at **every** level, not only from `:signed` up — this sentence
said "at `:signed` and above" until `M21` corrected it against the
implementation, which has required it everywhere since `M11`. `canon-v1` §6.1
lists the member as `string` rather than `string | null` and §6.1.1 makes all
fifteen always present, so a `:sealed` record cannot omit it either; the column
is `NOT NULL`, and `EhSurveys.Grant` enforces it through `@enforce_keys`. The
level is where the argument bites hardest, not where the requirement stops.

### 1.2 Implementation

`EhSurveys.Assurance` owns the levels and what each requires. Behaviour by level:

- `:plain` — answers stored as ordinary data, no canonical bytes, updates permitted.
- `:sealed` — canonicalise, digest, refuse mutation. OTP only.
- `:signed` — additionally requires a satisfied signature field, a `signer_role`
  and an `identity_method`. One record carries **one** `signer_role`, because
  `canon-v1` §6.1 has one and the payload is frozen: more than one signatory to a
  document is a `canon-v2` question with its own vector set, not a milestone.
  The signature is a property of the **form** and is checked at publication —
  the definition must declare a `signature` question whose gate is `:blocking`,
  the only gate a route cannot pass unanswered. `signer_role` is a property of
  the **fill** and is checked at completion. It does not follow that every
  `:signed` record carries ink: a form whose blocking consent routes a
  declination to a terminal never reaches the signature, and that record is one
  the library must be able to make. ADR 0027 records why each half is checked
  where it is.
- `:timestamped` — additionally requires a configured timestamp client, **checked
  at `publish/1`, never at completion.** Discovering a missing configuration while
  someone waits at a desk is the wrong time. Checked, from `M30`, against the
  contract as well as against `nil`: `EhSurveys.Timestamp.Client` is one
  callback, `EhSurveys.Config.usable?/2` asks whether the configured module
  implements it, and `publish/2` tells "configure it" apart from "that is not a
  client" because the two send a reader to different files.

  `complete/2` never contacts an authority, and cannot: the token is taken over
  the digest completion produces, so the digest has to exist first. **Every
  `:timestamped` record is therefore unstamped for an interval** — a short one
  when the authority answers and a long one when it does not, and the same
  interval either way as far as the record is concerned. That state is named
  (`EhSurveys.Timestamp.Candidate`) and enumerable
  (`EhSurveys.Store.list_unstamped/3`) rather than implied to be impossible;
  which records to stamp and when is the host's worker, exactly as `Policy`
  answers staleness for a record the host selected. The token and its archived
  chain are a row beside the record — `EhSurveys.Timestamp`, §2.2 — and
  re-stamping is that append again, which buys a second authority's
  independent assertion and does not extend the earlier one's moment.
  ADR 0030 and ADR 0031.

The canonicaliser, integrity functions and ink geometry stay **in core** even
though only `:sealed`+ invoke them: they are dependency-free and small, and
hiding them behind a package boundary would mean the free tier's most useful
capability needs an install.

### 1.3 Moving between levels

Raising a level is allowed on a new definition version; existing records keep
theirs, and `Assurance.below_current/2` lists which are behind. Lowering is
allowed and warns at publish. **Retroactive sealing is impossible** — you cannot
digest bytes you never canonicalised — and that belongs in the getting-started
guide, not a footnote, because it looks reversible and is not.

### 1.4 Assurance and the legal gate are orthogonal

Two different questions, and conflating them is a real bug. `assurance` is what
the library **provides**; `signature_required` is what the document's governing
rule **requires** — one field, taking `:none`, `:electronic`, `:handwritten` or
`:wet_ink` (`docs/adr/0007`, which settled a disagreement between this section
and §2.2). `Assurance.satisfies?/2` is the check, at publish and again at
completion, at the store and at the API. A `:plain` survey passes trivially; a
document demanding a signature cannot be honoured below `:signed`; and a
wet-ink-only document fails at every level, because the requirement is physical
and a library that accepted it would be implying it had met it.

That covers the case an author **declared**. The case nobody declared — a form
holding a `consent` or a `signature` question, stored at `:plain`, which proves
nothing about what it holds and cannot be sealed afterwards (§1.3) — is a
publish-time **warning** and never a refusal. The library cannot know what a
form is for, and a satisfaction survey asking for consent to be contacted is a
real and correct `:plain` form. The signal is structural rather than `kind`,
and the message says what is observable and asserts no legal conclusion. ADR
0027 records the predicate.

---

## 2. Persistence

### 2.1 What the library owns

No embedded or internal database. One database — the host's — and the library is
a tenant in it. Four reasons, all of which bite in production: the host must be
able to join its own data to ours; transactions must span both; two backup and
restore paths for records retained for decades means the second is never tested;
and two things to operate for one feature of the host's system.

Three levels of involvement:

| You want | You configure | You get |
|---|---|---|
| the engine only | **nothing** | structs and functions; store answers however you like |
| the engine plus persistence | a `Repo`, one migration | library-owned tables in your database, with the guarantees |
| your own storage | implement `EhSurveys.Store` | anything; the behaviour's contract has a shared test suite |

M17 implements all three rows. `EhSurveys.Store` and `EhSurveys.DraftStore` are
the contracts, `EhSurveys.Postgres.Store` is the implementation over the M16
tables, and `EhSurveys.Store.Conformance` is the shared suite — shipped in the
core so a host can run it, and run against the PostgreSQL adapter and an
unrelated in-memory one so that what it asserts is the behaviour's rather than
one database's. ADR 0014 records the contract: four outcomes and nothing else,
nothing raising for data, a write returning what the next read returns,
idempotency decided over content, and drafts in their own behaviour with an
optimistic version token.

Drafts are a separate behaviour because a draft is not a record (§2.4), and
because a host may reasonably keep transient state somewhere other than the
append-only tables.

The host supplies the `Repo`; **the library never starts a connection pool.** A
library that opens its own gives the host two connection budgets and two
transaction scopes, and the bug that follows is always the same. That `Repo` is
all the adapter takes from Ecto, beside the migration runner: there are no Ecto
schemas and no changesets in `eh_surveys_postgres`, because the mapping is in
the core and shared by every adapter. ADR 0025 says why.

Versioned migrations the library continues to own, not a one-shot generator:

```elixir
def up,   do: EhSurveys.Migration.up(version: 1, prefix: "public")
def down, do: EhSurveys.Migration.down(version: 0, prefix: "public")
```

A generated file the host then owns means the library can never ship a schema
change. A configurable Postgres schema `prefix` (default `public`) makes "these
tables are not mine" legible, lets `GRANT`/`REVOKE` work at schema granularity,
and is the mechanism schema-per-tenant hosts already use.

### 2.2 The decision: a normalised schema is the record

The pure definition carries `questions`, `entry` and ordered `edges` before
storage exists. Publication derives graph metadata from those questions and
checks the whole definition; an empty draft cannot publish. Its internal d2
checksum includes that content (ADR 0010).

**Structure lives in tables. `jsonb` is confined to the five places in §2.4.**
No row holds a whole survey, and no row holds a whole response.

The canonical bytes are a **separate, additional artifact** rather than the
record. They exist only at `:sealed`+, are written in the same transaction from
the same in-memory struct, and are never read to reconstruct anything.

M16 implements this in the optional `eh_surveys_postgres` package. Physical
names start with `eh_surveys_`; the host supplies both the existing PostgreSQL
schema and Repo. Migration targets are 1 (installed) and 0 (absent). Removing
version 1 refuses any nonempty data table. ADR 0012 records the reconciliation
with the implemented core structs and the full schema is in the versioned SQL.

```
definitions       id · slug · version · status · kind · assurance
                  signature_required · validity_days · retention_years
                  entry_key · published_at · published_by · checksum
sections          definition_id · position · title · description
questions         definition_id · key · position · section_position · type
                  label · hint · gate · config jsonb · options_present
question_options  definition_id · question_key · kind (choice/row)
                  position · value · label
flow_edges        definition_id · from_key · position · to_key OR terminal · guard jsonb
flow_edge_deps    definition_id · from_key · edge_position · question_key

submissions       id (opaque text) · definition_id · definition_slug · definition_version
                  assurance · state · storage_state (building/finalized)
                  subject_ref · operator_ref · device_ref · scope bytea · channel
                  signer_role · identity_method · submitted_at · received_at
                  supersedes_id · superseded_reason
                  signed_payload bytea · canon_version · flow_version
submission_hashes submission_id · algo · digest bytea · computed_at
answers           submission_id · definition_id · question_key · question_type
                  value jsonb · generated value_text/value_number/value_bool/value_date
answer_selections submission_id · definition_id · question_key · position · option_value
submission_path   submission_id · definition_id · position · question_key · edge_position · outcome
submission_ink    submission_id · definition_id · question_key · strokes jsonb · w · h · captured_with
drafts            id · definition_id · subject_ref · operator_ref · device_ref
                  scope bytea · state jsonb · lock_version · started_at · updated_at · expires_at
```

Built-in option arrays are reconstructed from ordered option rows, not duplicated
in config. Grid rows and columns use separate option kinds. Scope is opaque host
metadata: a nullable, deterministic, version-tagged ETF map envelope, and
`EhSurveys.Store.Scope` is that codec — an `ehs1` tag, `:deterministic` term
format so two equal maps are equal bytes, a data-only allow-list on the way in
and `:safe` decoding on the way out. Equality is over the whole scope;
arbitrary host keys are not a library query language. No survey structure or
response is hidden in this binary column, and no sixth JSONB location is added.

`sections` and `questions.section_position` carry the page grouping M36
introduced. A section is `title` and `description` in a positioned row; a
question names one by that position, which is the section's identity because a
section has no key; and the questions of one section must form a run no guard
interrupts, checked when the graph is compiled and therefore at publication. A
section decides how many questions a renderer may show at once and **nothing
about the record**: `canon-v1` §6.5 is exhaustive about what a payload holds for
a question and §6.1.1 freezes the fifteen members, so text a respondent must be
able to prove they read is a `statement` node rather than a heading (ADR 0026).

One column M16 provided is still written as null and read as nothing, because
the core has no field for it: `submission_ink.captured_with` describes the
equipment rather than the geometry, which `canon-v1` §6.7 keeps out of the
payload.

A field type says how it is stored, rather than a store guessing:
`EhSurveys.FieldType.config/1` is the inverse of the type module's
`from_config/1`, and `EhSurveys.Store.Definition` checks that inverse on every
write rather than trusting it. ADR 0013 records why, including what a compiled
`Regex` inside a hashed definition turned out to cost.

Invitations came with M18 and tombstones with M20; optional answer_facts are
still reserved. No requirements table is reserved: ADR 0016 retired the
obligations model, and `EhSurveys.Policy` already answers whether a record the
host selected has gone stale.

```
submission_timestamps  submission_id · token_digest · digest · token bytea
                       anchors bytea · certificates bytea · gen_time · stamped_at
```

**A timestamp is two things to store rather than one**, which is what `M29`
established: a stored RFC 3161 token is not verifiable on its own, because the
certificate it was signed under expires and the trust anchor is never inside
the token. So M30's version 5 holds the token *and* the archived chain, in one
row beside the record, written in one transaction — `anchors` separate from
`certificates`, because an anchor is trusted and a certificate is merely
believed, and collapsing them would make an archived intermediate a trust
anchor by accident.

Both certificate columns are `bytea` rather than a certificate relation with a
join, and both hold a version-tagged, length-prefixed concatenation that
`EhSurveys.Store.Chain` reads. The relation would store each shared certificate
once, which is the argument for it; what decided against it is that a row
saying "this token was verified against exactly these bytes" is a record of a
fact, while a normalised store plus a join is an optimisation the same fact can
be reassembled from — and a chain that can be reassembled can be reassembled
wrongly. It is §6.2's reasoning about `assurance` again: a record states its
own terms. Neither shape is `jsonb`, so §2.4's five places are unaffected, and
the codec is not `EhSurveys.Store.Scope` because a format that can only produce
a list of binaries can refuse more than a general term format. ADR 0030 and
ADR 0031.

The row's primary key is the record's id and the **token's own digest**, which
makes storing a token the store already has idempotent and a re-stamp a second
row. Everything else a token asserts — its policy, its serial, its accuracy,
the text its `genTime` was written as — stays inside the token, where its
signature covers it; `gen_time` is the one projection, and it is there because
ordering and indexing are what a column is for.


Four things this buys that a `schema jsonb` column cannot: referential integrity
for free, so an edge pointing at a non-existent question is impossible rather
than merely detected; partial edits without read-modify-write, which matters
because a builder UI renames one label at a time; querying across definitions,
which a regulated host needs the week a rule changes; and `questions.key` as
**cross-version question identity**, which is what makes analytics across
versions and graph-aware delta-fill possible at all (§4.2).

`answers.value` is `jsonb` because answer values are genuinely heterogeneous, but
the **generated** typed columns give `AVG(value_number)` and B-tree indexes back
at no write-time cost. That is what makes normalisation pay rather than merely
look tidy.

`submission_hashes` is a relation from the first migration: over a decades-long
retention you will add a second digest over the same immutable bytes, and you
cannot add a table to rows you are forbidden to touch.

### 2.3 Append-only

Parent and content triggers lock old and new owners and reject writes involving
published definitions or finalized sealed submissions, including inserts and
child reassignment. Statement triggers also reject TRUNCATE. The application
role is a non-owner; migrations grant no blanket permissions or role exemptions.
DDL and trigger management belong only to a trusted deployment role.

A submission is built and finalized within one transaction. Deferred constraints
refuse an unfinished commit, and sealed finalization requires bytes and hashes.
After finalization its content is immutable; new digest algorithms may append
hash rows for the same immutable bytes. ADR 0012 documents the concurrent
invisible-parent case that an ordinary FK does not prevent.

M17 holds the definition's lock before loading and analysing the draft, and
publishes in that transaction. `EhSurveys.Submission.load/1` is where canonical
agreement is verified: rebuilding a stored record re-encodes its projection,
compares that to the stored bytes, and verifies the digest against the **stored**
bytes rather than the reconstruction (§8.2). A record naming an algorithm this
release cannot compute still loads, and says it cannot be checked.

The one mutation a stored record permits is a `:plain` withdrawal, which
`EhSurveys.Store.withdraw_submission/2` performs and refuses above `:plain`.
Nothing in M17 deletes a record; §2.6's contradiction is still M20's to resolve
before a destructive operation exists.

### 2.4 Every place `jsonb` is permitted

Exhaustive. Reject a new `jsonb` column that is not one of these.

| Column | Why it is not structure |
|---|---|
| `questions.config` | the type-specific tail; columns for the union of all types would be thirty mostly-null columns **and** would make a host-registered field type need a library migration |
| `flow_edges.guard` | an expression tree, with nothing to query across guards. The one queryable part — which questions it depends on — is extracted to `flow_edge_deps` as rows, so integrity is a foreign key |
| `answers.value` | genuinely heterogeneous; the generated columns give SQL back |
| `submission_ink.strokes` | coordinate pairs; opaque, written once, read whole |
| `drafts.state` | transient in-progress state with a TTL — answers, outcomes and any signature geometry — written on almost every interaction, never queried across rows. It becomes structure at completion, which is when it is converted and the draft row deleted |

The rule underneath all five: **`jsonb` is for data the database has no reason to
understand.**

### 2.5 No foreign keys into the host's schema

`subject_ref` is a plain column, not a reference. That is what makes the library
reusable and it costs real integrity, so rather than pretend otherwise: a host
**may** add its own constraint and the library will not fight it;
`mix eh_surveys.orphans` reports references that no longer resolve; and a
`DefinitionSource` behaviour resolves definitions from the tables, from the
compiled registry of DSL-authored forms, or both. M17 provides the table half —
`EhSurveys.Store.fetch_published_definition/2` — and `M19` resolves a
definition through it and nothing else: `EhSurveys.Fill` reads the published
version from the configured store, so a host that wants a compiled registry
implements `EhSurveys.Store` over it rather than the library growing a second
seam to combine two.

`M20` supplies the other half of the promise. **Whether a reference still
resolves is a question only the host can answer**, so `EhSurveys.References` is
an explicit seam: the library hands over a batch of `subject_ref`,
`operator_ref` or `device_ref` values and is told which of them are still
known. It never reads a host table and never guesses the shape of a session.
An orphan report is the audit trail of an unlinking (§2.6) as much as it is a
report of a bad deployment, which is why it counts rows per reference and reads
no answer.

### 2.6 Erasure against an append-only store

The one place two obligations point in opposite directions, and the resolution
is ADR 0022. **You cannot redact a sealed record** — altering the content breaks
the digest, destroying the property the record exists for — so erasure is not
redaction. What this section said before was that erasure therefore *deletes the
row*, which was an operation the schema has never permitted: the append-only
triggers refuse `DELETE` on a finalized row above `:plain`, and have since M16.

**`Erasure.erase/2` refuses a record from `:sealed` up, and the library supports
erasure at `:plain`.** At `:plain` there are no bytes and no digest, so deleting
the record destroys no proof; `Erasure.execute/2` removes it and its children and
writes a tombstone — the definition reference, the timestamps and the ground —
in one transaction, behind `{:erase, id}` (§3).

The refusal is **not** justified by the storage model. A system may not answer an
erasure request with its own schema, and ADR 0022 records the guidance that says
so along with the three moves that are actually open to a host: **unlink** —
delete the mapping from `subject_ref` to the person, which lives in the host's
tables and never in these (§3), leaving a record naming a token nobody can
resolve, with `mix eh_surveys.orphans` as the audit of it; **wait, with a date**,
which is the statutory case below; or **decide, and act with the database
owner's authority**, where the controller has determined the erasure right
prevails. The last of those is deliberately not reachable from the application
role, because a store whose request handler can delete sealed rows has no sealed
rows.

A definition may declare `retention: {:statutory, years}`, and `erase/2` then
**refuses with a reason** rather than silently complying — because where a
retention obligation overrides an erasure right, refusing is the correct answer
and the host needs it in writing, with the date it lapses.

### 2.7 Reading answers back

Storing answers and being able to read them are not the same deliverable, and
until `M35` was added only the first was planned. The normalised schema makes
`SELECT` possible; possible is not the same as offered, and a host left to write
its own aggregate queries will get the superseded-record rule wrong.

Two surfaces over the same functions, because the host's own reporting is Elixir
and the host's dashboard is not:

```elixir
Results.submissions(slug, filters, opts)  :: {:ok, page}
Results.submission(id, opts)              :: {:ok, record}
Results.answers(slug, filters, opts)      :: {:ok, page}    # one row per answer
Results.tally(slug, filters, opts)        :: {:ok, tally}   # counts, §2.7.1
Results.stream(slug, filters, opts)       :: {:ok, Enumerable.t}
```

`opts` rather than a grant, because the library asks and the host answers (§3):
a caller handing in a grant would be a caller that had authorised itself. It
carries `:store`, the `:context` for `Access.authorize/2` and the
implementation's own options, exactly as `Authoring` and `Fill` take them. ADR
0024 records the correction, and why `stream/3` answers `{:ok, …}` rather than
the enumerable itself.

`GET /definitions/:slug/submissions`, `GET /submissions/:id`,
`GET /definitions/:slug/answers` and `GET /definitions/:slug/tally` are those
functions and nothing else — the JSON API adds no capability the Elixir API
lacks, which is what keeps the two from diverging. Every call goes through
`Access.authorize/2`: `{:read, slug}` for a page, a tally or a stream, and
`{:read, id}` for one record. There is no unauthenticated read path, because
there is no authentication here at all (§3), and **both shipped adapters refuse
`:read`** — no shipped configuration reads anybody's answers.

**Filters are columns, not a query language.** Definition version, date range,
state, `subject_ref`, `scope`, the question keys reported on, and equality or
range on a question key resolved through the generated typed columns. A host
needing more writes SQL against tables it can see; a query language in a
library is a second database with a worse optimiser. A filter the library does
not know is refused rather than dropped: one that is ignored widens the read,
and the answer is a plausible page of the wrong rows.

**A read is scoped by the grant, and widening it is written by hand.** A grant
carrying a scope fixes it and a `:scope` filter is then refused; a grant
carrying none reads the records that carry none; `scope: :any` reads across
every scope and only an unscoped grant may ask. A record outside the scope is
`:not_found` rather than a refusal, because "it exists, but not for you" is the
disclosure isolation exists to prevent. ADR 0024 records why the convenient
reading — an unscoped grant reads everything — is the permissive default
`CLAUDE.md` forbids.

**A superseded record is excluded by default.** This is the consequential
decision and the reason this section exists at all: a correction writes a *new*
submission pointing at the old one (§2.3, `supersedes_id`), so the naive count of
rows double-counts every corrected response. The default is the current record
per correction chain; `include: :superseded` returns the chain, and the reader is
told which it asked for. Getting this backwards produces a report that is wrong
in a way nobody notices, because the number is plausible.

**Cross-version reads key on `questions.key`, never on `question_id`.** That is
what the stable key is for (§2.2). A result set spanning three versions of a
definition carries the version on each row, because a question whose label
changed is the same key and not the same question to a reader — and it carries
**no label at all**, for the same reason read forwards: a label belongs to a
version, so a row spanning three of them would be printing one of three.
`Results.submission/2` is the exception and the only place text is a fact
rather than a guess, because a record carries the snapshot that respondent
actually saw (`canon-v1` §6.5.1).

**An export is not a read, and asks its own action.**
`EhSurveys.Evidence.export/2` hands out one record's canonical bytes, its
digest and the projection a renderer draws from, so that a reader can check it
without this library at all (`canon-v1` §6.3, §6.5.1, §8.1) — and
`GET /submissions/:id/evidence` is that function over HTTP. It asks
`{:export_evidence, id}` **instead of** `{:read, id}` rather than as well as
it, so that no host has to grant a collection read in order to permit one
export; the grant's scope still applies, through the same comparison a named
read uses, and a record outside it is `:not_found`. ADR 0028 records the
decision, what the layout separates, and why an export may release what
`EhSurveys.Verification`'s sweep may not.

**An erasure removes a record from every read.** The library erases at `:plain`
and the row is gone (§2.6), so there is nothing to define and nothing to
special-case; the tombstone is not a read surface and has no route. Two
consequences are worth stating rather than discovering: a chain is erased newest
first, so a read never meets a hole in the middle of one, and erasing the
current record of a chain makes its predecessor current again — which is the
correct answer, since the correction is gone and what it corrected stands.

#### 2.7.1 Counting, and where it stops

*How many, and how many chose what* is the first question anyone asks of a
completed survey, so `tally/3` answers it: submissions matched; per question key,
how many were answered, skipped, refused and never presented; and per option,
how many selected it, in author-defined order. Same filters, same
authorization, same supersession default as every other read — which is the
point, because a double-counted correction is most dangerous in an aggregate and
least dangerous in a single record (ADR 0017).

The line is **counting versus computing**. Out of scope, and deliberately:
statistics beyond counts, charts, scheduled reports, a CSV writer and a query
language. The generated typed columns exist so that `AVG(value_number)` is the
host's one line of SQL (§2.2); `Results.stream/3` is what an export is built on,
and a CSV shape is a product decision that differs per host.

---

## 3. Identity and access

The library owns no authentication, no user entity, no sessions and no permission
model. Three concerns, separated:

| Concern | Question | Owner |
|---|---|---|
| authentication | who is this? | **entirely the host** |
| authorization | may this actor act? | the library **asks**, the host **answers** |
| attribution | what identity is recorded? | the host supplies it once, at draft open |

```elixir
@callback authorize(action, context) :: {:ok, EhSurveys.Grant.t()} | {:error, term()}
```

`action` is a library tuple, and there are ten — three about a definition,
`{:create_definition, slug}`, `{:edit_definition, slug}` and
`{:publish_definition, slug}`; and seven about a fill or a record,
`{:open_draft, slug}`, `{:continue_draft, id}`, `{:complete, id}`,
`{:correct, id}`, `{:read, id}`, `{:export_evidence, id}` and
`{:erase, id}` (§2.6).
**`context` is `term()` and the library never inspects it.** There is a test for
that: the whole suite passes with `context` set to an opaque term the library has
no clause for.

The three authoring actions are three rather than one for the reason `correct`
is not `complete`: creating a form, changing a draft of one, and freezing a
version everybody will answer are three authorities, and folding them forces
each host into whichever answer is wrong for it. There is deliberately no
action for **reading a definition back**: reads are §2.7's, with the filters,
the paging and the scope isolation a read path needs, and one added here would
have none of them. ADR 0021 records both.

**A `:read` reference is a slug or a record id, depending on what is being
read.** A page, a tally and a stream are reads of a definition's records and
have no record to name, so they name the slug — as `{:open_draft, slug}` does
while `{:continue_draft, id}` names a draft. One record names its own id. That
is not an eleventh action: ADR 0023 closed the set and ADR 0024 records this
reading. A host whose record ids are also valid slugs and needs to tell the two
apart should mint ones that are not.

**`{:erase, id}` is the tenth, and the only one added since.** Nothing about
permission to answer, revise or export implies permission to remove, and
erasure is the one irreversible operation here. Verification and orphan
reporting ask **nothing**: they name no fill and no actor, they are whole-store
sweeps a host runs from its own worker, and they return verdicts and reference
counts rather than answers. `EhSurveys.Fill.sweep/2` established that reading
and ADR 0023 records this one.

**`{:correct, id}` is separate from `{:complete, id}` because correcting is a
different authority from answering.** A respondent may generally submit and
generally may not revise a record after the fact; an operator may generally not
answer on someone's behalf and may well be the only party permitted to file a
correction. Folding the two into one action forces every host into whichever
answer is wrong for it, and the wrong answer is silent: a host that meant "the
respondent may fix a typo" gets "the respondent may supersede a signed record",
and finds out in a dispute. The library does not decide which is right — it
asks separately, which is the only thing that lets the host give two answers.

Correction supersedes rather than edits (§2.3), so an authorized correction is a
*write*, not a relaxation of append-only: nothing about `{:correct, id}` can make
a sealed row mutable.

```elixir
%EhSurveys.Grant{
  subject_ref: "u_8f3a" | nil,   # nil = anonymous, and that is legal
  operator_ref: "staff_7" | nil,
  identity_method: "oauth_google",
  scope: %{"tenant" => "acme"},
  one_per: :subject | :none | {:key, "sha256:..."}
}
```

`identity_method` is a **string**, not an atom: the record's is one
(`canon-v1` §6.1), and a grant carrying an atom would have to be stringified on
the way in — after which two different grants produce one record and reading it
back means turning a column into an atom. ADR 0015 records the correction to
the example this paragraph used to show.

**Anonymous stays legal, and a form may now say whether it is legal *here*.**
`EhSurveys.Definition` carries `subject_required` — `:required`, `:forbidden`
or `:either` — beside `signature_required` and meaning the same kind of thing:
what the form's own rule insists on, not what the library can prove. `:either`
is the default and is what every definition written before the member meant.
`publish/2` refuses `:forbidden` at `:signed` or above, which contradicts a
level that already demands a signatory; `Grant.check/2` refuses an anonymous
grant against `:required` and a named one against `:forbidden`.

The check is **presence and nothing else**, because the table above still holds
and the library still owns no identity: it sees whether a `subject_ref` is
there and sees nothing about whether it names anybody. It is recorded for the
reason `signature_required` is — a demand that is not written down is a demand
that gets forgotten, and one inside the checksum cannot be read two ways by two
hosts. It is not a security control. ADR 0040 prices the alternatives.

An externally-authenticated survey is then, in full: the host authenticates with
whatever it already uses and returns `subject_ref` and `identity_method`. The
library records it and never learns what the mechanism was. **This costs nothing
new** — `identity_method` was already required for the evidence tier, and now
does double duty.

**Anonymous is legal and mutually exclusive with the signed tiers.** A signature
whose signatory cannot be identified is not a documentary-form signature, so
permitting the combination would let a host believe it holds evidence it does not.

**One response per person, without knowing what a person is:** `one_per: :subject`
is a partial unique index; `{:key, digest}` lets the host supply an opaque dedup
key the library enforces while knowing nothing about it.

M18 resolves it into a `dedup_key` on the record and constrains it **per slug**,
because a person answers a form once rather than once per version of it. A
correction occupies no slot — the record it supersedes holds it, and a chain is
one response — which is also what stops a successor colliding with its own
predecessor. `one_per: :subject` requires a subject, since anonymously it would
produce no key and enforce nothing while looking as though it did.

**Invitations** are the one deliberate scope crossing, and the distinction is
precise: minting and validating a token is not distribution. A token is a
capability, not an identity. The library mints it, stores only its hash, and
enforces uses and expiry; **the host delivers it.** The line holds because the
library never learns a recipient's address.

**Fail closed.** With no `Access` implementation configured the default is
`Access.Deny` and every action is refused. Shipped: `Deny`, `Public`,
`Invitation`. Deliberately not shipped: anything session-based, which would mean
guessing the host's session shape — and a wrong guess inside an authorization
component is worse than no component.

Failing closed covers the adapter too, and ADR 0015 records what that costs to
mean: an answer that is not an outcome of the behaviour, and a grant the library
would not have built, are both **refusals** rather than crashes or passes. A
host adapter is ordinary host code and will one day return `nil` from a `case`
that missed a clause.

`Public` is narrower than its name: it grants opening, continuing and
completing a fill, and refuses everything else — correcting, reading,
exporting, and all three authoring actions. It refuses by **allow-list**, so an
action added to the vocabulary later is refused by it on the day it is added. Public
*filling in* is a decision hosts make; public reading of everybody's answers is
a different one that nobody makes by configuring something called `Public`.
Because it grants `continue_draft` with no authentication, a draft id is then
the only thing between one respondent and another's answers, so a host using it
must mint unguessable ids.

Invitations are stored as a tagged SHA-256 of a 32-byte CSPRNG token — a plain
digest rather than a password hash, because there is no low-entropy secret to
make expensive to guess. `EhSurveys.InvitationStore` is a third store
behaviour, and its `redeem/3` must be one atomic operation: two holders of a
one-use invitation both pass a check, and only one can win a conditional
update.

---

## 4. The extensibility shape

**A pure driver, not a plugin surface.** Five delivery behaviours would be a
plugin system nobody asked for; the cost of one is not the code that creates it,
it is that every future capability must then be expressed through it.

```elixir
Runner.start(definition, grant, opts)  :: {:ok, descriptor, state}
Runner.answer(state, key, raw)         :: {:ok, descriptor, state}
                                        | {:reprompt, errors, descriptor, state}
                                        | {:error, errors}
Runner.outcome(state, key, :skipped)   :: as above
Runner.sign(state, key, ink)           :: as above
Runner.complete(state, opts)           :: {:ok, submission}
```

Pure functions over an explicit state term. No processes, no I/O, no medium.
Every delivery mechanism is a **loop around it**: receive, call `answer/3`,
render the descriptor, send. Adding a medium is writing a loop.

**A transition never returns a record**, and `complete/2` is asked for. A
terminal reached makes a fill completable and the descriptor says so; sealing
it is a separate decision, because a review screen before submitting is the
ordinary shape of a form and because `canon-v1` §6.8.1's `submitted_at` is the
moment of completion rather than the moment of the last answer. ADR 0020
records the correction to the earlier sketch.

**There is no cursor.** Which question is being asked is derived from the
published version's analysed graph and the answers recorded so far, recomputed
every time — so a respondent who changes a branching answer reroutes without
anything having to be invalidated, and a node the new route no longer reaches
simply has no step. Its answer stays in the draft (§6.4.1 of `flow-v1`) and
completion prunes to the path.

**Going back is therefore a read, not a move.** §6.4.1 retains those answers
for "a respondent who changes a gating answer and returns", and returning asks
only which page to draw: `EhSurveys.Fill.page_at/3` recomputes the page for a
node already on the path and leaves the draft exactly where it was, so
`descriptor/2` afterwards answers what it answered before. Changing an answer
from there needs nothing new, because the paragraph above is already true. A
draft whose position was written *backwards* would either drop the retained
answers or claim a position it has answers beyond — and completion prunes to
the path, so the obvious implementation is the one that puts a record wrong.
ADR 0038.

`EhSurveys.Fill` is the same loop with the state in a store, addressed by the
draft's identifier: it is what a web request and a redelivered message use, and
it is what `eh_surveys_web`'s routes call.

**`{:reprompt, errors, ...}` is the outcome that makes conversational media
work.** A reply of "maybe" to a yes/no question is neither an answer nor an
error; the right response is to ask again. As an error, every adapter reinvents
re-prompting; as an answer, the record is corrupted. It cannot affect the path,
because the path records a node's *outcome*, not the attempts to obtain one.

The `FieldType` protocol has seven functions rather than six: `config/1` says
what `questions.config` holds, which is what makes a host type storable as well
as loadable (ADR 0013). A host adds a type with a struct, a `defimpl` and a
loader, and the loader may optionally declare where its option groups live so
that a recorded selection can reference an option the definition offered.

`EhSurveys.Channel` is one behaviour, three callbacks: `capabilities/0` (static
data — which field types the medium can present, whether it can capture
handwriting, any option ceiling), `normalize/2`, and an optional `render/2`.
`normalize/2` is what stops a combinatorial explosion: the `FieldType` protocol
keeps one `cast/2` per type and each medium supplies one normaliser, so *N × M*
becomes *N + M*.

**Transport stays out entirely.** No behaviour, no adapter, no socket. A
behaviour whose only implementations would live outside the library, for services
the library never talks to, buys nothing over a documented function to call.
What that rejects is a transport *behaviour*, not a router: the JSON API is
`eh_surveys_web`, one optional `Plug` router the host mounts in its own
endpoint, and the library still starts nothing (ADR 0019).

`EhSurveys.Descriptor.for(draft, position)` is the frontend contract: current
node or page, each field's type, label, hint, gate, options, **the type's
`config`** and value, validation errors keyed by field, a progress estimate, and
what to submit next. The `config` is emphasised because this list was wrong
without it until `M39`, and wrong in a way that cost nothing to state and
everything to omit: a `grid`'s `options` are its **columns**, so its rows — what
was asked — reached no renderer, and a `scale` kept its whole range there, so
`1..5` and `0..10` described one field. It is the type's whole config, because a
host type's config is opaque to this library and a subset would mean choosing,
for a type nobody here has seen, which half is presentation. ADR 0036.
Which nodes make a page is the definition's, through `EhSurveys.Section`, and
not the renderer's: `flow-v1` §10.2 permits a page "of nodes whose presentation
grouping matches" and says nothing about where the grouping comes from, so two
hosts of one form would otherwise group it two ways and version the grouping
nowhere. A section's title is presentation text and travels here with the
labels; it is not in the record, and text that must be provable is a `statement`
node (ADR 0026).
It takes the position as well as the draft because a draft does not know the
graph, and which question is being asked is the graph's answer (ADR 0020) —
and because a position is then the only thing that differs when the same draft
is described at an **earlier** page instead of the current one. **No markup, no CSS classes, no framework assumptions.** Its versioning
differs from the payload's and the difference matters: the descriptor is
presentation data under ordinary semver, the submitted payload is frozen forever.

`EhSurveys.Evidence.Bundle` is the other contract of this shape and obeys the
same sentence: it is one record as data — bytes, digest and a projection in
presentation order — with no markup, no classes and no framework in it. The
difference is what each is for and therefore what versions them: a descriptor
is presentation data for a fill in progress, and a bundle is a **finished
record**, so its projection carries the pinned snapshot the respondent saw
rather than the current definition's text (`canon-v1` §8.3). ADR 0016 retired
the HTML and PDF milestones onto that line: handing out the projection as data
satisfies the self-sufficiency claim, and markup would contradict that
sentence rather than extend it.

---

### 4.1 Author-defined order

The library does not randomize questions or answer options. Traversal follows
ordered definition edges and the existing guards; options retain author order.
There are no shuffle groups, per-fill permutations, random sources or shuffle
fields in the descriptor, definition or storage plan. This is a scope decision,
not a deferred milestone (ADR 0011). The canonical record still preserves the
actual presentation order, as canon-v1 requires.

### 4.2 Filling again

A form filled last year is filled again this year, often against a newer
version. `EhSurveys.Delta.between(previous, definition)` decides **which
answers may be reused**, and the answer is not "the ones we have".

`canon-v1` §6.5.1 puts the question text inside the payload so that a record
does not depend on the definition table being unaltered — the text is what
*that* respondent saw. So an answer carried into a question whose label, hint,
gate, options or type have moved would make the new record assert something
that did not happen, inside the guarantee that exists to prevent exactly that.
A carried answer therefore passes two independent gates: the five §6.5 members
equal, compared through the one projection a record is written with
(`EhSurveys.Question.snapshot/1`); and the previous value re-cast through the
new version's field type, because `config` is **not** in the payload and a
tightened rule moves no snapshot member. ADR 0029 records both, and what never
carries: an outcome, because a skip is an act rather than a value, and a
signature, at any level, because §1.2 makes the signature a property of the
form and the form is what changed.

**The delta decides answers; the graph decides the route.** There is no cursor
here either. `EhSurveys.Runner.start/3` takes the carried answers as a seed and
the position is recomputed every turn, so a carried branching answer reroutes
the fill, a node the old route never reached is asked if the new one reaches
it, and a carried answer the new route does not reach is pruned at completion —
which `flow-v1` §6.4.1 permits and §6.4.2 requires. A reachability analysis
inside the delta would also be wrong, because what is reachable depends on the
answers being seeded.

What stays out is choosing *which* record to delta from, which needs a host's
notion of a subject — the obligation model ADR 0016 retired — and deciding
whether a delta is warranted at all, which is `EhSurveys.Policy.review/3` for
staleness and the host's otherwise.

## 5. Writing it as Elixir

Two of these change the design, not only its expression.

**Dispatch on a struct through a protocol, not on an atom through a registry.** A
field is a struct per type; `EhSurveys.FieldType` is a protocol. A host adds a
type with a struct and a `defimpl` — no configuration, no registry entry. The one
unavoidable registry is loading, because a definition arrives from a database as
data: a small behaviour covers `from_row/1`, and everything downstream is
protocol dispatch.

**Immutable definitions make `:persistent_term` the right cache, with no
invalidation logic at all.** A published definition never changes: no TTL, no
versioned keys, no coherence bug possible. Reads are free, writes are expensive,
and writes happen only on publish. M14 keeps analysis and publication pure;
cache ownership, namespace and lifetime belong to the host/store integration
(ADR 0010). Document the caveat rather than discover it: a
write triggers a global scan, so publish is deliberately not a hot path.

**The fill's process belongs to the host, and the library supplies none.** A
supervised device wants a `GenServer` with an idle timeout, a web request already
has the process Phoenix gave it, and a chat host has a session of its own. So
`Runner` is pure functions over a state term (§4), the durable draft is a row
with `expires_at`, and a crash discarding in-memory state costs the respondent
nothing — which is a property of where the draft lives rather than of a process
we ship. The kiosk `GenServer` is worth writing once, in an example a host can
copy (ADR 0016).

**The completion pipeline is a `with`**, and errors are `{field, {message, opts}}`
— exactly the shape a changeset uses. So an Ecto adapter can supply
`to_changeset/1`, a Phoenix host renders errors in a form with no glue, hosts do
not learn our conventions, and the `opts` half lets messages be translated in the
*host's* domain. Core keeps zero dependencies and still speaks the ecosystem's
dialect.

**`@enforce_keys [:identity_method]`** turns "no default, this must be a
decision" from a validation rule into a construction guarantee.
**`@opaque t()` on `Submission`** means a host cannot hand-build one, so
`complete/2` is the only way a record comes into existence — worth having the
type system enforce, with Dialyzer already a gate.

**Canonicalisation returns iodata**, flattened once. It runs on every completion
over nested structure. Pattern-matched function heads per value type, not a
`case` on a tag, so each rule sits next to the clause it implements.

**Redaction is an `Inspect` implementation.** A submission or draft reaching a log
line or an error tracker would print health answers. `defimpl Inspect` redacts
`answers`, `ink` and `signed_payload`; `Jason.Encoder` is derived per struct with
an explicit allowlist. Two implementations, and they prevent the most likely real
leak in the design — which is not an attacker, it is the error tracker.

**Verification is paged, and it is parallel.** Chunked into
`Task.async_stream/3` with bounded concurrency: digest verification is
embarrassingly parallel and this is the platform's actual advantage rather than
a slogan about it. The chunks come from **keyset paging on the record id**, not
from `Repo.stream/2` in a transaction as this paragraph first said —
`EhSurveys.Store` is a behaviour two unrelated implementations satisfy, and a
lazy cursor whose validity depends on an open transaction is not a shape a
contract can carry. Paging is also the better answer for the operation: a sweep
over a large table holds no transaction open while it hashes. ADR 0023.

**Supervision and configuration.** `EhSurveys.Supervisor` is added to the
**host's** tree; the library starts nothing and owns no pool. Configuration is
resolved **once** into a `%Config{}` struct and passed explicitly, not read
through `Application.get_env` across the call graph — testable, and it lets two
configurations coexist in one VM, which both a multi-tenant host and the test
suite need. `Mox` for every adapter behaviour, which is only possible because the
seams are behaviours. `defform` validates the graph **at compile time**, so an
unreachable node in a code-authored form is a compile error.

---

## 6. Non-goals

Each is a decision with a reason, not an omission. A documented non-goal stops a
reviewer filing it as a defect.

- **No biometric or dynamic signature capture.** Geometry, not pressure or
  timings. The dispute those data answer is not the dispute that occurs, and
  collecting stroke dynamics to identify a person raises a data-protection
  question with no offsetting benefit. Extension path open as a new canon version.
- **No IP address and no user agent.** On a device in the host's own waiting room
  they prove nothing, while being more personal data to justify and retain.
- **No retroactive sealing.** Impossible, and said in the getting-started guide.
- **No raster signature and no pixel coordinates.** Neither can be redrawn
  faithfully at another size.
- **No column-level encryption of the byte column by default**, with a documented
  warning: it complicates verification and migration for little gain over
  volume-level encryption.
- **No rendered document as the stored format**, and no client-side
  canvas-to-PDF: a flat image, no text layer, no accessibility, no determinism.
- **No renderer and no PDF backend.** A record is self-sufficient (`canon-v1`
  §6.5.1) and `M22` hands out its projection as data; markup and page geometry
  are the host's, and a PDF is a derived view like a CSV shape (§2.7). ADR 0016.
- **No background jobs and no scheduler.** The library starts nothing — no pool,
  no queue, no timer. Verification is paged and parallel and is called from
  the host's worker.
- **No obligations model.** No requirement entity, no per-subject schedule and
  no `outstanding/3`. `Policy` says whether one record has gone stale; which
  records to look at, and for whom, needs a calendar and a tenancy the library
  does not have. ADR 0016.
- **No session process.** No `GenServer`, `DynamicSupervisor` or `Registry` for
  a fill in progress. Delivery is a loop around pure functions (ADR 0005), and
  the loop is the host's.
- **No file storage.** Text, JSON and bytes in Postgres. The `attachment` field
  type records a *reference* the host supplies, and nothing here opens, reads,
  moves or deletes a file. There is no `AttachmentStore` behaviour and there
  will not be one: the library never calls it, so it has nothing to declare and
  no standing to decide whether a store is content-addressed or what deletion
  means. Put the file where your infrastructure already puts files and hand back
  the string. ADR 0035.
- **No qualified seals in v1** — seam only, and **refused at publication**.
  `EhSurveys.Definition.publish/2` declines `:qualified` whatever is configured,
  because `:qualified_signer` names no behaviour and so any module satisfied it —
  after which a record sealed claiming a level nothing delivered, permanently,
  inside the signed payload. This bullet described an intention the code did not
  enforce until `docs/adr/0039`.
- **No authentication or identity model.** §3.
- **No component library, and no components at all.** The contract is data. A
  LiveView reference implementation lives in `examples/kiosk`, where it carries
  no version matrix and no compatibility promise; it is copied, not depended on.
  ADR 0016, and ADR 0032 for what `examples/` therefore is: a host written
  small, published nowhere, depended on by nothing in `packages/` — a gate reads
  that rather than trusting it — and allowed to be deleted.
- **No form-builder UI. No message delivery** — invitations are minted here and
  never sent. **No scheduling. No content management. No arithmetic in guards. No
  repeating groups in v1. No scoring** beyond a trivial sum behaviour; when it
  grows, scores are derived and never digested, so a scoring bug stays fixable.
