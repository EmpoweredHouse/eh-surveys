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
- `EhSurveys.Flow.Analysis` — whole-definition publish errors, conservative
  warnings and a structural report; `Flow.Render` and `mix eh_surveys.graph`
  make the compiled graph inspectable
- `EhSurveys.Gate` — how strongly a question is required
- `EhSurveys.Outcome` — answered, skipped, refused, presented
- `EhSurveys.Validator` — the three shipped rules: length, range, pattern
- `EhSurveys.Key` — identifiers, per `canon-v1` §5.1
- `EhSurveys.Config` — configuration, resolved once into a struct
- `EhSurveys.Store` and `EhSurveys.DraftStore` — the persistence contracts, with
  four documented outcomes and nothing else; `EhSurveys.Store.Conformance` is
  the shared suite a host runs against its own implementation
- `EhSurveys.Store.Definition`, `EhSurveys.Store.Submission` and
  `EhSurveys.Store.Draft` — the normalised row shape every store writes, so two
  adapters cannot normalise a definition two ways
- `EhSurveys.Store.Scope` — the version-tagged, deterministic, data-only
  envelope the `scope` column holds

The canonical byte encoding and the flow evaluator are both implemented, and
the whole conformance corpus — 53 canon vectors and 30 flow vectors — runs in
every `mix test`.

## Authoring and inspecting a definition

A draft may have incomplete content. Publication requires questions, an entry
key and ordered edges; it refuses structural errors and returns warnings.

```elixir
defmodule MyApp.Forms.Feedback do
  alias EhSurveys.{Definition, FieldType, Question}

  def definition do
    question = %Question{
      key: "satisfied", label: "Were you satisfied?", gate: :optional,
      type: %FieldType.Boolean{}
    }

    {:ok, draft} = Definition.new(
      slug: "feedback", kind: :survey, assurance: :plain, signature_required: :none,
      questions: [question], entry: "satisfied",
      edges: %{"satisfied" => [%{target: {:terminal, "done"}}]}
    )
    draft
  end
end

{:ok, published, warnings} =
  EhSurveys.Definition.publish(MyApp.Forms.Feedback.definition())
```

Inspect the same definition with `mix eh_surveys.graph MyApp.Forms.Feedback`.
The named project module is trusted code and must export `definition/0`.
The report counts structural routes, ignoring guard feasibility. Its path count
is an upper bound; satisfiability detection is deliberately incomplete and
warnings never block publication. Published versions retain their content;
editing begins with `Definition.draft_from/1`.

## Storing what you built

The core stores nothing. `EhSurveys.Store` and `EhSurveys.DraftStore` say what
storing means, and the optional `eh_surveys_postgres` package implements them
against a Repo the host owns. A host that wants its own storage implements the
two behaviours and runs the contract suite against it:

```elixir
defmodule MyApp.SurveyStoreTest do
  use EhSurveys.Store.Conformance, store: MyApp.SurveyStore

  setup do
    %{store_opts: [table: MyApp.SurveyStore.start!()]}
  end
end
```

The suite is shipped, not copied: it is the same module the library runs
against its own two adapters, so a contract change reaches every host.

## Running the gates

    mix gates        # format, compile, credo, coverage, dialyzer

## Licence

Apache-2.0.
