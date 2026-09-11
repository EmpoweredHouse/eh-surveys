defmodule Plain.Form do
  @moduledoc """
  One linear form, authored in code, and published at two assurance levels.

  A definition is a struct: four decisions with no defensible default —
  `slug`, `kind`, `assurance` and `signature_required` — plus the questions,
  the entry node and the ordered edges out of each. `EhSurveys.Definition.new/1`
  refuses to build one without the four, and `publish/1` freezes what it
  returns.

  There is no branching here. Every node has one edge, and the last one points
  at a terminal. `examples/branching` is where the graph earns its keep.
  """

  alias EhSurveys.Definition
  alias EhSurveys.FieldType
  alias EhSurveys.Question

  @doc """
  The three questions, in the order the respondent meets them.

  A question's `label` and `hint` are the text the record will carry, because
  `canon-v1` §6.5.1 puts what the respondent saw inside the payload rather than
  a foreign key into a table that has since moved on.
  """
  @spec questions() :: [Question.t()]
  def questions do
    [
      %Question{
        key: "reason",
        label: "What brought you here today?",
        hint: "Pick the closest one.",
        gate: :blocking,
        type: %FieldType.SelectOne{
          options: [
            %FieldType.Option{value: "appointment", label: "A booked appointment"},
            %FieldType.Option{value: "walk_in", label: "I walked in"},
            %FieldType.Option{value: "accompanying", label: "I came with somebody else"}
          ]
        }
      },
      %Question{
        key: "would_return",
        label: "Would you come back?",
        gate: :blocking,
        type: %FieldType.Boolean{}
      },
      %Question{
        key: "comments",
        label: "Anything you would change?",
        gate: :optional,
        type: %FieldType.LongText{}
      }
    ]
  end

  @doc """
  A published definition at `level`, with its warnings.

  The same content is publishable at `:plain` and at `:sealed`: neither level
  promises a captured signature, so neither requires the definition to declare
  one. `:signed` would refuse this form, and `examples/kiosk` is the one that
  declares what `:signed` needs.
  """
  @spec published(EhSurveys.Assurance.level()) :: {Definition.t(), [Definition.error()]}
  def published(level) do
    {:ok, draft} =
      Definition.new(
        slug: "visit_feedback",
        kind: :survey,
        assurance: level,
        signature_required: :none
      )

    draft = %{
      draft
      | questions: questions(),
        entry: "reason",
        edges: %{
          "reason" => [%{target: {:node, "would_return"}}],
          "would_return" => [%{target: {:node, "comments"}}],
          "comments" => [%{target: {:terminal, "thanks"}}]
        }
    }

    {:ok, published, warnings} = Definition.publish(draft)
    {published, warnings}
  end
end
