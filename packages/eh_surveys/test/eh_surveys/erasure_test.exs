defmodule EhSurveys.ErasureTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.Erasure
  alias EhSurveys.FieldType
  alias EhSurveys.Question
  alias EhSurveys.Submission

  doctest Erasure

  @filled ~U[2024-02-29 09:00:00Z]
  @erased ~U[2026-06-01 12:00:00Z]

  setup do
    %{
      ordinary: document(:sealed, retention: nil),
      statutory: document(:sealed, retention: {:statutory, 7}),
      plain: document(:plain, retention: nil)
    }
  end

  defp document(assurance, opts) do
    {:ok, definition} =
      EhSurveys.TestDefinition.new(
        [slug: "consent", kind: :consent, assurance: assurance, signature_required: :none] ++ opts
      )

    {:ok, published, []} = Definition.publish(definition)

    {:ok, agree} =
      Question.new(%{
        key: "agree",
        label: "Do you agree?",
        gate: :blocking,
        type: %FieldType.Consent{}
      })

    {:ok, notes} =
      Question.new(%{
        key: "notes",
        label: "Anything else?",
        gate: :optional,
        type: %FieldType.Text{}
      })

    {:ok, draft} =
      Draft.new(%{
        definition: published,
        questions: [agree, notes],
        ttl: {:hours, 1},
        started_at: @filled,
        subject_ref: "s_41c9"
      })

    {:ok, draft} = Draft.put_answer(draft, "agree", true, now: @filled)
    {:ok, draft} = Draft.put_answer(draft, "notes", "penicillin allergy", now: @filled)

    {:ok, submission} =
      Submission.complete(draft,
        definition: published,
        path: [
          %{question: "agree", edge: 0, outcome: :answered},
          %{question: "notes", edge: 0, outcome: :answered}
        ],
        channel: "kiosk",
        identity_method: "session",
        flow_version: "flow-v1",
        submitted_at: @filled,
        received_at: @filled,
        id: "sub_1"
      )

    %{definition: published, submission: submission}
  end

  describe "erase/2" do
    test "produces a tombstone carrying the digest and the reference", %{ordinary: ordinary} do
      assert {:ok, tombstone} =
               Erasure.erase(ordinary.submission,
                 definition: ordinary.definition,
                 ground: "erasure requested by the subject",
                 erased_at: @erased
               )

      assert tombstone.submission_id == "sub_1"
      assert tombstone.definition_slug == "consent"
      assert tombstone.definition_version == 1
      assert tombstone.assurance == :sealed
      assert tombstone.digest == Submission.digest(ordinary.submission)
      assert tombstone.submitted_at == @filled
      assert tombstone.received_at == @filled
      assert tombstone.erased_at == @erased
      assert tombstone.ground == "erasure requested by the subject"
    end

    test "the tombstone carries no answers, no ink and no bytes", %{ordinary: ordinary} do
      {:ok, tombstone} =
        Erasure.erase(ordinary.submission,
          definition: ordinary.definition,
          ground: "a ground",
          erased_at: @erased
        )

      # The content is gone. This is the assertion that matters: a tombstone
      # that carried the answers would be an erasure that erased nothing.
      printed = inspect(tombstone, limit: :infinity)

      refute printed =~ "penicillin"
      refute printed =~ "s_41c9"
      refute printed =~ "agree"

      fields = tombstone |> Map.from_struct() |> Map.keys() |> Enum.sort()

      assert fields == [
               :assurance,
               :definition_slug,
               :definition_version,
               :digest,
               :erased_at,
               :ground,
               :received_at,
               :submission_id,
               :submitted_at
             ]
    end

    test "a :plain record leaves a tombstone with no digest", %{plain: plain} do
      # There were never any bytes, so there is nothing to prove about them.
      # The fact and the reference remain.
      assert {:ok, tombstone} =
               Erasure.erase(plain.submission,
                 definition: plain.definition,
                 ground: "a ground",
                 erased_at: @erased
               )

      assert tombstone.digest == nil
      assert tombstone.assurance == :plain
      assert tombstone.submission_id == "sub_1"
    end

    test "defaults erased_at to now", %{ordinary: ordinary} do
      {:ok, tombstone} =
        Erasure.erase(ordinary.submission, definition: ordinary.definition, ground: "a ground")

      assert DateTime.diff(DateTime.utc_now(), tombstone.erased_at, :second) <= 5
    end
  end

  describe "statutory retention refuses" do
    test "with a reason naming the years and the date it lapses", %{statutory: statutory} do
      assert {:error, [retention: {message, opts}]} =
               Erasure.erase(statutory.submission,
                 definition: statutory.definition,
                 ground: "erasure requested by the subject",
                 erased_at: @erased
               )

      assert message =~ "overrides the erasure until then"
      assert opts[:years] == 7
      assert opts[:until] == ~U[2031-02-28 09:00:00Z]

      # A template, so the host can put it in front of the person who asked.
      assert message =~ "%{until}"
    end

    test "and permits the erasure once the obligation has lapsed", %{statutory: statutory} do
      assert {:ok, tombstone} =
               Erasure.erase(statutory.submission,
                 definition: statutory.definition,
                 ground: "a ground",
                 erased_at: ~U[2031-03-01 00:00:00Z]
               )

      assert tombstone.erased_at == ~U[2031-03-01 00:00:00Z]
    end

    test "the boundary is the moment itself", %{statutory: statutory} do
      lapses = ~U[2031-02-28 09:00:00Z]

      assert {:error, _reason} =
               Erasure.erase(statutory.submission,
                 definition: statutory.definition,
                 ground: "a ground",
                 erased_at: DateTime.add(lapses, -1, :second)
               )

      assert {:ok, _tombstone} =
               Erasure.erase(statutory.submission,
                 definition: statutory.definition,
                 ground: "a ground",
                 erased_at: lapses
               )
    end
  end

  describe "retained_until/2" do
    test "counts calendar years, not 365-day blocks", %{statutory: statutory} do
      # Seven years from a leap day is the same day seven years later, and
      # 29 February 2031 does not exist — so it clamps to the 28th rather than
      # drifting into March.
      assert Erasure.retained_until(statutory.definition, @filled) == ~U[2031-02-28 09:00:00Z]

      # A 365-day approximation would have landed here instead, a day and a
      # half early after two leap years.
      refute Erasure.retained_until(statutory.definition, @filled) ==
               DateTime.add(@filled, 7 * 365 * 86_400, :second)
    end

    test "an ordinary date keeps its day and month" do
      %{definition: definition} = document(:sealed, retention: {:statutory, 3})

      assert Erasure.retained_until(definition, ~U[2026-09-07 09:00:00Z]) ==
               ~U[2029-09-07 09:00:00Z]
    end

    test "is nil where no retention is declared", %{ordinary: ordinary} do
      assert Erasure.retained_until(ordinary.definition, ordinary.submission) == nil
      assert Erasure.retained_until(ordinary.definition, @filled) == nil
    end

    test "takes a record as readily as a moment", %{statutory: statutory} do
      assert Erasure.retained_until(statutory.definition, statutory.submission) ==
               Erasure.retained_until(statutory.definition, @filled)
    end

    test "and refuses something that is neither", %{statutory: statutory} do
      assert_raise ArgumentError, ~r/is neither/, fn ->
        Erasure.retained_until(statutory.definition, "2031-02-28")
      end
    end
  end

  describe "erase/2 refusals" do
    test "a ground is required, because a tombstone must answer why", %{ordinary: ordinary} do
      for ground <- [nil, "", :requested] do
        assert {:error, [ground: {message, []}]} =
                 Erasure.erase(ordinary.submission,
                   definition: ordinary.definition,
                   ground: ground
                 )

        assert message =~ "cannot answer why"
      end
    end

    test "the definition must be the one the record was made against", %{ordinary: ordinary} do
      {:ok, other} =
        EhSurveys.TestDefinition.new(
          slug: "other",
          kind: :survey,
          assurance: :sealed,
          signature_required: :none
        )

      {:ok, published, []} = Definition.publish(other)

      assert {:error, [definition: {message, opts}]} =
               Erasure.erase(ordinary.submission, definition: published, ground: "a ground")

      assert message =~ "this record was made against"
      assert opts[:other] == "consent"
    end

    test "an unpublished definition, or none at all", %{ordinary: ordinary} do
      {:ok, unpublished} =
        EhSurveys.TestDefinition.new(
          slug: "consent",
          kind: :consent,
          assurance: :sealed,
          signature_required: :none
        )

      assert {:error, [definition: {"must be published", []}]} =
               Erasure.erase(ordinary.submission, definition: unpublished, ground: "a ground")

      assert {:error, [definition: {"must be an %{struct}", _opts}]} =
               Erasure.erase(ordinary.submission, definition: nil, ground: "a ground")
    end

    test "a record that identifies nothing cannot leave a tombstone" do
      # A tombstone answers "a record existed and is gone". A :plain record
      # with neither an id nor a digest would leave one that names nothing.
      {:ok, definition} =
        EhSurveys.TestDefinition.new(
          slug: "c",
          kind: :consent,
          assurance: :plain,
          signature_required: :none
        )

      {:ok, published, []} = Definition.publish(definition)

      {:ok, question} =
        Question.new(%{key: "agree", label: "A", gate: :optional, type: %FieldType.Consent{}})

      {:ok, draft} =
        Draft.new(%{definition: published, questions: [question], ttl: {:hours, 1}})

      {:ok, draft} = Draft.put_answer(draft, "agree", true)

      {:ok, unstored} =
        Submission.complete(draft,
          definition: published,
          path: [%{question: "agree", edge: 0, outcome: :answered}],
          channel: "web",
          identity_method: "none"
        )

      assert {:error, [submission: {message, []}]} =
               Erasure.erase(unstored, definition: published, ground: "a ground")

      assert message =~ "identify nothing"

      # A sealed record needs no id: its digest names it.
      %{definition: sealed_definition, submission: sealed} = document(:sealed, retention: nil)
      sealed = %{sealed | id: nil}

      assert {:ok, tombstone} =
               Erasure.erase(sealed, definition: sealed_definition, ground: "a ground")

      assert tombstone.submission_id == nil
      refute tombstone.digest == nil
    end

    test "an erased_at that is not a DateTime", %{ordinary: ordinary} do
      assert {:error, [erased_at: {"must be a %{struct}", [struct: DateTime]}]} =
               Erasure.erase(ordinary.submission,
                 definition: ordinary.definition,
                 ground: "a ground",
                 erased_at: "today"
               )
    end
  end

  describe "what this module does not do" do
    test "it deletes nothing, and says so" do
      # There is no database here. erase/2 decides and produces; the delete and
      # the tombstone write are one transaction in the store (M17). Keeping the
      # decision separable is what lets it be tested at all.
      {:docs_v1, _line, _lang, _format, %{"en" => moduledoc}, _meta, _docs} =
        Code.fetch_docs(Erasure)

      assert moduledoc =~ "It does not delete anything"
      assert moduledoc =~ "one transaction in the store"

      names = Erasure.__info__(:functions) |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> Enum.sort()
      assert names == [:erase, :retained_until]
    end
  end
end
