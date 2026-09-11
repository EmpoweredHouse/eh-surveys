defmodule Kiosk.Form do
  @moduledoc """
  A consent form at `:signed`, which is the top of the free ladder.

  ## What `:signed` requires, and why publication refuses without it

  `:signed` promises a **captured signature**, and only a `:blocking` node is
  one a route cannot pass unanswered — so a definition at `:signed` must
  declare a `signature` question whose gate is `:blocking`, or `publish/1`
  refuses it. That is the level's own promise checked at authoring time rather
  than discovered at the counter.

  The `signature_required: :handwritten` beside it is a different question and
  is deliberately not the same field. `assurance` is what this library
  **provides**; `signature_required` is what the document's governing rule
  **demands**. A form demanding wet ink cannot be honoured at any level,
  because that requirement is physical.

  ## The statement is a node, not a heading

  "I have read the leaflet" is text somebody may later have to prove they were
  shown, so it is an `EhSurveys.FieldType.Statement` node: it presents text,
  solicits nothing, carries its label into the payload and appears on the path
  with the outcome `presented`. A section title would not — a section says only
  *these questions are asked together*, and its text never reaches the record.
  ADR 0026 draws that line, and putting the wrong one in a section loses it.

  ## Publication says what it is worried about

  One warning comes back and it does not block: a terminal can be reached with
  the `:required` question `concerns` unanswered. That is what `:required`
  without `:blocking` means and it is deliberate here — a respondent who says
  they still have questions may decline to write them down, and the record then
  says they declined. A form that cannot express a refusal either loses it or
  lies about it.
  """

  alias EhSurveys.Definition
  alias EhSurveys.FieldType
  alias EhSurveys.Question

  @slug "treatment_consent"

  # A classification is the host's own atom, and `EhSurveys.Authoring.Params`
  # will not create one from data: `String.to_existing_atom/1`, never
  # `String.to_atom/1`. `Kiosk.Application` names these at boot so they exist
  # before a stored definition is read back.
  @kinds [:consent, :survey]

  @doc "The classifications this example may author, as atoms that exist."
  @spec kinds() :: [atom()]
  def kinds, do: @kinds

  @doc "The slug this example publishes."
  @spec slug() :: String.t()
  def slug, do: @slug

  @doc "The five nodes, in the order the respondent meets them."
  @spec questions() :: [Question.t()]
  def questions do
    [
      %Question{
        key: "leaflet",
        label: "Please read the information leaflet before you continue.",
        hint: "A copy is on the counter, and staff will fetch another.",
        gate: :required,
        type: %FieldType.Statement{}
      },
      %Question{
        key: "understood",
        label: "Have you had the chance to ask questions?",
        gate: :blocking,
        type: %FieldType.Boolean{}
      },
      %Question{
        key: "concerns",
        label: "What would you still like to ask?",
        hint: "Somebody will come and talk to you before anything happens.",
        gate: :required,
        type: %FieldType.LongText{}
      },
      %Question{
        key: "consent",
        label: "Do you consent to the treatment described in the leaflet?",
        gate: :blocking,
        type: %FieldType.Consent{}
      },
      %Question{
        key: "signature",
        label: "Please sign here.",
        gate: :blocking,
        type: %FieldType.Signature{}
      }
    ]
  end

  @doc "The ordered edges. Saying you have unanswered questions asks what they are."
  @spec edges() :: %{String.t() => [map()]}
  def edges do
    %{
      "leaflet" => [%{target: {:node, "understood"}}],
      "understood" => [
        %{guard: ["eq", "understood", false], target: {:node, "concerns"}},
        %{target: {:node, "consent"}}
      ],
      "concerns" => [%{target: {:node, "consent"}}],
      "consent" => [%{target: {:node, "signature"}}],
      "signature" => [%{target: {:terminal, "consented"}}]
    }
  end

  @doc """
  The unpublished draft.

  `:validity` says the consent goes stale after a hundred and eighty days,
  which `EhSurveys.Policy.expired?/3` answers questions about; `:retention`
  says a statutory obligation keeps the record for eight years, which
  `EhSurveys.Erasure.erase/2` refuses an erasure against — **with a date**,
  because a host needs that in writing.

  The two units are **not** the same, which is the sort of thing to read twice:
  a validity is `{:days, n}` and a retention is `{:statutory, years}`. They are
  different vocabularies because they are different obligations — one is a
  clinical judgement about how long an answer stays current, the other is a
  statute — and `{:statutory, 2920}` is a retention lapsing in the year 4946
  rather than the eight years somebody meant.
  """
  @spec draft() :: Definition.t()
  def draft do
    {:ok, definition} =
      Definition.new(
        slug: @slug,
        kind: :consent,
        assurance: :signed,
        signature_required: :handwritten,
        validity: {:days, 180},
        retention: {:statutory, 8}
      )

    %{definition | questions: questions(), entry: "leaflet", edges: edges()}
  end

  @doc """
  Seeds the store with the published definition, and answers with its warnings.

  A kiosk **never authors** — `Kiosk.Access` refuses all three authoring
  actions on a device — so this is the back office's work, done through the
  store the way a seed script does it. Publication is one transaction holding
  the definition's own lock (ADR 0012): read, analysed and frozen without
  anything else writing to it in between.
  """
  @spec publish(keyword()) :: {Definition.t(), [Definition.error()]}
  def publish(opts) do
    {:ok, _stored} = EhSurveys.Postgres.Store.put_definition(draft(), opts)
    {:ok, published, warnings} = EhSurveys.Postgres.Store.publish_definition(@slug, 1, opts)
    {published, warnings}
  end
end
