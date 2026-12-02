# eh-surveys

Surveys and forms for Elixir: versioned definitions, answer-driven branching,
answers read back with counts, delta-fill for returning respondents — and an
**optional** tier of evidentiary guarantees for the forms that have to be
provable.

> **Status: pre-alpha. Nothing is published to hex yet, and no release
> exists.** The two specifications and their corpus are written and frozen, and
> the library itself is complete through the free assurance levels, the
> PostgreSQL and HTTP packages, RFC 3161 timestamping, five runnable examples
> and five guides. The four tarballs build, unpack and build against —
> `./scripts/adopt.sh` does that on every commit — and the only step left is
> somebody typing `mix hex.publish`, which is a decision rather than a task.
> `IMPLEMENTATION.md` is the tracker and is the single source of truth for
> status; "What exists today", near the bottom of this file, is the same thing
> said as a list of modules.

## Why this exists

Most forms only need to be collected. Some need to be **provable** — that the
content has not changed since it was signed, that a specific person signed it,
that it existed no later than a stated moment. Those are three different
problems with three different costs, and one of them requires paying a third
party.

Products tend to answer this by picking a point on that scale and selling it.
The result is that a satisfaction survey drags a timestamp authority's invoice
behind it, or a consent form quietly carries no more evidentiary weight than
the satisfaction survey. So here, provability is **a ladder of levels declared
per definition**, not a property of the product. One application legitimately
runs a `:plain` survey beside a `:signed` consent, and the paid rungs live in
packages a consumer never has to install.

## The loop, end to end

Four parties and one record. Every arrow is a function this library exports;
nothing between them is a callback, a plugin or a process it starts.

```mermaid
flowchart TD
    subgraph author["an author"]
        A1["Authoring.create_definition/2<br/>a draft, editable"]
        A2["Authoring.publish_definition/3<br/>frozen, and answerable forever"]
        A1 --> A2
    end

    subgraph respondent["a respondent"]
        F1["Fill.open/2<br/>a draft of answers, stored"]
        F2["Fill.answer/4 · outcome/4 · sign/4<br/>one move at a time"]
        F3["Fill.complete/2<br/>canonical bytes, digest, sealed"]
        F1 --> F2 --> F3
    end

    subgraph verifier["anybody, later"]
        V1["Submission.verify/1<br/>do the bytes still hash to the digest"]
        V2["Results.submission/2 · answers/3 · tally/3"]
        V3["Evidence.export/2<br/>the bytes, the digest, the projection"]
    end

    A2 -->|"the version a fill is pinned to"| F1
    F3 --> V1
    F3 --> V2
    F3 --> V3

    A2 -. "refused unless the level's promise is met" .-> GATE["signed needs a blocking signature<br/>timestamped needs a timestamp client"]
    F2 -. "the graph decides what is asked next" .-> FLOW["flow-v1: guards, unknown, rerouting"]
    F3 -. "from sealed up, never erased or edited" .-> SEAL["a correction is a new record<br/>that supersedes the old one"]
```

The three dotted arrows are where most of the design lives. A level is checked
at **publication**, while somebody can still fix it, rather than at the counter.
What is asked next is the graph's answer recomputed from the answers, so going
back and changing a branching answer reroutes with nothing to invalidate. And a
sealed record is never updated, deleted or backfilled — `docs/adr/0022` says
what a host answers instead.

## The assurance ladder

| Level | Adds | Proves | External service | Cost per document |
|---|---|---|---|---|
| `:plain` | nothing | an answer is stored | none | zero |
| `:sealed` | canonical bytes, tagged digest, append-only, immutable versions | the content has not changed since it was recorded | none | zero |
| `:signed` | a captured signature with `signer_role` and `identity_method` | a declaration of intent, attributable through the host's identity process | none | zero |
| `:timestamped` | an RFC 3161 token over the digest, with archived certificate chain | the content existed no later than a stated moment, within a stated tolerance — and **not** that the authority was in good standing at that moment; a legal presumption where the authority is a qualified one, and ordering evidence otherwise | a timestamp authority | **non-zero** |
| `:qualified` | a qualified electronic signature | written form under eIDAS | a trust provider | non-zero, seam only |

```mermaid
flowchart LR
    subgraph free["free — OTP only, nothing to install, no account"]
        direction LR
        P["plain"] --> S["sealed"] --> G["signed"]
    end
    subgraph paid["paid — a third party, in a package you opt into"]
        direction LR
        T["timestamped"] --> Q["qualified"]
    end
    G --> T
```

