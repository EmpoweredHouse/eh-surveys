defmodule EhSurveys.EvidenceTest do
  @moduledoc """
  The evidence bundle: the bytes, the digest and the projection.

  The sharp assertions are in the last two describes. "The bytes are the
  record's own" is `canon-v1` §8.2 written so that a regression reversing the
  direction of the comparison fails, and the projection describe proves the
  spine claim — that one step per path entry carries every fact in `answers`,
  `ink`, `path` and `questions` exactly once.
  """

  use ExUnit.Case, async: true

  alias EhSurveys.Access
  alias EhSurveys.Config
  alias EhSurveys.Definition
  alias EhSurveys.Evidence
  alias EhSurveys.FieldType
  alias EhSurveys.Grant
  alias EhSurveys.Integrity
  alias EhSurveys.MemoryStore
  alias EhSurveys.Question
  alias EhSurveys.Runner
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Submission

  doctest Evidence

  @tenant %{"tenant" => "acme", "site" => 3}

  # Every adapter this suite needs, at the top of the file: a module defined
  # inside a `describe` is aliased only from its definition downwards.
  defmodule Recording do
    @moduledoc false
    @behaviour Access

    # Records what was asked, so a test can assert that an export asks one
    # action and not two.
    @impl Access
    def authorize({action, reference}, {owner, attrs}) do
      send(owner, {:asked, action, reference})
      Grant.new(Keyword.put_new(attrs, :identity_method, "operator_witnessed"))
    end
  end

  defmodule ExportOnly do
    @moduledoc false
    @behaviour Access

    # The host this milestone's authorisation decision is about: it permits the
    # export and refuses the read. Under "instead", an export works; under "as
    # well as" it would not.
    @impl Access
    def authorize({:export_evidence, _reference}, _context) do
      Grant.new(
        identity_method: "auditor_sso",
        operator_ref: "audit-1",
        scope: %{"tenant" => "acme", "site" => 3}
      )
    end

    def authorize({action, _reference}, _context), do: {:error, {:refused, action}}
  end

  defmodule ReadOnly do
    @moduledoc false
    @behaviour Access

    # The mirror: a host that granted the read and never mentioned the export.
    @impl Access
    def authorize({:read, _reference}, _context) do
      Grant.new(identity_method: "operator_witnessed", scope: %{"tenant" => "acme", "site" => 3})
    end

    def authorize({action, _reference}, _context), do: {:error, {:refused, action}}
  end

  defmodule Holding do
    @moduledoc false

    # Hands back whatever record the options carry, which is how an export
    # meets a record no store could have written.
    def put_definition(_definition, _opts), do: :ok
    def fetch_submission(_id, opts), do: {:ok, Keyword.fetch!(opts, :record)}
  end

  setup do
    {:ok, table} = MemoryStore.start_link()

    opts = [
      store: MemoryStore,
      table: table,
      loaders: Fixtures.loaders(),
      context: {self(), [scope: @tenant]},
      config: Config.resolve(access: Recording)
    ]

    %{opts: opts}
  end

  describe "export/2 and the one action it asks" do
    test "asks {:export_evidence, id} and nothing else", %{opts: opts} do
      stored!(opts)

      assert {:ok, _bundle} = Evidence.export("record-1", opts)

      assert_received {:asked, :export_evidence, "record-1"}
      refute_received {:asked, :read, _reference}
      refute_received {:asked, _action, _reference}
    end

    test "a host that granted the export and not the read may export", %{opts: opts} do
      stored!(opts)
      opts = Keyword.put(opts, :config, Config.resolve(access: ExportOnly))

      assert {:ok, bundle} = Evidence.export("record-1", opts)
      assert bundle.id == "record-1"
    end

    test "a host that granted the read and not the export may not", %{opts: opts} do
      stored!(opts)
      opts = Keyword.put(opts, :config, Config.resolve(access: ReadOnly))

      assert Evidence.export("record-1", opts) ==
               {:error, {:unauthorized, {:denied, {:refused, :export_evidence}}}}
    end

    test "refuses with no Access implementation configured", %{opts: opts} do
      stored!(opts)
      opts = Keyword.delete(opts, :config)

      assert Evidence.export("record-1", opts) ==
               {:error, {:unauthorized, {:denied, :no_access_implementation_is_configured}}}
    end

    test "asks before the store is read", %{opts: opts} do
      # Nothing is stored, so a store read would answer `:not_found` — and the
      # refusal arrives instead, which is only possible if it came first.
      opts = Keyword.put(opts, :config, Config.resolve(access: ReadOnly))

      assert Evidence.export("record-1", opts) ==
               {:error, {:unauthorized, {:denied, {:refused, :export_evidence}}}}
    end

    test "a record that is not there is :not_found", %{opts: opts} do
      assert Evidence.export("nobody", opts) == {:error, :not_found}
    end

    test "needs a store", _context do
      assert Evidence.export("record-1", []) ==
               {:error,
                {:validation,
                 [
                   store:
                     {"must be a module implementing %{behaviour}", [behaviour: EhSurveys.Store]}
                 ]}}
    end
  end

  describe "export/2 and the grant's scope" do
    test "a record outside a scoped grant's scope is :not_found", %{opts: opts} do
      stored!(opts)
      opts = Keyword.put(opts, :context, {self(), [scope: %{"tenant" => "beta"}]})

      assert Evidence.export("record-1", opts) == {:error, :not_found}
    end

    test "an export and a read agree about a record in a foreign scope", %{opts: opts} do
      stored!(opts)
      opts = Keyword.put(opts, :context, {self(), [scope: %{"tenant" => "beta"}]})

      assert Evidence.export("record-1", opts) == EhSurveys.Results.submission("record-1", opts)
    end

    test "an unscoped grant reads the records that carry none", %{opts: opts} do
      stored!(opts, scope: nil, id: "unscoped-1")
      opts = Keyword.put(opts, :context, {self(), []})

      assert {:ok, bundle} = Evidence.export("unscoped-1", opts)
      assert bundle.scope == nil
    end

    test "an unscoped grant does not reach a scoped record", %{opts: opts} do
      stored!(opts)
      opts = Keyword.put(opts, :context, {self(), []})

      assert Evidence.export("record-1", opts) == {:error, :not_found}
    end

    test "a record whose scope is not data is a validation error, not a crash", %{opts: opts} do
      definition = published!(opts, [])

      opaque =
        Fixtures.record(definition,
          id: "opaque",
          draft: Fixtures.draft(definition, id: "draft_opaque", scope: %{"pid" => self()})
        )

      # The store never accepted it — `EhSurveys.Store.Submission.to_rows/3`
      # refuses a scope that is not data — so this is a store handing back
      # something it could not have stored, and the export says so rather than
      # crashing while comparing scopes.
      holding = Keyword.merge(opts, store: Holding, record: opaque)

      assert {:error, {:validation, [scope: _error]}} = Evidence.export("opaque", holding)
    end

    test "scope: :any crosses every scope, and only an unscoped grant may ask", %{opts: opts} do
      stored!(opts)

      unscoped = opts |> Keyword.put(:context, {self(), []}) |> Keyword.put(:scope, :any)
      assert {:ok, bundle} = Evidence.export("record-1", unscoped)
      assert bundle.payload.template.slug == "conformance"

      scoped = Keyword.put(opts, :scope, :any)

      assert Evidence.export("record-1", scoped) ==
               {:error,
                {:validation,
                 [
                   scope: {"is fixed by the grant, which is scoped, and a read cannot widen it", []}
                 ]}}
    end
  end

  describe "the bytes are the record's own" do
    test "bit for bit EhSurveys.Submission.bytes/1", %{opts: opts} do
      record = stored!(opts)
      {:ok, bundle} = Evidence.export("record-1", opts)

      assert bundle.bytes == Submission.bytes(record)
      assert byte_size(bundle.bytes) == byte_size(Submission.bytes(record))
      assert bundle.digest == Submission.digest(record)
    end

    test "the digest verifies against those bytes, which is the whole of §8.1", %{opts: opts} do
      {:ok, bundle} = Evidence.export("record-1", stored_opts(opts))

      assert Integrity.verify(bundle.bytes, bundle.digest)
      assert Evidence.verify(bundle) == :ok
    end

    test "verify/1 reads the bytes, never the projection beside them", %{opts: opts} do
      # This is `canon-v1` §8.2 as an assertion. A regression that verified
      # against a re-encoding of the projection would flip both halves: the
      # first would fail, because a perturbed projection would no longer
      # encode to the digest, and the second would pass, because perturbed
      # bytes would no longer be consulted.
      {:ok, bundle} = Evidence.export("record-1", stored_opts(opts))

      [first | rest] = bundle.payload.steps
      perturbed = %{bundle | payload: %{bundle.payload | steps: rest ++ [first]}}
      assert Evidence.verify(perturbed) == :ok

      assert Evidence.verify(%{bundle | bytes: bundle.bytes <> " "}) == :digest_mismatch
    end

    test "a record whose digest names an algorithm this release cannot compute", %{opts: opts} do
      {:ok, bundle} = Evidence.export("record-1", stored_opts(opts))

      assert Evidence.verify(%{bundle | digest: "sha3-512:" <> String.duplicate("ab", 64)}) ==
               :unknown_algorithm
    end

    test "bytes without a digest is :incomplete, not a silent pass", %{opts: opts} do
      {:ok, bundle} = Evidence.export("record-1", stored_opts(opts))

      assert Evidence.verify(%{bundle | digest: nil}) == :incomplete
    end
  end

  describe "the projection is the path, and carries every fact once" do
    setup do
      %{record: filled()}
    end

    test "one step per path entry, in presentation order", %{record: record} do
      bundle = Evidence.of(record)

      assert Enum.map(bundle.payload.steps, & &1.question) ==
               Enum.map(Submission.path(record), & &1.question)

      assert Enum.map(bundle.payload.steps, &{&1.edge, &1.outcome}) ==
               Enum.map(Submission.path(record), &{&1.edge, &1.outcome})
    end

    test "every answer appears once, and only on the step that was answered", %{record: record} do
      bundle = Evidence.of(record)
      answers = Submission.answers(record)

      carried =
        for step <- bundle.payload.steps, not is_nil(step.value), do: {step.question, step.value}

      assert Map.new(carried) == answers
      assert length(carried) == map_size(answers)

      for step <- bundle.payload.steps, is_nil(step.value) do
        refute Map.has_key?(answers, step.question)
      end
    end

    test "every stroke set appears once, on the signature that was signed", %{record: record} do
      bundle = Evidence.of(record)
      ink = Submission.ink(record)

      carried =
        for step <- bundle.payload.steps, not is_nil(step.ink), do: {step.question, step.ink}

      assert Map.new(carried) == ink
      assert length(carried) == map_size(ink)
      assert [%{question: "sign"}] = Enum.filter(bundle.payload.steps, &(not is_nil(&1.ink)))
    end

    test "each step carries the record's own pinned snapshot", %{record: record} do
      bundle = Evidence.of(record)
      questions = Submission.questions(record)

      for step <- bundle.payload.steps do
        snapshot = Map.fetch!(questions, step.question)

        assert step.type == snapshot["type"]
        assert step.label == snapshot["label"]
        assert step.hint == snapshot["hint"]
        assert step.gate == snapshot["gate"]
        assert step.options == snapshot["options"]
      end
    end

    test "the four reasons a step carries no value are kept apart", %{record: record} do
      steps = Map.new(Evidence.of(record).payload.steps, &{&1.question, &1})

      assert steps["agree"].outcome == :answered
      assert steps["agree"].value == true

      assert steps["terms"].outcome == :presented
      assert steps["terms"].type == "statement"
      assert steps["terms"].value == nil

      assert steps["notes"].outcome == :skipped
      assert steps["notes"].value == nil

      assert steps["colour"].outcome == :refused
      assert steps["colour"].value == nil

      assert steps["sign"].outcome == :answered
      assert steps["sign"].type == "signature"
      assert steps["sign"].value == nil
      assert steps["sign"].ink["w"] == 400
    end

    test "options travel with their labels and in the author's order", %{record: record} do
      steps = Map.new(Evidence.of(record).payload.steps, &{&1.question, &1})

      assert steps["colour"].options == [
               %{"value" => "red", "label" => "Red"},
               %{"value" => "blue", "label" => "Blue"}
             ]

      assert steps["agree"].options == nil
    end

    test "a snapshot missing its members yields nil rather than raising", %{opts: opts} do
      # `EhSurveys.Submission.load/1` guarantees a `type` only for an answered
      # step, so a stored row can reach here with a snapshot that is not a map.
      # A malformed row is a report a reader can look at; an exception is not.
      record = plain!(opts)
      questions = Map.put(Submission.questions(record), "terms", :not_a_map)
      {:ok, loaded} = Submission.load(Map.put(fields(record), :questions, questions))

      steps = Map.new(Evidence.of(loaded).payload.steps, &{&1.question, &1})

      assert steps["terms"].type == nil
      assert steps["terms"].label == nil
      assert steps["terms"].outcome == :presented
    end
  end

  describe "what is beside the bytes, and what is inside them" do
    test "the payload's eleven other members are the record's", %{opts: opts} do
      record = stored!(opts)
      %{payload: payload} = Evidence.of(record)
      context = Submission.context(record)

      assert payload.assurance == Submission.assurance(record)
      assert payload.canon == Submission.versions(record).canon
      assert payload.flow == Submission.versions(record).flow
      assert payload.channel == context.channel
      assert payload.identity_method == context.identity_method
      assert payload.signer_role == context.signer_role
      assert payload.subject_ref == context.subject_ref
      assert payload.operator_ref == context.operator_ref
      assert payload.device_ref == context.device_ref
      assert DateTime.compare(payload.submitted_at, Submission.submitted_at(record)) == :eq

      assert payload.template == %{
               slug: Submission.definition_slug(record),
               version: Submission.definition_version(record)
             }
    end

    test "the columns the digest does not cover sit beside it", %{opts: opts} do
      record = stored!(opts)
      bundle = Evidence.of(record)

      assert bundle.id == "record-1"
      assert bundle.state == :complete
      assert DateTime.compare(bundle.received_at, Submission.received_at(record)) == :eq
      assert bundle.supersedes == nil
      assert bundle.scope == @tenant
    end

    test "a correction says what it supersedes, and both bundles verify", %{opts: opts} do
      previous = stored!(opts)
      {:ok, definition} = MemoryStore.fetch_definition("conformance", 1, opts)

      draft = Fixtures.draft(definition, id: "draft-2", answers: %{"rating" => 2})

      {:ok, successor} =
        Submission.correct(previous, draft,
          id: "record-2",
          definition: definition,
          path: Fixtures.traverse(definition, draft) |> then(fn {:ok, t} -> t.path end),
          channel: "kiosk",
          identity_method: "operator_witnessed",
          signer_role: "subject",
          ink: %{"sign" => Fixtures.ink()},
          reason: "the rating was wrong",
          flow_version: "flow-v1"
        )

      {:ok, stored} = MemoryStore.put_submission(successor, opts)

      assert Evidence.of(stored).supersedes == {"record-1", "the rating was wrong"}
      assert Evidence.verify(Evidence.of(stored)) == :ok
      assert Evidence.verify(Evidence.of(previous)) == :ok
    end

    test "a withdrawn record says so", %{opts: opts} do
      record = plain!(opts)
      {:ok, withdrawn} = Submission.withdraw(record)

      assert Evidence.of(withdrawn).state == :withdrawn
    end

    test "dedup_key is not in the bundle, because it is a fact about storage" do
      refute :dedup_key in Map.keys(%EhSurveys.Evidence.Bundle{
               state: :complete,
               received_at: ~U[2026-09-07 09:00:00Z],
               payload: nil
             })
    end
  end

  describe "a :plain record" do
    test "exports, with no bytes, no digest and a whole projection", %{opts: opts} do
      record = plain!(opts)
      bundle = Evidence.of(record)

      assert bundle.bytes == nil
      assert bundle.digest == nil
      assert bundle.payload.assurance == :plain
      assert bundle.payload.flow == Submission.versions(record).flow
      assert bundle.payload.steps != []
      assert Enum.any?(bundle.payload.steps, &(not is_nil(&1.value)))
    end

    test "verify/1 says :not_sealed, which is what :plain promises", %{opts: opts} do
      assert Evidence.verify(Evidence.of(plain!(opts))) == :not_sealed
    end

    test "and it is not the same answer as a record whose bytes went missing", %{opts: opts} do
      bundle = Evidence.of(stored!(opts))

      assert Evidence.verify(%{bundle | bytes: nil}) == :incomplete
    end

    test "exports over a store too", %{opts: opts} do
      plain!(opts)

      assert {:ok, bundle} = Evidence.export("plain-1", opts)
      assert bundle.bytes == nil
      assert Evidence.verify(bundle) == :not_sealed
    end
  end

  describe "Inspect" do
    test "a bundle reveals no answer, no coordinate and no byte", %{opts: opts} do
      printed = inspect(Evidence.of(stored!(opts)))

      assert printed =~ "#EhSurveys.Evidence.Bundle<"
      assert printed =~ "bytes redacted"
      assert printed =~ "redacted"
      refute printed =~ "Ada Lovelace"
      refute printed =~ "0.25"
      refute printed =~ "a note long enough"
    end

    test "a :plain bundle prints no byte count where there are no bytes", %{opts: opts} do
      printed = inspect(Evidence.of(plain!(opts)))

      assert printed =~ "bytes: nil"
      assert printed =~ "digest: nil"
      refute printed =~ "bytes redacted"
    end

    test "a partially built bundle still prints, because Inspect must not raise", _ctx do
      # An `Inspect` that raises turns the log line the redaction exists for
      # into a crash, so both implementations are total: neither reaches into
      # a member it has not been given.
      bundle = %EhSurveys.Evidence.Bundle{
        state: :complete,
        received_at: ~U[2026-09-07 09:00:00Z],
        payload: nil
      }

      assert inspect(bundle) =~ "#EhSurveys.Evidence.Bundle<"
      assert inspect(bundle) =~ "payload: nil"
      assert inspect(%{bundle | bytes: :not_bytes}) =~ ":not_bytes"

      payload = %EhSurveys.Evidence.Payload{
        assurance: :sealed,
        canon: "canon-v1",
        channel: "web",
        identity_method: "sso",
        submitted_at: ~U[2026-09-07 09:00:00Z],
        template: nil,
        steps: nil
      }

      assert inspect(payload) =~ "#EhSurveys.Evidence.Payload<"
      assert inspect(%{bundle | payload: payload}) =~ "#EhSurveys.Evidence.Payload<"
    end

    test "a payload printed on its own reveals no answer", %{opts: opts} do
      printed = inspect(Evidence.of(stored!(opts)).payload)

      assert printed =~ "#EhSurveys.Evidence.Payload<"
      refute printed =~ "Ada Lovelace"
    end

    test "a step printed on its own reveals neither its answer nor its ink", %{opts: opts} do
      steps = Map.new(Evidence.of(stored!(opts)).payload.steps, &{&1.question, &1})

      assert inspect(steps["full_name"]) =~ "value: \"redacted\""
      refute inspect(steps["full_name"]) =~ "Ada Lovelace"
      assert inspect(steps["sign"]) =~ "ink: \"redacted\""
      refute inspect(steps["sign"]) =~ "0.25"
      assert inspect(steps["terms"]) =~ "value: nil"
    end
  end

  # --- fixtures ---------------------------------------------------------------

  defp published!(opts, attrs) do
    definition = Fixtures.definition(attrs)
    {:ok, _draft} = MemoryStore.put_definition(definition, opts)

    {:ok, published, _warnings} =
      MemoryStore.publish_definition(definition.slug, definition.version, opts)

    published
  end

  defp stored!(opts, attrs \\ []) do
    definition = published!(opts, Keyword.take(attrs, [:assurance, :retention, :slug]))
    id = Keyword.get(attrs, :id, "record-1")

    draft =
      Fixtures.draft(definition,
        id: "draft_#{id}",
        scope: Keyword.get(attrs, :scope, @tenant)
      )

    record = Fixtures.record(definition, id: id, draft: draft)
    {:ok, stored} = MemoryStore.put_submission(record, opts)
    stored
  end

  # A `:plain` definition holding a consent warns at publication (ADR 0027),
  # and the warning is not this suite's subject, so it is discarded here.
  defp plain!(opts) do
    stored!(opts, assurance: :plain, retention: nil, slug: "plainer", id: "plain-1")
  end

  # The store fixture, for a test that wants the bundle rather than the record.
  defp stored_opts(opts) do
    stored!(opts)
    opts
  end

  defp fields(record) do
    Map.from_struct(record)
  end

  # A fill with all four outcomes on the path: an answered question, a
  # presented statement, a skipped node, a refused one, and a signature.
  defp filled do
    {:ok, definition} =
      Definition.new(
        slug: "outcomes",
        version: 1,
        kind: :consent,
        assurance: :signed,
        signature_required: :none,
        questions: [
          question("agree", :required, %FieldType.Boolean{}),
          question("terms", :optional, %FieldType.Statement{}),
          question("notes", :optional, %FieldType.Text{}),
          colour(),
          question("sign", :blocking, %FieldType.Signature{})
        ],
        entry: "agree",
        edges: %{
          "agree" => [%{target: {:node, "terms"}}],
          "terms" => [%{target: {:node, "notes"}}],
          "notes" => [%{target: {:node, "colour"}}],
          "colour" => [%{target: {:node, "sign"}}],
          "sign" => [%{target: {:terminal, "done"}}]
        }
      )

    {:ok, published, _warnings} = Definition.publish(definition)
    {:ok, grant} = Grant.new(identity_method: "kiosk_operator", subject_ref: "u_1")

    {:ok, _descriptor, state} =
      Runner.start(published, grant,
        channel: "kiosk",
        ttl: {:hours, 1},
        started_at: ~U[2026-09-07 08:00:00.000000Z]
      )

    at = ~U[2026-09-07 08:05:00Z]
    {:ok, _descriptor, state} = Runner.answer(state, "agree", true, now: at)
    {:ok, _descriptor, state} = Runner.outcome(state, "terms", :presented, now: at)
    {:ok, _descriptor, state} = Runner.outcome(state, "notes", :skipped, now: at)
    {:ok, _descriptor, state} = Runner.outcome(state, "colour", :refused, now: at)
    {:ok, _descriptor, state} = Runner.sign(state, "sign", Fixtures.ink(), now: at)

    {:ok, record} =
      Runner.complete(state,
        id: "record-1",
        signer_role: "patient",
        submitted_at: ~U[2026-09-07 08:30:00.123456Z],
        received_at: ~U[2026-09-07 08:30:01.000000Z]
      )

    record
  end

  defp question(key, gate, type) do
    {:ok, question} =
      Question.new(%{key: key, label: "Question #{key}", hint: nil, gate: gate, type: type})

    question
  end

  defp colour do
    {:ok, type} =
      FieldType.SelectOne.from_config(%{
        "options" => [
          %{"value" => "red", "label" => "Red"},
          %{"value" => "blue", "label" => "Blue"}
        ]
      })

    question("colour", :required, type)
  end
end
