defmodule Branching.Form do
  @moduledoc """
  One booking form with a branch, a page and a second version.

  ## The graph

      traveller ──"with_others"──▶ party_size ──gt 4──▶ group_contact ─┐
          │                            │                              │
          │ (default)                  │ (default)                    │
          ▼                            ▼                              │
      stay_nights ◀────────────────────┴──────────────────────────────┘
          │
          ▼
      [ room_type · quiet_room ]   one page, section 0
          │
          ▼
      newsletter ──▶ terminal "booked"

  Three things about it are worth the reading, and each is a check in the demo.

  **Edges are ordered and the first true one wins.** `party_size` has two, and
  the guarded one is first. `flow-v1` §5.

  **A guard over an unanswered question is `unknown`, and `unknown` is not
  `false`.** It takes neither branch — the traversal falls through to the next
  edge, which is the unguarded one. §5.1.3 names this as the likeliest way to
  get a three-valued evaluator wrong, which is why the demo refuses `party_size`
  on purpose and then checks where it landed.

  **A section is a page, and a page is an unguarded linear chain.** `room_type`
  and `quiet_room` are asked together, so no edge between them may carry a
  guard — question 2 cannot be shown beside question 1 when question 1's answer
  decides whether 2 is reached. `EhSurveys.Flow.Graph` refuses that at
  publication rather than at the desk.

  ## Version 2

  `version_two/0` republishes with two edits, chosen so that
  `EhSurveys.Delta.between/2` has to answer differently about each:

    * `room_type` gains an option. Its §6.5 snapshot moves, so an answer to it
      cannot be carried — the new record would show the new option list beside
      an outcome of `answered`, asserting a choice nobody was offered.
    * `stay_nights` gains a maximum. Its snapshot does **not** move, because a
      field type's `config` is not in the payload — so the first gate passes and
      the second one, re-casting the old value, is what refuses a previous
      answer of 21.

  Those are the two gates ADR 0029 keeps separate, and folding them into one
  loses whichever half the implementer happened to think of.
  """

  alias EhSurveys.Definition
  alias EhSurveys.FieldType
  alias EhSurveys.Question
  alias EhSurveys.Section

  @doc "The page, whose ordinal is its identity: a question names section 0."
  @spec sections() :: [Section.t()]
  def sections, do: [%Section{title: "Your room", description: "Both of these, together."}]

  @doc "The seven questions of version 1."
  @spec questions() :: [Question.t()]
  def questions do
    [
      %Question{
        key: "traveller",
        label: "Who is travelling?",
        gate: :blocking,
        type: %FieldType.SelectOne{
          options: [
            %FieldType.Option{value: "alone", label: "Just me"},
            %FieldType.Option{value: "with_others", label: "Me and other people"}
          ]
        }
      },
      %Question{
        key: "party_size",
        label: "How many of you altogether?",
        hint: "You may decline; it only decides whether we ask for a group contact.",
        gate: :optional,
        type: %FieldType.Number{}
      },
      %Question{
        key: "group_contact",
        label: "Who should we contact about the group?",
        gate: :blocking,
        type: %FieldType.Text{}
      },
      %Question{
        key: "stay_nights",
        label: "How many nights?",
        gate: :blocking,
        type: %FieldType.Number{}
      },
      %Question{
        key: "room_type",
        label: "Which room?",
        gate: :blocking,
        section: 0,
        type: %FieldType.SelectOne{options: room_options()}
      },
      %Question{
        key: "quiet_room",
        label: "Away from the road, if we can?",
        gate: :blocking,
        section: 0,
        type: %FieldType.Boolean{}
      },
      %Question{
        key: "newsletter",
        label: "Shall we write to you about offers?",
        gate: :optional,
        type: %FieldType.Boolean{}
      }
    ]
  end

  @doc "The ordered edges out of each node. The first guard that is true wins."
  @spec edges() :: %{String.t() => [map()]}
  def edges do
    %{
      "traveller" => [
        %{guard: ["eq", "traveller", "with_others"], target: {:node, "party_size"}},
        %{target: {:node, "stay_nights"}}
      ],
      "party_size" => [
        %{guard: ["gt", "party_size", 4], target: {:node, "group_contact"}},
        %{target: {:node, "stay_nights"}}
      ],
      "group_contact" => [%{target: {:node, "stay_nights"}}],
      "stay_nights" => [%{target: {:node, "room_type"}}],
      "room_type" => [%{target: {:node, "quiet_room"}}],
      "quiet_room" => [%{target: {:node, "newsletter"}}],
      "newsletter" => [%{target: {:terminal, "booked"}}]
    }
  end

  @doc """
  Version 1, published and frozen, with the two warnings publication produced.

  Both are about the graph rather than about a value, and neither blocks:

    * `group_contact` is `:blocking` and behind a guard, so some routes reach a
      terminal without it. That is what this form means, and publication says
      so rather than letting somebody discover it from a record.
    * edge 0 of `party_size` reads `party_size`, which the respondent may
      decline — so the guard **may be `unknown`**, and the analyser knows that
      before anybody fills anything in. The demo's second fill is that warning
      happening.
  """
  @spec version_one() :: {Definition.t(), [Definition.error()]}
  def version_one do
    {:ok, draft} =
      Definition.new(
        slug: "room_booking",
        kind: :survey,
        assurance: :sealed,
        signature_required: :none
      )

    publish(%{
      draft
      | questions: questions(),
        sections: sections(),
        entry: "traveller",
        edges: edges()
    })
  end

  @doc """
  Version 2: one question's options change, another's configuration tightens.

  A published version is never edited. `Definition.draft_from/1` opens the next
  version as a draft, which is the only way a definition changes.
  """
  @spec version_two(Definition.t()) :: {Definition.t(), [Definition.error()]}
  def version_two(%Definition{} = previous) do
    {:ok, draft} = Definition.draft_from(previous)

    edited =
      Enum.map(questions(), fn
        %Question{key: "room_type"} = question ->
          %{
            question
            | type: %FieldType.SelectOne{
                options: room_options() ++ [%FieldType.Option{value: "suite", label: "A suite"}]
              }
          }

        %Question{key: "stay_nights"} = question ->
          %{question | type: %FieldType.Number{max: 14}}

        question ->
          question
      end)

    publish(%{
      draft
      | questions: edited,
        sections: sections(),
        entry: "traveller",
        edges: edges()
    })
  end

  defp room_options do
    [
      %FieldType.Option{value: "single", label: "A single"},
      %FieldType.Option{value: "double", label: "A double"}
    ]
  end

  # Warnings come back as a keyword list and two of them share a key here, so
  # they are filtered by key rather than read with `Keyword.get/2` — which
  # answers with the first and quietly hides the second.
  defp publish(draft) do
    {:ok, published, warnings} = Definition.publish(draft)
    {published, warnings}
  end
end