### What a level does not prove

This table is near the top on purpose. A perfect digest over a fabricated
record is a perfect proof of a fabrication.

| Question | Answered by |
|---|---|
| Has the content changed since it was recorded? | the digest — `:sealed` |
| Is the document antedated? | a third-party timestamp — `:timestamped`. Nothing below it. |
| Was the timestamp authority in good standing at that moment? | **nothing archived here.** Once its certificate expires, no CRL answers either. `docs/adr/0031` says why, and what to do instead. |
| Did this specific person draw this signature? | **nothing this library collects.** |
| Was that person there at all? | **the host's identity process.** Not the library. |

Which is why `identity_method` is required with no default at **every** level:
a library cannot supply a process, but it can refuse to let the field be
forgotten. `:signed` is where the argument bites hardest, not where the
requirement stops.

## Problems, and how they are solved

### The record

**A digest over `{"q7": true}` secures a mapping, not a meaning.** Six years
later the definition table has moved on and nobody can say what `q7` asked, so
the payload carries the **text the respondent saw** — label, hint, gate, option
labels in presentation order — alongside the answers. A reader holding only the
bytes and the specification can verify and render the record without consulting
any table. (`spec/canon-v1.md` §6.5.1)

**JSON is not a byte format.** Key order, Unicode normalisation, number
formatting and whitespace all change a digest without changing the content,
which makes "hash the JSON" a defect that surfaces years after it ships.
`spec/canon-v1.md` defines one canonical encoding in 111 numbered clauses, and
`spec/vectors/` is a corpus of 90 immutable vectors that any implementation can run
to prove it conforms. **Both halves pass** — 56 canon vectors and 34 flow ones —
and both run in every `mix test`, with CI asserting each half separately so that
one of them silently ceasing to run is a red build. A corpus nobody runs is a
corpus that agrees with everything.

The corpus and the implementation disagreed exactly once, about whether the
encoder or the producer sorts a multi-select answer. The corpus was right; the
implementation changed. That rule — a vector is never edited to match the code —
is what makes the other 85 worth having.

**A blank answer is ambiguous.** Not asked, skipped and declined are three
different facts, and a form that cannot express a refusal either loses it or
lies about it. The path records every node presented with one of four
exhaustive outcomes — `answered`, `skipped`, `refused`, `presented` — plus the
zero-based ordinal of the edge taken out of it.

### The engine

**"Branching" means something different in every product.** `spec/flow-v1.md`
pins it down: every node is total, edges are ordered, guards evaluate
**three-valued** so an unknown answer is neither true nor false, and the path
taken is recorded rather than reconstructed. No arithmetic in guards and no
loops in v1 — documented non-goals rather than omissions.

**Definitions that change under old answers.** A published definition is
immutable, a change is a new version, and a completed fill is pinned to the
version it was made against, so a historical answer never changes meaning. A
question's `key` is stable across versions, which is what makes cross-version
analytics and graph-aware delta-fill possible at all.

**A missing configuration discovered at the desk.** `:timestamped` needs a
timestamp client, and the time to find out that nobody configured one is while
a form is being authored — not while a respondent waits. The level's
requirements are checked at `publish/1`, and the refusal names the key to set
**or** the level to drop to — and checks the configured module against the
contract rather than only against `nil`, because a module that implements
nothing is the same discovery one step later.

### The boundaries

**A library that guesses at identity is worse than one with none.** There is no
user entity, no session, no token and no role table. `Access.authorize/2` asks
and the host answers; `context` is `term()` and is never inspected — there is a
test asserting the whole suite passes with `context` set to an opaque term the
library has no clause for. It **fails closed**: with no implementation
configured, every action is refused. Anonymous is legal, and mutually exclusive
with the signed tiers, because a signature whose signatory cannot be identified
is not a documentary-form signature.

**A form can demand a subject, or refuse one** — `subject_required`, beside
`signature_required` and meaning the same kind of thing: what the form's own
rule insists on, not what the library can prove. A whistleblowing channel
declares `:forbidden` and a fill carrying a subject is refused; publication
refuses `:forbidden` at `:signed` or above, which contradicts a level that
already demands a signatory. The check is **presence** — the library sees
whether a reference is there and nothing about whether it names anybody — so it
is a demand recorded in the definition and inside its checksum, not a security
control. `docs/adr/0040` says why that is worth having anyway, on the same
grounds as a demand for wet ink that no level can satisfy.

