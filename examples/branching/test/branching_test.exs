defmodule BranchingTest do
  @moduledoc """
  What `mix demo` does not walk: the refusals, and the two ways a graph can be
  wrong that publication catches rather than a respondent.
  """
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  alias EhSurveys.Definition
  alias EhSurveys.Delta
  alias EhSurveys.Descriptor
  alias EhSurveys.Grant
  alias EhSurveys.Runner

  describe "the demo" do
    test "runs and makes every check it claims" do
      {checks, _output} = with_io(fn -> Branching.run() end)

      assert length(checks) >= 23
      assert Enum.all?(checks, &is_binary/1)
    end

    test "prints only ASCII, because the gate greps its output" do
      {_checks, output} = with_io(fn -> Branching.run() end)

      assert Enum.all?(String.to_charlist(output), &(&1 < 128))
    end
  end

  describe "publication refuses a graph it cannot analyse" do
    test "a page whose questions are separated by a guard" do
      assert {:error, [sections: {message, opts}]} = published(&guarded_page/1)
      assert message =~ "not by one unguarded edge"
      assert opts[:node] == "room_type" and opts[:reached] == ["quiet_room"]
    end

    test "an edge pointing at a question that does not exist" do
      assert {:error, [target: {message, opts}]} = published(&dangling_edge/1)
      assert message =~ "which is not a node"
      assert opts[:to] == "loyalty_number"
    end
  end

  describe "the traversal" do
    setup do
      {definition, _warnings} = Branching.Form.version_one()
      {:ok, grant} = Grant.new(identity_method: "booking_link")

      {:ok, _descriptor, state} =
        Runner.start(definition, grant, channel: "web", ttl: {:hours, 1})

      %{definition: definition, state: state}
    end

    test "refuses an outcome a blocking question may not carry", %{state: state} do
      assert {:reprompt, errors, _descriptor, _state} =
               Runner.outcome(state, "traveller", :skipped)

      assert errors != []
    end

    test "refuses an answer to a question the route has not reached", %{state: state} do
      assert {:error, errors} = Runner.answer(state, "room_type", "double")
      assert errors != []
    end

    test "a party of exactly four is not a group: the guard is gt, not gte", %{state: state} do
      {:ok, _descriptor, state} = Runner.answer(state, "traveller", "with_others")
      {:ok, descriptor, _state} = Runner.answer(state, "party_size", 4)

      assert Descriptor.asking(descriptor).key == "stay_nights"
    end

    test "a draft that has expired refuses to move", %{definition: definition} do
      {:ok, grant} = Grant.new(identity_method: "booking_link")

      {:ok, _descriptor, state} =
        Runner.start(definition, grant,
          channel: "web",
          expires_at: ~U[2026-01-01 00:00:00Z],
          started_at: ~U[2025-12-31 23:00:00Z]
        )

      assert {:error, errors} =
               Runner.answer(state, "traveller", "alone", now: ~U[2026-06-01 00:00:00Z])

      assert errors != []
    end
  end

  describe "the delta" do
    test "carries nothing at all when every question's text moved" do
      {one, _warnings} = Branching.Form.version_one()
      record = filled(one)

      {:ok, draft} = Definition.draft_from(one)
      reworded = Enum.map(Branching.Form.questions(), &%{&1 | label: &1.label <> " (2026)"})

      {:ok, two, _warnings} =
        Definition.publish(%{
          draft
          | questions: reworded,
            sections: Branching.Form.sections(),
            entry: "traveller",
            edges: Branching.Form.edges()
        })

      {:ok, delta} = Delta.between(record, two)

      assert Delta.answers(delta) == %{}
      assert Delta.keys(delta, :carried) == []
    end

    test "never carries an outcome, because a skip is an act and not a value" do
      {one, _warnings} = Branching.Form.version_one()
      record = filled(one)
      {two, _warnings} = Branching.Form.version_two(one)

      {:ok, delta} = Delta.between(record, two)

      refute Map.has_key?(Delta.answers(delta), "newsletter")
      assert Delta.decision(delta, "newsletter").outcome == :unanswered
    end
  end

  defp filled(definition) do
    {:ok, grant} = Grant.new(identity_method: "booking_link")

    {:ok, _descriptor, state} = Runner.start(definition, grant, channel: "web", ttl: {:hours, 1})
    {:ok, _descriptor, state} = Runner.answer(state, "traveller", "alone")
    {:ok, _descriptor, state} = Runner.answer(state, "stay_nights", 21)
    {:ok, _descriptor, state} = Runner.answer(state, "room_type", "double")
    {:ok, _descriptor, state} = Runner.answer(state, "quiet_room", true)
    {:ok, _descriptor, state} = Runner.outcome(state, "newsletter", :skipped)
    {:ok, record} = Runner.complete(state, id: "record_test")
    record
  end

  defp published(edit) do
    {:ok, draft} =
      Definition.new(
        slug: "room_booking",
        kind: :survey,
        assurance: :sealed,
        signature_required: :none
      )

    draft
    |> Map.merge(%{
      questions: Branching.Form.questions(),
      sections: Branching.Form.sections(),
      entry: "traveller",
      edges: Branching.Form.edges()
    })
    |> edit.()
    |> Definition.publish()
  end

  # `room_type` and `quiet_room` share a page, so the edge between them may not
  # carry a guard: question 2 cannot be shown beside question 1 when question
  # 1's answer decides whether 2 is reached.
  defp guarded_page(draft) do
    %{
      draft
      | edges:
          Map.put(draft.edges, "room_type", [
            %{guard: ["eq", "room_type", "double"], target: {:node, "quiet_room"}},
            %{target: {:node, "newsletter"}}
          ])
    }
  end

  defp dangling_edge(draft) do
    %{draft | edges: Map.put(draft.edges, "newsletter", [%{target: {:node, "loyalty_number"}}])}
  end
end
