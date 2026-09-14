# eh_surveys

The core library: versioned definitions, answer-driven branching, and the free
rungs of the assurance ladder — sealing and signing included, with no package to
install (`docs/adr/0018`). **Zero runtime dependencies**, at every assurance
level — a CI job builds this package and runs its whole suite
with no optional package present.

Pre-alpha, and not yet published to Hex. The repository root README explains
what this is and what it deliberately is not; `IMPLEMENTATION.md` there tracks
what exists so far.

## Install

```elixir
{:eh_surveys, "~> 0.1"}
```

Not published yet, so until the first release that line is
`{:eh_surveys, github: "EmpoweredHouse/eh-surveys", sparse: "packages/eh_surveys"}`
or a `path:` to this directory. Nothing else follows it into your lock file: the
core has no runtime dependencies at any assurance level, and the three optional
packages — PostgreSQL persistence, a JSON API, RFC 3161 timestamps — are
separate, installed one at a time when you need what one does.

## What is here so far

- `EhSurveys.Assurance` — the five levels, their ordering, and what each costs
- `EhSurveys.Definition` — a draft or a frozen published version, and the
  draft / publish / restore / duplicate lifecycle
- `EhSurveys.Canonical.V1` — the `canon-v1` byte encoding; all 56 canon vectors
  pass. `EhSurveys.Canonical` says which versions this release can encode, so a
  record naming a later one is read honestly rather than reported as broken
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
- `EhSurveys.Erasure` — the erasure decision and the operation: it erases at
  `:plain`, refuses a sealed record and a statutory retention with a reason,
  and documents what a host answers instead (ADR 0022)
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
- `EhSurveys.Access` — the one question this library asks the host, with
  `Deny`, `Public` and `Invitation` shipped and deny-by-default meant
  literally: an adapter that answers with something that is not an outcome, or
  with a grant the library would not have built, is refused
- `EhSurveys.Grant` — what a host says when it authorises: attribution, a
  scope, and one response per person without knowing what a person is
- `EhSurveys.Invitation` — a capability minted here, stored as a hash,
  redeemed once or a few times, and delivered by somebody else
- `EhSurveys.Store`, `EhSurveys.DraftStore` and `EhSurveys.InvitationStore` —
  the persistence contracts, with
  four documented outcomes and nothing else; `EhSurveys.Store.Conformance` is
  the shared suite a host runs against its own implementation
- `EhSurveys.Store.Definition`, `EhSurveys.Store.Submission` and
  `EhSurveys.Store.Draft` — the normalised row shape every store writes, so two
  adapters cannot normalise a definition two ways
- `EhSurveys.Store.Scope` — the version-tagged, deterministic, data-only
  envelope the `scope` column holds
- `EhSurveys.Verification` — verifying stored records against their own bytes,
  keeping the digest question and the projection question apart, paged and
  parallel and called from the host's worker; `mix eh_surveys.verify` is the
  command over it
- `EhSurveys.References` and `EhSurveys.Orphans` — the seam that answers
  whether a host reference still resolves, and the report of the ones that do
  not; `mix eh_surveys.orphans` is the command over it
- `EhSurveys.Deployment` — where a `mix` command gets the options this library
  cannot invent

The canonical byte encoding and the flow evaluator are both implemented, and
the whole conformance corpus — 56 canon vectors and 34 flow vectors — runs in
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

## Asking whether somebody may

The library owns no authentication, no user entity and no permission model. It
asks one question and the host answers it:

```elixir
config :eh_surveys, access: MyApp.SurveyAccess

defmodule MyApp.SurveyAccess do
  @behaviour EhSurveys.Access

  @impl true
  def authorize({:open_draft, _slug}, %Plug.Conn{} = conn) do
    EhSurveys.Grant.new(
      subject_ref: conn.assigns.current_user.id,
      identity_method: "oauth_google",
      one_per: :subject
    )
  end

  def authorize(_action, _context), do: {:error, :denied}
end
```

With nothing configured every action is refused. `context` is `term()` and the
library never inspects it — the suite runs with a context it could not possibly
understand. `{:correct, id}` is asked separately from `{:complete, id}`,
because correcting is a different authority from answering.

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