**Erasure against an append-only store** is the one place two obligations point
in opposite directions. A sealed record cannot be redacted: altering the
content breaks the digest, destroying the property the record exists for. So
erasure is not redaction — the row is deleted and a **tombstone** keeps the
digest, the definition reference and the ground for erasure. Where a statutory
retention outranks the erasure right, `erase/2` refuses **with a reason**,
because the host needs that in writing.

**The likeliest leak of health answers is the error tracker, not an attacker.**
A submission reaching a log line would print them, so `Inspect` is implemented
to redact `answers`, `ink` and `signed_payload`, and JSON encoding is an
explicit allowlist per struct.

**`jsonb` as a schema is a bug that arrives eighteen months later.** Structure
lives in tables, which makes an edge pointing at a non-existent question
impossible rather than merely detectable, and lets a builder UI rename one label
without read-modify-write. `jsonb` is permitted in exactly **five** places, each
with a stated reason; the rule underneath them is that `jsonb` is for data the
database has no reason to understand.

## How a record is produced

```mermaid
flowchart TD
    D["published definition<br/>immutable, checksummed"] --> R
    A["answers from the respondent"] --> R["flow traversal — flow-v1"]
    R --> PATH["path<br/>node, outcome, edge ordinal"]
    R --> ANS["answers, pruned to the path"]
    D --> QS["questions as shown<br/>label, hint, gate, options"]
    PATH --> PL["payload — canon-v1 §6"]
    ANS --> PL
    QS --> PL
    PL --> BYTES["canonical bytes"]
    BYTES --> DIG["tagged SHA-256 digest"]
    DIG --> ROWS["stored: normalised rows,<br/>bytes, digest"]
    DIG --> TOK["optional RFC 3161 token"]
```

Bytes are produced **server-side**, and a client-supplied digest is never
trusted — the specification forbids a server from accepting one. Verification
recomputes the digest over the **stored bytes** and compares; it never rebuilds
them from the rows, because a reconstruction that has drifted produces a false
failure or, worse, a false success. Each record verifies on its own, so a run
across many of them is embarrassingly parallel and is streamed over cores rather
than looped.

## A definition's life

```mermaid
stateDiagram-v2
    [*] --> draft: new/1
    draft --> draft: edit freely
    draft --> published: publish/1 — freezes it
    published --> draft: draft_from/1 — the next version
    published --> draft: restore/2 — an old version, as the next number
    published --> draft: duplicate/2 — a new slug, at version 1
    published --> [*]: frozen, and answerable forever
```

No function edits a published version. Restoring an old one produces a new
version rather than reviving it in place, because the old version has to stay
exactly as it was answered.

## The shape of the system

```mermaid
flowchart TB
    subgraph host["the host application"]
        HAUTH["authentication, sessions, users"]
        HLOOP["a delivery loop:<br/>web, supervised device, chat, voice"]
        HDB["Postgres"]
    end
    subgraph core["eh_surveys — zero runtime dependencies"]
        CDEF["Definition · Assurance · Gate"]
        CENG["flow evaluator · canonicaliser · integrity"]
        CRUN["Runner: pure functions over a state term"]
        CSEAM["behaviours: Access · Store · Channel"]
    end
    subgraph opt["optional packages — install only what you need"]
        OECTO["eh_surveys_postgres"]
        OWEB["eh_surveys_web"]
        OTSA["eh_surveys_tsa"]
    end
    HLOOP --> CRUN
    HAUTH --> CSEAM
    CRUN --> CDEF
    CDEF --> CENG
    CSEAM --> OECTO
    CSEAM --> OTSA
    OWEB --> CRUN
    OECTO --> HDB
```

The core is dependency-free at **every** level, and a CI job builds it and runs
its whole suite with no optional package present: a break there is a layering
defect, not a build error. Delivery is a loop around pure functions, so adding a
medium — a web page, a supervised device, a chat application, a voice line — is
writing a loop rather than implementing a plugin interface.

## What is not here, deliberately

There is no builder UI and there are no response charts. This is the engine such
a product is built on: everyone using it builds their own frontend, so the
contract is a serialisable render descriptor plus a JSON API — no markup, no
components, no renderer and no PDF. A LiveView reference implementation lives in
`examples/kiosk`, to be copied rather than depended on, and it carries no
compatibility promise (`docs/adr/0016`, `docs/adr/0032`). So does the HTML
renderer for a finished record, which is about twenty lines in
`examples/plain` — a record carries the text its respondent saw, so drawing one
needs no definition and no code of ours, and a test counts the lines so that
ADR 0016's estimate stays a measurement.

