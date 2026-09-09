# A host type whose cast value is a struct `jsonb` does not carry, so that the
# draft mapper has something to refuse. No built-in type produces one: `date`
# and `time` are the two that come close, and both are written in the textual
# form they cast back from.
defmodule EhSurveys.Store.DraftTest.Instant do
  @moduledoc false
  defstruct []
end

defimpl EhSurveys.FieldType, for: EhSurveys.Store.DraftTest.Instant do
  def name(_field), do: "instant"
  def config(_field), do: %{}
  def solicits_answer?(_field), do: true
  def options(_field), do: nil
  def guard_operators(_field), do: %{}
  def cast(_field, %DateTime{} = value), do: {:ok, value}
  def cast(_field, _raw), do: {:error, {"is not an instant", []}}
  def canonical_value(_field, value), do: DateTime.to_iso8601(value)
end

defmodule EhSurveys.Store.DraftTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.FieldType
  alias EhSurveys.Question
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Store.Draft, as: Row
  alias EhSurveys.Store.DraftTest.Instant

  doctest Row

  defp published(opts \\ []) do
    {:ok, published, _warnings} = Definition.publish(Fixtures.definition(opts))
    published
  end

  defp row!(draft) do
    {:ok, row} = Row.to_row(draft)
    row
  end

  describe "what the row carries" do
    test "the state, tagged with the shape it was written in" do
      row = row!(Fixtures.draft(published()))

      assert row.state["v"] == Row.state_version()
      assert row.state["outcomes"]["terms"] == "presented"
      assert row.state["outcomes"]["age"] == "answered"
    end

    test "a date and a time in the textual form their own type casts back" do
      row = row!(Fixtures.draft(published()))

      assert row.state["answers"]["seen_on"] == "2026-09-07"
      assert row.state["answers"]["seen_at"] == "09:05"
    end

    test "a selection in the order the respondent gave it, not the canonical one" do
      row = row!(Fixtures.draft(published()))

      assert row.state["answers"]["symptoms"] == ["fever", "cough"]
    end

    test "the scope as a tagged envelope, and the questions not at all" do
      row = row!(Fixtures.draft(published()))

      assert String.starts_with?(row.scope, EhSurveys.Store.Scope.tag())
      refute Map.has_key?(row, :questions)
    end

    test "no version token for a draft that has never been stored" do
      assert is_nil(row!(Fixtures.draft(published())).lock_version)
    end

    test "the moments at the precision the columns hold" do
      definition = published()

      draft =
        Fixtures.draft(definition,
          started_at: ~U[2026-09-07 08:00:00Z],
          expires_at: ~U[2026-09-07 10:00:00Z]
        )

      row = row!(draft)

      assert row.started_at == ~U[2026-09-07 08:00:00.000000Z]
      assert row.expires_at == ~U[2026-09-07 10:00:00.000000Z]
      assert row.updated_at == ~U[2026-09-07 08:00:00.000000Z]
    end
  end

  describe "the round trip" do
    test "returns every answer as the value the draft held" do
      definition = published()
      draft = Fixtures.draft(definition)

      assert {:ok, loaded} = Row.from_row(row!(draft), definition)
      assert loaded.answers == draft.answers
      assert loaded.outcomes == draft.outcomes
      assert loaded.scope == draft.scope
    end

    test "reloads the questions from the definition rather than from the row" do
      definition = published()

      assert {:ok, loaded} = Row.from_row(row!(Fixtures.draft(definition)), definition)
      assert map_size(loaded.questions) == length(definition.questions)
    end

    test "keeps the version token the row carries" do
      definition = published()
      row = %{row!(Fixtures.draft(definition)) | lock_version: 7}

      assert {:ok, loaded} = Row.from_row(row, definition)
      assert loaded.lock_version == 7
    end
  end

  describe "a draft a store must not write" do
    test "refuses an answer whose cast value is a struct jsonb cannot hold" do
      {:ok, question} =
        Question.new(%{key: "when", label: "When?", gate: :optional, type: %Instant{}})

      {:ok, definition} =
        Definition.new(
          slug: "instants",
          kind: :survey,
          assurance: :plain,
          signature_required: :none,
          questions: [question],
          entry: "when",
          edges: %{"when" => [%{target: {:terminal, "done"}}]}
        )

      {:ok, published, _warnings} = Definition.publish(definition)

      {:ok, draft} =
        Draft.new(%{definition: published, questions: [question], ttl: {:hours, 1}})

      {:ok, draft} = Draft.put_answer(draft, "when", ~U[2026-09-07 08:00:00Z])

      assert {:error, [{"when", {message, _options}}]} = Row.to_row(draft)
      assert message =~ "in-flight state cannot hold"
    end

    test "refuses an answer for a question the definition does not declare" do
      definition = published()
      draft = Fixtures.draft(definition)
      broken = %{draft | answers: Map.put(draft.answers, "ghost", "value")}

      assert {:error, [{"ghost", {message, []}}]} = Row.to_row(broken)
      assert message =~ "not a question of this definition"
    end

    test "refuses a scope that is not data" do
      definition = published()

      assert {:error, [scope: {_message, [term: :pid]}]} =
               Row.to_row(Fixtures.draft(definition, scope: %{"who" => self()}))
    end

    test "refuses an outcome that is not one of the four" do
      definition = published()
      draft = Fixtures.draft(definition)
      broken = %{draft | outcomes: Map.put(draft.outcomes, "agree", {:not, :an, :atom})}

      assert {:error, [{"agree", {message, _options}}]} = Row.to_row(broken)
      assert message =~ "must be one of"
    end

    test "refuses a moment that is not one" do
      definition = published()
      draft = %{Fixtures.draft(definition) | updated_at: "yesterday"}

      assert {:error, [updated_at: _]} = Row.to_row(draft)
    end
  end

  describe "a row a store must not return" do
    test "refuses a state shape this version does not read" do
      definition = published()
      row = row!(Fixtures.draft(definition))

      assert {:error, [state: {message, options}]} =
               Row.from_row(%{row | state: %{"v" => 99}}, definition)

      assert message =~ "was written in shape"
      assert options[:version] == 99
    end

    test "refuses a state that is not a stored state at all" do
      definition = published()
      row = row!(Fixtures.draft(definition))

      assert {:error, [state: {"is not a stored draft state", []}]} =
               Row.from_row(%{row | state: %{"answers" => %{}}}, definition)
    end

    test "refuses a definition that is not the one the draft was opened against" do
      definition = published()
      row = row!(Fixtures.draft(definition))

      assert {:error, [definition: {message, _options}]} =
               Row.from_row(row, published(slug: "elsewhere"))

      assert message =~ "the draft was opened against"
    end

    test "refuses an answer the published definition would no longer accept" do
      definition = published()
      row = row!(Fixtures.draft(definition))
      broken = put_in(row.state["answers"]["age"], 500)

      assert {:error, [{"age", {message, options}}]} = Row.from_row(broken, definition)
      assert message =~ "is above"
      assert options[:max] == 120
    end

    test "refuses an answer for a question the definition does not declare" do
      definition = published()
      row = row!(Fixtures.draft(definition))
      broken = put_in(row.state["answers"]["ghost"], "value")

      assert {:error, [{"ghost", {message, _options}}]} = Row.from_row(broken, definition)
      assert message =~ "not a question of"
    end

    test "refuses an outcome nothing declares" do
      definition = published()
      row = row!(Fixtures.draft(definition))
      broken = put_in(row.state["outcomes"]["age"], "abandoned")

      assert {:error, [{"age", {message, _options}}]} = Row.from_row(broken, definition)
      assert message =~ "must be one of"
    end

    test "refuses a scope this node cannot read" do
      definition = published()
      row = %{row!(Fixtures.draft(definition)) | scope: "ehs9-elsewhere"}

      assert {:error, [scope: _]} = Row.from_row(row, definition)
    end

    test "refuses a row the constructor would refuse" do
      definition = published()
      row = %{row!(Fixtures.draft(definition)) | expires_at: ~U[2020-01-01 00:00:00.000000Z]}

      assert {:error, [expires_at: _]} = Row.from_row(row, definition)
    end

    test "refuses something that is not a definition" do
      definition = published()

      assert {:error, [definition: _]} =
               Row.from_row(row!(Fixtures.draft(definition)), :nothing)
    end
  end

  test "a draft carrying no answers at all round-trips" do
    definition = published()

    {:ok, draft} =
      Draft.new(%{
        id: "empty",
        definition: definition,
        questions: definition.questions,
        ttl: {:hours, 1}
      })

    assert {:ok, loaded} = Row.from_row(row!(draft), definition)
    assert loaded.answers == %{}
    assert loaded.outcomes == %{}
    assert %FieldType.Boolean{} = loaded.questions["agree"].type
  end

  describe "signature geometry" do
    test "is written into the state and read back through EhSurveys.Ink" do
      definition = published()
      draft = Fixtures.draft(definition)
      {:ok, signed} = Draft.put_ink(draft, "sign", Fixtures.ink(), now: draft.updated_at)

      row = row!(signed)

      assert row.state["ink"] == %{"sign" => Fixtures.ink()}
      assert row.state["outcomes"]["sign"] == "answered"

      assert {:ok, read} = Row.from_row(row, definition)
      assert read.ink == signed.ink
    end

    test "absent from a state means no ink, which is what an older row holds" do
      definition = published()
      row = row!(Fixtures.draft(definition))
      without = %{row | state: Map.delete(row.state, "ink")}

      assert {:ok, read} = Row.from_row(without, definition)
      assert read.ink == %{}
    end

    test "a state whose ink is not a map is refused rather than half-read" do
      definition = published()
      row = row!(Fixtures.draft(definition))

      assert {:error, [state: {message, opts}]} =
               Row.from_row(%{row | state: Map.put(row.state, "ink", "scribble")}, definition)

      assert message =~ "which is not a map of captures"
      assert opts[:member] == "ink"
    end

    test "geometry that is not a capture is refused, on the way out and on the way in" do
      definition = published()
      draft = Fixtures.draft(definition)

      # The struct is public, so a caller can put anything in `ink`.
      assert {:error, [{"sign", {message, _opts}}]} =
               Row.to_row(%{draft | ink: %{"sign" => "scribble"}})

      assert message =~ "is not the"

      assert {:error, [{"sign", {message, opts}}]} =
               Row.to_row(%{
                 draft
                 | ink: %{"sign" => %{"h" => 1, "strokes" => [[[0.0, 9.0]]], "w" => 1}}
               })

      assert message =~ "coordinate outside"
      assert opts[:range] == "0..1"

      row = row!(draft)

      assert {:error, [{"sign", {message, _opts}}]} =
               Row.from_row(%{row | state: Map.put(row.state, "ink", %{"sign" => 7})}, definition)

      assert message =~ "is not the"
    end

    test "ink for something that is not a question of this definition is refused" do
      definition = published()
      draft = Fixtures.draft(definition)

      assert {:error, [{"elsewhere", {message, _opts}}]} =
               Row.to_row(%{draft | ink: %{"elsewhere" => Fixtures.ink()}})

      assert message =~ "is not a question of"

      row = row!(draft)

      assert {:error, [{"elsewhere", {message, _opts}}]} =
               Row.from_row(
                 %{row | state: Map.put(row.state, "ink", %{"elsewhere" => Fixtures.ink()})},
                 definition
               )

      assert message =~ "is not a question of"
    end
  end
end
