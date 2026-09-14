# Getting started

A form, filled in and recorded, in one file and with nothing installed.

Every `elixir` block below is executed in CI, in the order it appears, against
`eh_surveys` alone — no database, no server, no optional package, and no module
that is not in the published library. If a block stops being true the build
fails and names the line you are reading.

## Install

```elixir illustrative
def deps do
  # Nothing is published yet. Until it is, this is a path or a git reference;
  # the hex line will be `{:eh_surveys, "~> 0.1"}`.
  [{:eh_surveys, github: "EmpoweredHouse/eh-surveys", sparse: "packages/eh_surveys"}]
end
```

That is the whole of it. The core has **no runtime dependencies at any assurance
level**, so this adds one entry to your lock file and nothing else. The optional
packages — PostgreSQL persistence, a JSON API, RFC 3161 timestamps — are
separate, and you install one when you need what it does.

## A definition is a struct

Four decisions have no defensible default, so the struct refuses to be built
without them: the slug, what kind of document it is, the assurance level, and
what the document's governing rule demands by way of a signature.

```elixir
alias EhSurveys.{Definition, Descriptor, FieldType, Grant, Question, Runner, Submission}

{:ok, draft} =
  Definition.new(
    slug: "clinic_feedback",
    kind: :survey,
    assurance: :sealed,
    signature_required: :none
  )

:draft = draft.status
1 = draft.version
nil = draft.checksum
```

`assurance` and `signature_required` are two different questions, and conflating
them is a real bug — `assurance` is what this library **provides**,
`signature_required` is what the rule governing the document **demands**. See
`guides/choosing-a-level.md`.

## Questions, and the text that ends up in the record

A question's label and hint are not display strings. `canon-v1` §6.5.1 puts them
**inside the payload**, because a digest over `{"q7": true}` secures a mapping
rather than a meaning: six years later the definition table has moved on and
nobody can say what `q7` asked.

```elixir
questions = [
  %Question{
    key: "seen_today",
    label: "Were you seen today?",
    gate: :blocking,
    type: %FieldType.Boolean{}
  },
  %Question{
    key: "waited",
    label: "How long did you wait, in minutes?",
    hint: "Roughly is fine.",
    gate: :required,
    type: %FieldType.Number{min: 0, max: 600}
  },
  %Question{
    key: "comments",
    label: "Anything we should know?",
    gate: :optional,
    type: %FieldType.LongText{}
  }
]

3 = length(questions)
```

Three gates, and the distinction between the top two is the one that gets
collapsed. `:optional` advances whether or not a value is given. `:required`
expects one and records a refusal as a refusal. `:blocking` cannot be passed
unanswered at all. A form that cannot express "I would rather not say" either
loses that fact or lies about it.

## The graph, and what an edge is

Nodes are joined by **ordered** edges. The first edge whose guard is true is
taken; an edge with no guard is always true. Saying you were not seen skips the
question about how long you waited, because it did not happen.

```elixir
draft = %{
  draft
  | questions: questions,
    entry: "seen_today",
    edges: %{
      "seen_today" => [
        %{guard: ["eq", "seen_today", true], target: {:node, "waited"}},
        %{target: {:node, "comments"}}
      ],
      "waited" => [%{target: {:node, "comments"}}],
      "comments" => [%{target: {:terminal, "done"}}]
    }
}

"seen_today" = draft.entry
```

A guard evaluates **three-valued**: over a question nobody answered it is
`unknown`, which is neither true nor false, so it takes neither branch and the
traversal falls through to the next edge. `spec/flow-v1.md` §5.1.3 names
collapsing `unknown` to `false` as the likeliest way to get this wrong.

## Publishing freezes it

```elixir
{:ok, published, warnings} = Definition.publish(draft)

:published = published.status
true = is_binary(published.checksum)

[gate: {message, opts}] = warnings
true = message =~ "a terminal may be reached with required question"
"waited" = opts[:node]
```

`publish/2` analyses the graph before it freezes anything: an edge pointing at a
question that does not exist, a node nothing reaches, a page whose questions are
separated by a guard. Those refuse.

It also returns **warnings**, in the same shape as errors, and they never block.
This form draws one, and it is worth reading rather than skipping: `waited` is
`:required` and sits behind a guard, so somebody who says they were not seen
reaches the end without ever being asked it. That is exactly what this form
means — and it is also the kind of thing an author does by accident, which is
why publication says it out loud instead of leaving it to be discovered from a
year of records.

Errors and warnings are `{message, opts}` pairs, which is the shape a changeset
uses, so a host renders and translates them beside its own.

No function edits a published version. A change is a new version
(`Definition.draft_from/1`), restoring an old one produces a *new* version
rather than reviving it, and a completed fill is pinned to the version it was
made against — so a historical answer never changes meaning.

## Filling it in

`EhSurveys.Runner` is pure functions over an explicit state term: no processes,
no I/O, no persistence and no medium. Every delivery mechanism is a **loop
around it** — receive something, call `answer/4`, draw the descriptor, send it.

```elixir
{:ok, grant} = Grant.new(identity_method: "anonymous_link")

{:ok, descriptor, state} =
  Runner.start(published, grant, channel: "web", ttl: {:hours, 1})

"seen_today" = Descriptor.asking(descriptor).key
```