No biometric or dynamic signature capture — geometry, not pressure or timings.
No IP address and no user agent. No file storage. No message delivery:
invitations are minted here and never sent. No retroactive sealing, which is
impossible rather than unimplemented. Every non-goal has a reason recorded, so a
reviewer does not have to file it as a defect to find out.

**It is an Elixir library**, and the payload is produced server-side. `spec/` is
deliberately language-neutral, so an implementation in another language can
conform and prove itself against the corpus — but this project ships one
implementation and only one.

**If you need to collect a few answers and read them in a spreadsheet, use a
hosted form product.** It is free and finished. Use this when a form has to be
versioned, branched, self-hosted or provable — ideally more than one of those.

## Install

Four packages, versioned together: the core, and three you install only when you
need what they do.

```elixir
def deps do
  [
    {:eh_surveys, "~> 0.1"},           # the core. No runtime dependencies, at any level
    {:eh_surveys_postgres, "~> 0.1"},  # PostgreSQL persistence: the schema, and a Store
    {:eh_surveys_web, "~> 0.1"},       # a Plug router the host mounts. Not a server
    {:eh_surveys_tsa, "~> 0.1"}        # RFC 3161 timestamps. Zero hex dependencies too
  ]
end
```

**Those four lines are what the first release makes true; nothing is published
yet.** Until it is, the core is a git reference:

```elixir
{:eh_surveys, github: "EmpoweredHouse/eh-surveys", sparse: "packages/eh_surveys"}
```

and an optional package is a `path:` to its directory in a clone, because
until it is published it declares its own requirement on the core as a path to
the sibling directory — which a clone has and a lock file does not.
`CONTRIBUTING.md` has the publishing procedure, and the three things it does
that cannot be undone.

Most consumers add the first line and stop: `:plain`, `:sealed` and `:signed`
are all in the core, and somebody who needs no timestamp authority never
installs the package that talks to one (`docs/adr/0018`). None of the four
starts a process, a `Repo` or an endpoint — a host adds what it needs to its own
supervision tree.

## Where to start

- **[Getting started](guides/getting-started.md)** — a form authored, filled in
  and recorded, with nothing installed.
- **[Choosing a level](guides/choosing-a-level.md)** — the decision above, made
  on purpose: what each rung costs, and what none of them proves.
- **[Running verification](guides/running-verification.md)** — the five answers
  a sweep gives, called from a worker you already have.
- **[Producing a document](guides/producing-a-document.md)** — a record as
  something a person reads, and what that may and may not claim.
- **[An event-log host](guides/an-event-log-host.md)** — for a host whose truth
  is an append-only log: what a fill becomes there, where a sealed withdrawal
  lives, and what erasure asks of a log that cannot forget.

Every `elixir` block in all five guides is executed in CI against the core
alone, so a block that stops being true is a red build rather than a surprise.
`examples/` has the same ideas as projects you can run, and one more: a form
built, filled and checked.

And one document that is not a guide:

- **[`LEGAL.md`](LEGAL.md)** — what a record is evidence *of*, which questions
  somebody will ask you about it, and which of them this library does not
  answer. Written for the engineer who will be asked, not for a lawyer, and not
  a disclaimer.

## Reading the repository

```
CLAUDE.md            the invariants that must never be broken. Short on purpose.
CONTRIBUTING.md      three things you can break irreversibly, and how to run everything
LEGAL.md             what a record is evidence of, and what it is not
IMPLEMENTATION.md    one row per milestone; the single source of truth for status
spec/                normative and frozen: canon-v1, flow-v1, and the vectors
docs/design.md       design intent — revisable, with a decision record
docs/adr/            why things are as they are, including what was rejected;
                     its index is generated from the records themselves
docs/milestones/     work orders, written at the start of the phase they belong to
docs/traps.md        where the obvious thing is quietly wrong; read your group first
guides/              written for a host: four, and every code block runs in CI
packages/            the core library and its three optional packages
examples/            five runnable examples, executed in CI — copied, never depended on
spikes/              spikes with a recorded verdict; outside the gates, never published
scripts/             the gates that are not `mix`
```

