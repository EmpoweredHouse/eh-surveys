defmodule EhSurveys.RunnerTest do
  use ExUnit.Case, async: true

  alias EhSurveys.ChatChannel
  alias EhSurveys.Definition
  alias EhSurveys.Descriptor
  alias EhSurveys.FieldType
  alias EhSurveys.Flow
  alias EhSurveys.Grant
  alias EhSurveys.Ink
  alias EhSurveys.Question
  alias EhSurveys.Runner
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Submission

  doctest Runner
  doctest EhSurveys.Flow.Position

  # A screener: a blocking consent, a statement, a branch on age, and two
  # terminals — which is the smallest graph that exercises every rule the
  # runner has to honour.
  defp screener(opts \\ []) do
    {:ok, definition} =
      Definition.new(
        slug: Keyword.get(opts, :slug, "screener"),
        kind: :survey,
        assurance: Keyword.get(opts, :assurance, :plain),
        signature_required: :none
      )

    {:ok, consent} =
      Question.new(%{
        key: "consent",
        label: "Do you consent?",
        gate: :blocking,
        type: %FieldType.Consent{}
      })

    {:ok, terms} =
      Question.new(%{
        key: "terms",
        label: "The terms",
        gate: :optional,
        type: %FieldType.Statement{}
      })

    {:ok, adult} =
      Question.new(%{
        key: "adult",
        label: "18 or over?",
        gate: :required,
        type: %FieldType.Boolean{}
      })

    {:ok, guardian} =
      Question.new(%{
        key: "guardian",
        label: "Your guardian",
        gate: :optional,
        type: %FieldType.Text{}
      })

    {:ok, notes} =
      Question.new(%{
        key: "notes",
        label: "Anything else?",
        gate: :optional,
        type: %FieldType.Text{}
      })

    definition = %{
      definition
      | questions: [consent, terms, adult, guardian, notes],
        entry: "consent",
        edges: %{
          "consent" => [
            %{guard: ["eq", "consent", false], target: {:terminal, "declined"}},
            %{target: {:node, "terms"}}
          ],
          "terms" => [%{target: {:node, "adult"}}],
          "adult" => [
            %{guard: ["eq", "adult", false], target: {:node, "guardian"}},
            %{target: {:node, "notes"}}
          ],
          "guardian" => [%{target: {:node, "notes"}}],
          "notes" => [%{target: {:terminal, "done"}}]
        }
    }

    # Two warnings, and both are correct: `adult` is `:required` and a terminal
    # can be reached without it, and its own edge's guard can be unknown for
    # the same reason. A warning never blocks publication, which is the point
    # of it being one.
    {:ok, published, _warnings} = Definition.publish(definition)
    published
  end

  defp grant do
    {:ok, grant} = Grant.new(identity_method: "operator_witnessed", subject_ref: "s1")
    grant
  end

  defp start(definition \\ nil, opts \\ []) do
    definition = definition || screener()
    defaults = if Keyword.has_key?(opts, :expires_at), do: [], else: [ttl: {:hours, 2}]

    {:ok, descriptor, state} =
      Runner.start(
        definition,
        grant(),
        Keyword.merge([channel: "kiosk", id: "draft-1"] ++ defaults, opts)
      )

    {descriptor, state}
  end

  defp asking(state), do: state |> Runner.descriptor() |> Descriptor.asking()

  # [name -> age -> notes] -> later, with the first three on one page.
  defp paged do
    {:ok, definition} =
      Definition.new(slug: "paged", kind: :survey, assurance: :plain, signature_required: :none)

    questions =
      for {key, label, type, section} <- [
            {"name", "Your name", %FieldType.Text{}, 0},
            {"age", "Your age", %FieldType.Number{}, 0},
            {"notes", "Anything else?", %FieldType.Text{}, 0},
            {"later", "One more thing", %FieldType.Text{}, nil}
          ] do
        {:ok, question} =
          Question.new(%{
            key: key,
            label: label,
            gate: :optional,
            type: type,
            section: section
          })

        question
      end

    {:ok, published, []} =
      Definition.publish(%{
        definition
        | questions: questions,
          entry: "name",
          edges: %{
            "name" => [%{target: {:node, "age"}}],
            "age" => [%{target: {:node, "notes"}}],
            "notes" => [%{target: {:node, "later"}}],
            "later" => [%{target: {:terminal, "done"}}]
          },
          sections: [%EhSurveys.Section{title: "About you"}]
      })

    published
  end

  describe "the graph decides the order" do
    test "the first question is the definition's entry, not the first question declared" do
      {descriptor, _state} = start()

      assert Descriptor.asking(descriptor).key == "consent"
      assert descriptor.status == :asking
      assert descriptor.path == []
    end

    test "a caller cannot choose the sequence: an unreached question is refused" do
      {_descriptor, state} = start()

      assert {:error, [{"notes", {message, opts}}]} = Runner.answer(state, "notes", "hello")
      assert message =~ "has not been presented"
      assert opts[:page] == ["consent"]
    end

    test "the path and the terminal come from the graph's own guards" do
      {_descriptor, state} = start()
      {:ok, descriptor, _state} = Runner.answer(state, "consent", false)

      assert descriptor.status == :complete
      assert descriptor.terminal == "declined"
      assert descriptor.path == [%{question: "consent", edge: 0, outcome: :answered}]
    end

    test "a definition that is not published cannot be filled" do
      {:ok, draft} =
        Definition.new(
          slug: "screener",
          kind: :survey,
          assurance: :plain,
          signature_required: :none
        )

      assert {:error, [definition: {message, []}]} = Runner.start(draft, grant(), channel: "kiosk")
      assert message =~ "must be published"
    end
  end

  describe "a page" do
    test "offers every question of it, and any of them may be answered first" do
      {descriptor, state} = start(paged())

      assert Enum.map(descriptor.questions, & &1.key) == ["name", "age", "notes"]

      {:ok, descriptor, state} = Runner.answer(state, "notes", "nothing")

      assert Enum.map(descriptor.questions, & &1.key) == ["name", "age", "notes"]
      assert asking(state).key == "name"

      {:ok, _descriptor, state} = Runner.answer(state, "age", 37)

      assert asking(state).key == "name"
    end

    test "advances only once every question of it carries an outcome" do
      {_descriptor, state} = start(paged())
      {:ok, _d, state} = Runner.answer(state, "name", "Ada")
      {:ok, _d, state} = Runner.answer(state, "age", 37)

      assert asking(state).key == "notes"

      {:ok, descriptor, state} = Runner.answer(state, "notes", "nothing")

      assert Enum.map(descriptor.questions, & &1.key) == ["later"]
      assert descriptor.section == nil

      {:ok, descriptor, _state} = Runner.answer(state, "later", "x")

      assert descriptor.status == :complete
    end

    test "takes an outcome for any question of it" do
      {_descriptor, state} = start(paged())

      assert {:ok, _d, state} = Runner.outcome(state, "notes", :skipped)
      assert {:ok, _d, state} = Runner.outcome(state, "age", :refused)
      assert asking(state).key == "name"
    end

    test "still refuses a question the route has not reached, naming the page" do
      {_descriptor, state} = start(paged())

      assert {:error, [{"later", {message, opts}}]} = Runner.answer(state, "later", "x")
      assert message =~ "has not been presented"
      assert opts[:page] == ["name", "age", "notes"]
    end

    test "records the path in traversal order, whatever order the page was filled in" do
      {_descriptor, state} = start(paged())
      {:ok, _d, state} = Runner.answer(state, "notes", "nothing")
      {:ok, _d, state} = Runner.answer(state, "age", 37)
      {:ok, _d, state} = Runner.answer(state, "name", "Ada")
      {:ok, descriptor, _state} = Runner.answer(state, "later", "x")

      assert Enum.map(descriptor.path, & &1.question) == ["name", "age", "notes", "later"]
    end
  end

  describe "there is no cursor" do
    test "changing a branching answer reroutes, and the abandoned step leaves the path" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)
      {:ok, _d, state} = Runner.answer(state, "adult", false)

      assert asking(state).key == "guardian"

      {:ok, _d, state} = Runner.answer(state, "guardian", "Ada Lovelace")
      assert asking(state).key == "notes"

      # The branching answer changes. The route no longer passes through
      # `guardian`, so it is not on the path — and the fill jumps to the node
      # the new route reaches that has no outcome yet, which is none of them:
      # `notes` was never answered, so that is where it lands.
      {:ok, descriptor, state} = Runner.answer(state, "adult", true)

      assert asking(state).key == "notes"
      refute "guardian" in Enum.map(descriptor.path, & &1.question)
      assert Enum.map(descriptor.path, & &1.question) == ["consent", "terms", "adult"]
    end

    test "the abandoned answer stays in the draft and returns with the branch" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)
      {:ok, _d, state} = Runner.answer(state, "adult", false)
      {:ok, _d, state} = Runner.answer(state, "guardian", "Ada Lovelace")
      {:ok, _d, state} = Runner.answer(state, "adult", true)

      # flow-v1 §6.4.1: the draft keeps it, so changing an answer is not losing
      # work.
      assert Runner.draft(state).answers["guardian"] == "Ada Lovelace"

      {:ok, descriptor, state} = Runner.answer(state, "adult", false)

      assert asking(state).key == "notes"
      assert "guardian" in Enum.map(descriptor.path, & &1.question)
      assert Descriptor.asking(descriptor).key == "notes"
    end

    test "an answer on an abandoned branch is not in the record" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)
      {:ok, _d, state} = Runner.answer(state, "adult", false)
      {:ok, _d, state} = Runner.answer(state, "guardian", "Ada Lovelace")
      {:ok, _d, state} = Runner.answer(state, "adult", true)
      {:ok, _d, state} = Runner.answer(state, "notes", "no")

      {:ok, record} = Runner.complete(state, id: "rec-1")

      # §6.4.2: pruned to the path. The draft still holds it.
      refute Map.has_key?(Submission.answers(record), "guardian")
      assert Runner.draft(state).answers["guardian"] == "Ada Lovelace"
    end

    test "resuming recomputes rather than replaying" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)

      definition = Runner.definition(state)

      {:ok, descriptor, resumed} =
        Runner.resume(definition, Runner.draft(state), grant(), channel: "kiosk")

      assert Descriptor.asking(descriptor).key == "adult"
      assert Runner.position(resumed) == Runner.position(state)
    end
  end

  describe "a failed cast" do
    test "is a reprompt, and moves nothing" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)

      before = Runner.draft(state)

      assert {:reprompt, errors, descriptor, reprompted} = Runner.answer(state, "adult", "perhaps")

      assert [{"adult", _reason}] = errors
      assert Runner.draft(reprompted) == before
      assert Runner.position(reprompted) == Runner.position(state)
      assert Descriptor.asking(descriptor).key == "adult"
      assert Enum.map(descriptor.path, & &1.question) == ["consent", "terms"]
      assert descriptor.errors["adult"] != []
    end

    test "leaves the record identical however many times it happens" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)

      state =
        Enum.reduce(1..5, state, fn _attempt, state ->
          {:reprompt, _errors, _descriptor, state} = Runner.answer(state, "adult", "perhaps")
          state
        end)

      {:ok, _d, state} = Runner.answer(state, "adult", true)
      {:ok, _d, state} = Runner.answer(state, "notes", "none")
      {:ok, record} = Runner.complete(state, id: "rec-1")

      assert Enum.map(Submission.path(record), & &1.question) == [
               "consent",
               "terms",
               "adult",
               "notes"
             ]
    end

    test "the next accepted transition clears the errors" do
      {_descriptor, state} = start()
      {:reprompt, _errors, _d, state} = Runner.answer(state, "consent", "perhaps")
      {:ok, descriptor, _state} = Runner.answer(state, "consent", true)

      assert descriptor.errors == %{}
    end
  end

  describe "outcomes" do
    test "a blocking question cannot be skipped, and asking again is the answer" do
      {_descriptor, state} = start()

      assert {:reprompt, [{"consent", {message, opts}}], _descriptor, reprompted} =
               Runner.outcome(state, "consent", :skipped)

      assert message =~ "cannot be"
      assert opts[:gate] == :blocking
      assert Runner.draft(reprompted).outcomes == %{}
    end

    test "a statement carries `:presented` and nothing else" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)

      assert {:error, [{"terms", {message, _opts}}]} = Runner.outcome(state, "terms", :skipped)
      assert message =~ "carries only"

      assert {:ok, _d, state} = Runner.outcome(state, "terms", :presented)
      assert asking(state).key == "adult"
    end

    test "`:presented` belongs to a statement and to nothing else" do
      {_descriptor, state} = start()

      assert {:error, [{"consent", {message, _opts}}]} =
               Runner.outcome(state, "consent", :presented)

      assert message =~ "only a"
    end

    test "`:answered` is not an outcome to record; it comes with a value" do
      {_descriptor, state} = start()

      assert {:error, [{"consent", {message, opts}}]} = Runner.outcome(state, "consent", :answered)
      assert message =~ "comes with a value"
      assert opts[:function] == "answer/4"
    end

    test "a term that is not an outcome is an error rather than a reprompt" do
      {_descriptor, state} = start()

      assert {:error, [{"consent", {message, _opts}}]} = Runner.outcome(state, "consent", :maybe)
      assert message =~ "must be one of"
    end

    test "a statement's own rule is not the gate's, whatever the gate says" do
      # The refusal comes from the statement rule — a caller's defect, which a
      # loop must not re-ask for — and it must say so whether or not the gate
      # would also have refused. Reading the gate alone made a `:blocking`
      # statement a reprompt and a `:required` one an error, for the same call
      # and the same reason.
      {:ok, definition} =
        Definition.new(slug: "terms", kind: :survey, assurance: :plain, signature_required: :none)

      for gate <- [:optional, :required, :blocking] do
        {:ok, statement} =
          Question.new(%{key: "terms", label: "T", gate: gate, type: %FieldType.Statement{}})

        {:ok, published, _warnings} =
          Definition.publish(%{
            definition
            | questions: [statement],
              entry: "terms",
              edges: %{"terms" => [%{target: {:terminal, "done"}}]}
          })

        {:ok, _d, state} = Runner.start(published, grant(), channel: "kiosk", ttl: {:hours, 1})

        assert {:error, [{"terms", {message, _opts}}]} = Runner.outcome(state, "terms", :skipped)
        assert message =~ "carries only"
      end
    end

    test "skipping an optional question records it and advances" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)
      {:ok, _d, state} = Runner.answer(state, "adult", true)
      {:ok, descriptor, _state} = Runner.outcome(state, "notes", :skipped)

      assert descriptor.status == :complete
      assert List.last(descriptor.path) == %{question: "notes", edge: 0, outcome: :skipped}
    end

    test "recording a non-answer clears the value that was held" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)
      {:ok, _d, state} = Runner.answer(state, "adult", true)
      {:ok, _d, state} = Runner.answer(state, "notes", "something")
      {:ok, _d, state} = Runner.outcome(state, "notes", :refused)

      refute Map.has_key?(Runner.draft(state).answers, "notes")
    end
  end

  describe "signatures" do
    test "are signed rather than answered, and the geometry reaches the record" do
      definition = Fixtures.definition(assurance: :sealed)
      {:ok, published, []} = Definition.publish(definition)
      {:ok, _d, state} = Runner.start(published, grant(), channel: "kiosk", ttl: {:hours, 1})

      state = fill_fixture(state)

      {:ok, record} = Runner.complete(state, id: "rec-1", signer_role: "subject")

      assert Map.keys(Submission.ink(record)) == ["sign"]
      refute Map.has_key?(Submission.answers(record), "sign")
      assert Submission.verify(record) == :ok
    end

    test "cannot be answered, because a signature solicits no answer" do
      definition = Fixtures.definition(assurance: :sealed)
      {:ok, published, []} = Definition.publish(definition)
      {:ok, _d, state} = Runner.start(published, grant(), channel: "kiosk", ttl: {:hours, 1})
      state = fill_fixture(state, until: "sign")

      assert {:reprompt, [{"sign", _reason}], _descriptor, _state} =
               Runner.answer(state, "sign", "scribble")
    end

    test "geometry outside the range is a reprompt, not a crash" do
      definition = Fixtures.definition(assurance: :sealed)
      {:ok, published, []} = Definition.publish(definition)
      {:ok, _d, state} = Runner.start(published, grant(), channel: "kiosk", ttl: {:hours, 1})
      state = fill_fixture(state, until: "sign")

      bad = %{"h" => 200, "strokes" => [[[0.0, 1.5]]], "w" => 400}

      assert {:reprompt, [{"sign", {message, opts}}], _descriptor, reprompted} =
               Runner.sign(state, "sign", bad)

      assert message =~ "coordinate outside"
      assert opts[:range] == "0..1"
      assert Runner.draft(reprompted).ink == %{}
    end

    test "an `EhSurveys.Ink` struct and its payload are the same capture" do
      definition = Fixtures.definition(assurance: :sealed)
      {:ok, published, []} = Definition.publish(definition)
      {:ok, _d, state} = Runner.start(published, grant(), channel: "kiosk", ttl: {:hours, 1})
      state = fill_fixture(state, until: "sign")

      {:ok, ink} = Ink.new(%{strokes: [[[0.0, 0.0], [1.0, 1.0]]], w: 400, h: 200})
      {:ok, _d, from_struct} = Runner.sign(state, "sign", ink)
      {:ok, _d, from_payload} = Runner.sign(state, "sign", Ink.to_payload(ink))

      assert Runner.draft(from_struct).ink == Runner.draft(from_payload).ink
    end

    test "only a signature is signed" do
      {_descriptor, state} = start()

      assert {:error, [{"consent", {message, _opts}}]} =
               Runner.sign(state, "consent", %{"h" => 1, "strokes" => [[[0.0, 0.0]]], "w" => 1})

      assert message =~ "only a"
    end

    test "declining after signing leaves no geometry behind" do
      definition = Fixtures.definition(assurance: :plain)
      # A `:plain` form holding a consent and a signature warns at publish, and
      # the warning is `EhSurveys.DefinitionTest`'s subject rather than this
      # test's: what is asserted here is that a refusal drops the geometry.
      {:ok, published, _warnings} = Definition.publish(definition)
      {:ok, _d, state} = Runner.start(published, grant(), channel: "kiosk", ttl: {:hours, 1})
      state = fill_fixture(state, until: "sign")

      {:ok, _d, state} = Runner.sign(state, "sign", Fixtures.ink())
      assert map_size(Runner.draft(state).ink) == 1

      {:ok, _d, state} = Runner.outcome(state, "sign", :skipped)
      assert Runner.draft(state).ink == %{}
    end
  end

  describe "completion" do
    test "is refused while a question is still being asked, and names it" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)

      assert {:error, [path: {message, opts}]} = Runner.complete(state, id: "rec-1")
      assert message =~ "has not reached a terminal"
      assert opts[:node] == "terms"
    end

    test "is never inferred: reaching a terminal only makes it available" do
      {_descriptor, state} = start()
      {:ok, descriptor, state} = Runner.answer(state, "consent", false)

      assert descriptor.status == :complete
      assert descriptor.actions == [%{action: :complete}]
      # Nothing was sealed by answering.
      assert {:ok, _record} = Runner.complete(state, id: "rec-1")
    end

    test "refuses an option the runner owns rather than letting it disagree" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", false)

      assert {:error, errors} = Runner.complete(state, id: "rec-1", channel: "elsewhere")
      assert [{:channel, {message, []}}] = errors
      assert message =~ "supplied by the runner"
    end

    test "the record's path is the position's, and its channel is the state's" do
      {_descriptor, state} = start(screener(assurance: :sealed))
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)
      {:ok, _d, state} = Runner.answer(state, "adult", true)
      {:ok, _d, state} = Runner.answer(state, "notes", "fine")

      {:ok, record} = Runner.complete(state, id: "rec-1")

      assert Enum.map(Submission.path(record), & &1.question) == [
               "consent",
               "terms",
               "adult",
               "notes"
             ]

      assert Submission.context(record).channel == "kiosk"
      assert Submission.versions(record) == %{canon: "canon-v1", flow: "flow-v1"}
      assert Submission.verify(record) == :ok
    end

    test "a correction supersedes and the predecessor keeps verifying" do
      {_descriptor, state} = start(screener(assurance: :sealed))
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)
      {:ok, _d, state} = Runner.answer(state, "adult", true)
      {:ok, _d, state} = Runner.answer(state, "notes", "fine")
      {:ok, first} = Runner.complete(state, id: "rec-1")

      {:ok, _d, state} = Runner.answer(state, "notes", "actually, not fine")
      {:ok, second} = Runner.correct(state, first, id: "rec-2", reason: "a typo")

      assert Submission.supersedes(second) == {"rec-1", "a typo"}
      assert Submission.verify(first) == :ok
      assert Submission.verify(second) == :ok
      assert Submission.answers(second)["notes"] == "actually, not fine"
    end
  end

  describe "the channel" do
    test "is required, because a record names the medium it was presented through" do
      assert {:error, [channel: {message, opts}]} =
               Runner.start(screener(), grant(), ttl: {:hours, 1})

      assert message =~ "is required"
      assert opts[:clause] == "canon-v1 §6.2.1"
    end

    test "normalises a reply the field type would not have accepted" do
      {:ok, _d, state} =
        Runner.start(screener(), grant(), channel: ChatChannel, ttl: {:hours, 1})

      {:ok, descriptor, _state} = Runner.answer(state, "consent", "yeah")

      assert Descriptor.asking(descriptor).key == "terms"
    end

    test "reprompts for a reply that is neither an answer nor an error" do
      {:ok, _d, state} =
        Runner.start(screener(), grant(), channel: ChatChannel, ttl: {:hours, 1})

      assert {:reprompt, [{"consent", {message, opts}}], _descriptor, moved} =
               Runner.answer(state, "consent", "maybe")

      assert message == "reply %{options}"
      assert opts[:options] == "YES or NO"
      assert Runner.draft(moved).answers == %{}
    end

    test "supplies the medium's name, so the record does not restate it" do
      {:ok, descriptor, _state} =
        Runner.start(screener(), grant(), channel: ChatChannel, ttl: {:hours, 1})

      assert descriptor.channel == "chat"
    end

    test "refuses a definition it cannot present, before the fill starts" do
      definition = Fixtures.definition(assurance: :plain)
      # As above: the `:plain` warning is not what this test is about.
      {:ok, published, _warnings} = Definition.publish(definition)

      assert {:error, errors} =
               Runner.start(published, grant(), channel: ChatChannel, ttl: {:hours, 1})

      by_key = Map.new(errors, fn {key, {message, _opts}} -> {key, message} end)

      assert by_key["sign"] =~ "cannot capture handwriting"
      assert by_key["priorities"] =~ "cannot present"
    end

    test "refuses a module that is not one" do
      assert {:error, [channel: {message, opts}]} =
               Runner.start(screener(), grant(), channel: MyApp.NotAChannel, ttl: {:hours, 1})

      assert message =~ "does not implement"
      assert opts[:behaviour] == EhSurveys.Channel
    end
  end

  describe "the draft" do
    test "expires, and a fill past its expiry is an error rather than a reprompt" do
      {_descriptor, state} =
        start(nil, expires_at: ~U[2026-01-01 00:00:00Z], started_at: ~U[2025-12-31 00:00:00Z])

      assert {:error, [expires_at: {message, _opts}]} =
               Runner.answer(state, "consent", true, now: ~U[2026-01-02 00:00:00Z])

      assert message =~ "expired"
    end

    test "carries the grant's attribution, and a resumption with another grant is refused" do
      {_descriptor, state} = start()
      {:ok, other} = Grant.new(identity_method: "operator_witnessed", subject_ref: "s2")

      assert {:error, [{:subject_ref, {message, _opts}}]} =
               Runner.resume(Runner.definition(state), Runner.draft(state), other, channel: "kiosk")

      assert message =~ "on the draft it is resuming"
    end

    test "cannot be resumed carrying questions that are not the pinned version's" do
      # A draft carries its questions and does not own them. A store that built
      # one itself and handed back a stale or partial set is refused here,
      # rather than raising out of the descriptor when the graph names a key
      # the draft does not carry.
      {_descriptor, state} = start()
      draft = Runner.draft(state)

      for questions <- [%{}, Map.delete(draft.questions, "notes")] do
        assert {:error, [questions: {message, opts}]} =
                 Runner.resume(
                   Runner.definition(state),
                   %{draft | questions: questions},
                   grant(),
                   channel: "kiosk"
                 )

        assert message =~ "reloads them from the published version"
        assert opts[:slug] == "screener"
      end
    end

    test "cannot be resumed against a different definition version" do
      {_descriptor, state} = start()
      other = screener(slug: "other")

      assert {:error, [definition: {message, _opts}]} =
               Runner.resume(other, Runner.draft(state), grant(), channel: "kiosk")

      assert message =~ "was opened against"
    end

    test "is replaced only by the same fill" do
      {_descriptor, state} = start()
      {:ok, _d, other} = Runner.answer(state, "consent", true)

      assert {:ok, ^state} = Runner.put_draft(state, Runner.draft(state))
      assert {:error, [draft: {message, _opts}]} = Runner.put_draft(state, Runner.draft(other))
      assert message =~ "is not the draft this state is running"
    end
  end

  describe "the arities the design shows" do
    test "start/2 and complete/1 exist, and refuse what they must" do
      # `docs/design.md` §4 writes `Runner.start(definition, grant)`, so the
      # arity is real — and with no channel it refuses, because a record names
      # the medium it was presented through.
      assert {:error, [channel: _reason]} = Runner.start(screener(), grant())

      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", false)

      assert {:ok, record} = Runner.complete(state)
      assert Submission.id(record) == nil
    end

    test "resume/3 defaults its options, and then has no channel either" do
      {_descriptor, state} = start()

      assert {:error, [channel: _reason]} =
               Runner.resume(Runner.definition(state), Runner.draft(state), grant())
    end
  end

  describe "what cannot be run" do
    test "a definition marked published whose content is not a graph" do
      # The struct is public, so a definition can carry `status: :published`
      # without ever having been through `publish/2`. Analysis answers, and
      # the fill does not start.
      broken = %{screener() | edges: %{}}

      assert {:error, errors} = Runner.start(broken, grant(), channel: "kiosk", ttl: {:hours, 1})
      assert errors != []
    end

    test "a draft holding an outcome for something that is not a node" do
      {_descriptor, state} = start()
      draft = Runner.draft(state)
      stray = %{draft | outcomes: Map.put(draft.outcomes, "elsewhere", :skipped)}

      assert {:error, [outcomes: {message, opts}]} =
               Runner.resume(Runner.definition(state), stray, grant(), channel: "kiosk")

      assert message =~ "is not a node"
      assert opts[:key] == "elsewhere"
    end

    test "a channel that is neither a name nor a module" do
      for given <- [42, "", {:chat, 1}] do
        assert {:error, [channel: {message, opts}]} =
                 Runner.start(screener(), grant(), channel: given, ttl: {:hours, 1})

        assert message =~ "must be a medium name" or message =~ "is required"
        assert opts[:behaviour] == EhSurveys.Channel or opts[:clause] == "canon-v1 §6.2.1"
      end
    end

    test "a channel whose normaliser answers with something that is not an outcome" do
      defmodule Confused do
        @moduledoc false
        @behaviour EhSurveys.Channel

        @impl EhSurveys.Channel
        def capabilities do
          {:ok, capabilities} = EhSurveys.Channel.Capabilities.new(name: "confused")
          capabilities
        end

        @impl EhSurveys.Channel
        def normalize(_question, _raw), do: nil
      end

      {:ok, _d, state} =
        Runner.start(screener(), grant(), channel: Confused, ttl: {:hours, 1})

      assert {:error, [channel: {message, _opts}]} = Runner.answer(state, "consent", true)
      assert message =~ "is not an outcome of"
    end

    test "a key that is not a question of the definition at all" do
      {_descriptor, state} = start()

      assert {:error, [{"invented", {message, []}}]} = Runner.answer(state, "invented", "x")
      assert message == "is not a question of this definition"
    end

    test "answering after the fill has reached a terminal says so" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)
      {:ok, _d, state} = Runner.answer(state, "adult", true)
      {:ok, _d, state} = Runner.outcome(state, "notes", :skipped)

      assert {:error, [{"guardian", {_message, opts}}]} =
               Runner.answer(state, "guardian", "somebody")

      assert opts[:terminal] == "done"
    end
  end

  describe "without a grant" do
    test "a fill runs, and completion needs the identity method stated" do
      definition = screener()

      {:ok, _d, state} = Runner.start(definition, nil, channel: "kiosk", ttl: {:hours, 1})
      {:ok, _d, state} = Runner.answer(state, "consent", false)

      assert {:error, [identity_method: _reason]} = Runner.complete(state, id: "rec-1")

      assert {:ok, record} =
               Runner.complete(state, id: "rec-1", identity_method: "operator_witnessed")

      assert Submission.context(record).identity_method == "operator_witnessed"
    end

    test "resuming without one checks no attribution, because there is none to check" do
      definition = screener()
      {:ok, _d, state} = Runner.start(definition, nil, channel: "kiosk", ttl: {:hours, 1})

      assert {:ok, _descriptor, _resumed} =
               Runner.resume(definition, Runner.draft(state), nil, channel: "kiosk")
    end
  end

  describe "the state" do
    test "does not print a respondent's answers" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)

      printed = inspect(state)

      assert printed =~ "1 redacted"
      refute printed =~ "consent\" => true"
    end
  end

  describe "advance and traverse agree" do
    test "a completed position produces the traversal traverse/3 produces" do
      {_descriptor, state} = start()
      {:ok, _d, state} = Runner.answer(state, "consent", true)
      {:ok, _d, state} = Runner.outcome(state, "terms", :presented)
      {:ok, _d, state} = Runner.answer(state, "adult", true)
      {:ok, _d, state} = Runner.answer(state, "notes", "fine")

      draft = Runner.draft(state)
      graph = Flow.Analysis.run(Runner.definition(state)).graph

      {:ok, traversed} = Flow.traverse(graph, draft.answers, draft.outcomes)
      {:ok, from_position} = EhSurveys.Flow.Position.traversal(Runner.position(state))

      assert traversed == from_position
    end

    test "advance stops where traverse would have skipped" do
      graph = Flow.Analysis.run(screener()).graph

      {:ok, traversed} = Flow.traverse(graph, %{"consent" => true}, %{})
      {:ok, position} = Flow.advance(graph, %{"consent" => true}, %{})

      assert Enum.map(traversed.path, &{&1.question, &1.outcome}) == [
               {"consent", :answered},
               {"terms", :presented},
               {"adult", :skipped},
               {"notes", :skipped}
             ]

      assert position.next == {:question, "terms"}
      assert Enum.map(position.steps, & &1.question) == ["consent"]
    end
  end

  # Answers every question of the conformance fixture in graph order, which is
  # what a delivery loop does — read the descriptor, act on the field it names.
  defp fill_fixture(state, opts \\ []) do
    until = Keyword.get(opts, :until)
    answers = Fixtures.answers()

    Enum.reduce_while(1..20, state, fn _step, state ->
      case asking(state) do
        nil ->
          {:halt, state}

        %{key: ^until} ->
          {:halt, state}

        field ->
          {:cont, respond(state, field, answers)}
      end
    end)
  end

  defp respond(state, %{type: "statement", key: key}, _answers) do
    {:ok, _d, state} = Runner.outcome(state, key, :presented)
    state
  end

  defp respond(state, %{type: "signature", key: key}, _answers) do
    {:ok, _d, state} = Runner.sign(state, key, Fixtures.ink())
    state
  end

  defp respond(state, %{key: key}, answers) do
    {:ok, _d, state} = Runner.answer(state, key, Map.fetch!(answers, key))
    state
  end
end
