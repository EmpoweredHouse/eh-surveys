defmodule Spike.Record do
  @moduledoc """
  One sealed record, built through the library's public API, for criterion 6 to
  stamp.

  Built rather than invented, and built through `Definition.publish/1`,
  `Draft`, and `Submission.complete/2` rather than by constructing a struct,
  because criterion 6's claim is about **a record's** immutable bytes. A test
  over bytes a test wrote would prove that a token can be taken over a binary,
  which nobody doubted.

  It is deterministic on purpose. `submitted_at` is passed rather than observed
  and the definition's content is fixed, so `digest/0` is the same string on
  every machine — which is what lets the fixture generator stamp it ahead of
  time and commit the tokens. If the core's encoder ever changed, `digest/0`
  would change and the criterion-6 test would fail loudly, which is the right
  failure: a record whose bytes moved is exactly what `canon-v1` §7.5 exists to
  make impossible.

  It uses nothing from the core's test support, which is not on this project's
  load path. That is a small piece of evidence in its own right: a host can
  build a sealed record from the documented API alone.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.FieldType
  alias EhSurveys.Integrity
  alias EhSurveys.Question
  alias EhSurveys.Submission

  @submitted_at ~U[2026-09-07 11:02:04.318Z]

  @doc "A sealed record over a two-question consent form."
  @spec sealed() :: EhSurveys.Submission.t()
  def sealed do
    {:ok, definition} =
      Definition.new(
        slug: "intake",
        kind: :consent,
        assurance: :sealed,
        signature_required: :none,
        questions: [understood(), weight()],
        entry: "understood",
        edges: %{
          "understood" => [%{target: {:node, "weight"}}],
          "weight" => [%{target: {:terminal, "done"}}]
        }
      )

    # `publish/1` warns about a `:plain`-level concern this definition does not
    # have and may warn about a single-question section; neither is this
    # spike's subject, so the warnings are accepted rather than asserted on.
    {:ok, published, _warnings} = Definition.publish(definition)

    {:ok, draft} =
      Draft.new(%{definition: published, questions: [understood(), weight()], ttl: {:hours, 2}})

    {:ok, draft} = Draft.put_answer(draft, "understood", true)
    {:ok, draft} = Draft.put_answer(draft, "weight", 72.5)

    {:ok, submission} =
      Submission.complete(draft,
        definition: published,
        channel: "kiosk",
        identity_method: "session",
        flow_version: "flow-v1",
        submitted_at: @submitted_at,
        path: [
          %{question: "understood", edge: 0, outcome: :answered},
          %{question: "weight", edge: 0, outcome: :answered}
        ]
      )

    submission
  end

  @doc """
  The record's tagged digest — what a token is taken over.

  `canon-v1` §7.1: the digest is over the encoded bytes, and §8.2 forbids
  reconstructing them. So this is `Submission.digest/1` and never a re-hash of
  anything.
  """
  @spec digest() :: Integrity.tagged()
  def digest, do: sealed() |> Submission.digest()

  @doc "The record's canonical bytes."
  @spec bytes() :: binary()
  def bytes, do: sealed() |> Submission.bytes()

  defp understood do
    {:ok, question} =
      Question.new(%{
        key: "understood",
        label: "Have you read the information sheet?",
        gate: :required,
        type: %FieldType.Boolean{}
      })

    question
  end

  defp weight do
    {:ok, question} =
      Question.new(%{
        key: "weight",
        label: "Weight in kg",
        gate: :required,
        type: %FieldType.Number{}
      })

    question
  end
end