Two rules govern `spec/`. **A published specification is frozen**: it is never
edited, a change is a new version, and old records keep verifying under the
version they were written with, forever. And **a vector is never edited**: if a
vector and the implementation disagree, the implementation is wrong until an ADR
proves otherwise.

## What exists today

- `spec/canon-v1.md`, `spec/flow-v1.md` and the 90-vector corpus — written,
  frozen, and green in CI, both halves
- `EhSurveys.Assurance` — the five levels, their ordering, what each costs
- `EhSurveys.Definition` — drafts and frozen published versions, the
  draft / publish / restore / duplicate lifecycle, the definition checksum
- `EhSurveys.FieldType` — a protocol, and the fifteen specified types; a host
  adds a sixteenth with a struct and a `defimpl`, and tells this library nothing
- `EhSurveys.Canonical.V1` — the frozen byte encoding, satisfying all 56 canon
  vectors, with decimals through an exact rational rather than a float
  multiplication
- `EhSurveys.Submission` — `complete/2`, which prunes, canonicalises and
  digests together, `correct/3`, and `verify/1` that reads only the stored bytes
- `EhSurveys.Integrity` — algorithm-tagged digests, from the first record
- `EhSurveys.Draft` — a fill in progress, which keeps work the record will
  not: an answer on a branch the respondent later abandons survives there, and
  is pruned only at completion
- `EhSurveys.Ink` — signature geometry, normalised so it redraws at any size,
  with an idempotent point reduction and no dynamic property recorded
- `EhSurveys.Policy` — validity that prompts and never blocks, and withdrawal
  in the two shapes a sealed record permits
- `EhSurveys.Erasure` — tombstones, and the statutory refusal that answers the
  retention-versus-erasure conflict in writing
- `EhSurveys.Flow` — the graph, the guard language and the three-valued
  evaluator satisfying all 34 flow vectors: ordered edges with a mandatory
  default, `unknown` that never collapses to `false`, and a path that keeps
  absent, skipped and refused three distinct facts
- `EhSurveys.Question`, `EhSurveys.Gate`, `EhSurveys.Outcome`,
  `EhSurveys.Validator`, `EhSurveys.Key`, `EhSurveys.Config`
- Publish-time graph analysis and `mix eh_surveys.graph`
- `EhSurveys.Access`, `EhSurveys.Grant` and `EhSurveys.Invitation` — the one
  question this library asks the host, what a host says back, and a capability
  minted here and delivered by somebody else. Deny by default, and failing
  closed on an adapter that misbehaves as well as on one that says no
- `EhSurveys.Store`, `EhSurveys.DraftStore` and `EhSurveys.InvitationStore` —
  the persistence contracts:
  four documented outcomes and nothing else, nothing raising for data, a write
  that returns what the next read returns, and drafts in their own behaviour
  with an optimistic version token. `EhSurveys.Store.Conformance` is the shared
  contract suite, shipped so a host can run it against its own store
- `EhSurveys.Runner`, `EhSurveys.Descriptor` and `EhSurveys.Channel` — a fill
  driven by the published version's own analysed graph, as pure functions over
  an explicit state term. There is **no cursor**: which question is being asked
  is derived from the answers recorded so far, so a respondent who changes a
  branching answer reroutes with nothing to invalidate, and the work on a
  branch they come back to is still there. A reply that is not an answer is a
  reprompt and records nothing
- `EhSurveys.Authoring` and `EhSurveys.Fill` — creating, editing and publishing
  definitions, and filling them in against a store, with `Access` in front of
  every one and a definition read the same way whether it arrives as structs or
  as a decoded JSON body
- `EhSurveys.Results` — reading the answers back: pages of records, pages of
  answers, one record whole, a bounded stream, and counts. A superseded record
  is **excluded by default**, because a correction writes a new record and the
  naive count doubles every corrected response; the reader is told which it
  asked for. Filters are columns and not a query language, a read is scoped by
  the grant, and a tally counts without computing anything over the counts.
  `EhSurveys.Verification` verifies the same records without reading one
- `EhSurveys.Delta` — what a returning respondent still has to answer. An
  answer carries forward only if the new record would be telling the truth
  about it: the question's `canon-v1` §6.5 members unchanged, **and** the old
  value still valid under the new version's rules, which are two independent
  gates because a field type's configuration is in no payload. An outcome never
  carries and a signature never carries. The delta decides answers; the graph
  still decides the route