`identity_method` is required at **every** level, with no default. A library
cannot supply an identity process, but it can refuse to let the field be
forgotten: a record that does not say how you believed you knew who was
answering is a record that quietly implies you did.

`ttl` is required for the same kind of reason. In-progress answers that outlive
their purpose are the data nobody decided to keep.

```elixir
{:ok, descriptor, state} = Runner.answer(state, "seen_today", true)
"waited" = Descriptor.asking(descriptor).key

{:ok, descriptor, state} = Runner.answer(state, "waited", 35)
"comments" = Descriptor.asking(descriptor).key

{:ok, descriptor, state} = Runner.outcome(state, "comments", :skipped)
{:complete, "done"} = {descriptor.status, descriptor.terminal}
```

Three things worth noticing there.

**There is no cursor.** Which question is being asked is derived from the graph
and the answers recorded so far, recomputed every turn. Go back and change
`seen_today` and the route recomputes with nothing to invalidate — the answer to
`waited` stays in the draft, costs the respondent nothing, and is pruned out of
the record at completion.

**A skip is an outcome, not a blank.** Not asked, skipped and declined are three
different facts, and the path records which.

**Reaching a terminal is not consent to seal.** The descriptor says the fill
*may* be completed; completing it is a separate call, because a review screen
before submitting is the ordinary shape of a form.

## Completing, and what a record is

```elixir
{:ok, record} = Runner.complete(state, id: "record_1")

:sealed = Submission.assurance(record)
true = Submission.sealed?(record)
:ok = Submission.verify(record)
```

`complete/2` prunes the answers to the path, encodes the payload under
`canon-v1`'s byte format, digests it and returns a record carrying both.
`verify/1` reads the **stored bytes** and the stored digest and nothing else —
it cannot reach a definition, a projection or a database, because a
reconstruction that has drifted produces a false failure or, worse, a false
success.

```elixir
true = byte_size(Submission.bytes(record)) > 0
"sha256:" <> _hex = Submission.digest(record)

%{"seen_today" => true, "waited" => 35} = Submission.answers(record)

[
  %{question: "seen_today", outcome: :answered},
  %{question: "waited", outcome: :answered},
  %{question: "comments", outcome: :skipped}
] = Enum.map(Submission.path(record), &Map.take(&1, [:question, :outcome]))
```

The digest is **tagged** from the first record ever written, not from the day a
second algorithm is needed: retention for this class of record is measured in
decades and there is no correct way to read a bare digest column once two
algorithms are in use.

## Retroactive sealing is impossible

This has its own section because it looks reversible and is not.

A `:plain` record has no canonical bytes, because none were ever produced. You
cannot digest bytes you never canonicalised, and re-encoding today's rows would
produce a digest over *today's* projection rather than over what the respondent
saw — which is the one thing the digest exists to rule out.

```elixir
{:ok, plain} =
  Definition.new(
    slug: "clinic_feedback_plain",
    kind: :survey,
    assurance: :plain,
    signature_required: :none
  )

{:ok, plain, _same_warning} =
  Definition.publish(%{plain | questions: questions, entry: draft.entry, edges: draft.edges})

{:ok, _descriptor, plain_state} =
  Runner.start(plain, grant, channel: "web", ttl: {:hours, 1})

{:ok, _descriptor, plain_state} = Runner.answer(plain_state, "seen_today", false)
{:ok, _descriptor, plain_state} = Runner.outcome(plain_state, "comments", :skipped)
{:ok, plain_record} = Runner.complete(plain_state, id: "record_2")

nil = Submission.bytes(plain_record)
nil = Submission.digest(plain_record)
{:error, :not_sealed} = Submission.verify(plain_record)
```

`:not_sealed` is what `:plain` promises rather than a failure. Choosing a level
is a decision you make once per definition and live with, and
`guides/choosing-a-level.md` is about making it on purpose.

## Where the answers go

Everything above happened in memory, which is a legitimate topology and is the
whole of `examples/plain`. A host that wants the record to survive the process
adds a store:

```elixir illustrative
{:ok, record} =
  EhSurveys.Fill.complete(draft_id,
    id: MyApp.ids(),
    store: EhSurveys.Postgres.Store,
    draft_store: EhSurveys.Postgres.Store,
    repo: MyApp.Repo,
    prefix: "public"
  )
```

`EhSurveys.Fill` is the same loop with the state in a store, addressed by the
draft's identifier — it is what a web request and a redelivered message use.
The library starts no Repo, owns no pool and runs no migration for you; a host
calls `EhSurveys.Migration.up/1` from its own Ecto migration and passes the Repo
on every call.

## What to read next

- **`examples/plain`** — this guide as a project you can run, plus a
  twenty-four-line HTML renderer over the finished record.
- **`examples/branching`** — the graph doing real work: `unknown`, rerouting,
  pages, and filling the same form again a year later against a new version.
- **`examples/headless`** — a store, an HTTP API and authorisation, over a real
  database and a real socket.
- **`examples/kiosk`** — a supervised device, a signature, and a LiveView screen
  drawn from the render descriptor.
- **`guides/choosing-a-level.md`** — the decision above all others.