- `EhSurveys.Evidence` — one record handed out so that somebody can check it
  **without this library**: its canonical bytes, its digest and the projection
  a renderer draws from, with a documented layout saying which members the
  digest covers. The bytes are the record's own and the projection beside them
  is labelled as what it is, because `canon-v1` §8.2 forbids verifying a record
  against a reconstruction. It asks `{:export_evidence, id}`, the widest yes in
  the vocabulary, and both shipped adapters refuse it
- The optional [PostgreSQL package](packages/eh_surveys_postgres/README.md) —
  versioned migrations, database immutability enforcement and
  `EhSurveys.Postgres.Store`; it starts no Repo
- The optional [HTTP package](packages/eh_surveys_web/README.md) — a `Plug`
  router the host mounts, whose every route is one call to the same three
  modules an Elixir caller uses. The parity suite runs one fill and one read
  through both surfaces and compares what came out
- [`examples/`](examples/README.md) — five of them, each starting in one
  command and **executed in CI**: the same command a reader is told to type is
  the one the gate runs, and each demo checks its own claims and exits non-zero
  when one does not hold. They are copied rather than depended on, nothing in
  `packages/` may depend on one, and an example is allowed to be deleted
  (`docs/adr/0032`). The LiveView reference implementation and the signature pad
  live here for exactly that reason
- [`guides/`](guides/getting-started.md) — four, and every `elixir` block in
  them is extracted and executed against the core alone, so a block that stops
  being true is a red build
- The optional [timestamping package](packages/eh_surveys_tsa/README.md) —
  RFC 3161, with **zero hex dependencies** like the core. Getting a token is a
  69-byte `POST` the host's own client makes through one behaviour; verifying
  one years later is ASN.1, CMS and certificate-path validation nobody should
  write twice, with certificate validity judged at the token's own `genTime`
  rather than at the wall clock. Re-stamping is an append beside a record that
  does not move

Not yet: the qualified seam above it.

## Gates

```
cd packages/eh_surveys && mix gates    # format, compile, credo, coverage, dialyzer
./scripts/core-only.sh                 # the core builds with no runtime deps
./scripts/conformance.sh               # both halves of the corpus are green
./scripts/neutrality.sh                # a repository-wide content gate
./scripts/postgres.sh                  # the PostgreSQL package, against a real database
./scripts/web.sh                       # the HTTP package; no database, no server
./scripts/tsa.sh                       # the RFC 3161 package, and its zero-dependency claim
./scripts/examples.sh                  # the five examples, run the way a reader runs them
./scripts/guides.sh                    # every elixir block in every guide, executed
./scripts/docs.sh                      # every path a document names, and every counted claim
./scripts/adopt.sh                     # what a consumer gets, checked before anything is published
python3 scripts/adr-index.py --check   # the ADR index is generated, never written
```

Two of those exist because prose drifts and code does not. `examples.sh` runs
the literal command each example's README prints; `guides.sh` executes every
`elixir` block in the five guides; `docs.sh` resolves every repository path a
document names and compares a fixed set of counted claims to the tree. **What
none of them checks is whether a sentence is true**, and the set of counts is
fixed rather than exhaustive — so each document says which of the two holds it
up.

A red gate means not done, whatever a checklist says. **Green locally is not
green in CI**: two milestones running shipped a gate that passed on a warm
checkout and failed on a fresh one, once because a PLT directory happened to
exist and once because `_build` happened to be warm.

## What keeps this file honest

`scripts/docs.sh` checks that every repository path named above exists, and that
the counts in its fixed set — the vector totals, the examples, the guides, the
optional packages, the assurance levels, the field types — match the tree. A
number outside that set, like `canon-v1`'s 111 clauses, is checked by nobody;
that one is safe because a published specification is frozen. **And nothing
checks whether the sentences are true** — that is what review is for, and it is why every claim
here points at the specification, an ADR or a guide that argues it rather than
carrying the argument twice. A claim in here that the code does not support is a
defect in this file.

**Nothing checks that a diagram renders either.** The 5 diagrams in this file
are written in mermaid, and a broken one passes every gate this repository has — it would show as an error box to whoever opened the page. Rendering them
in CI means Node, npm and a headless browser download, which is a supply chain
bought for five blocks in one hand-edited file; a cheaper check on the block's
first line would catch a truncated diagram and not the parenthesis in a node
label that actually breaks one, which is a gate that looks like a check and is
almost none. `docs/adr/0041` decided against both and priced them. The count
above is checked, so this admission cannot go stale by somebody adding a sixth.

## Licence

Apache-2.0.
