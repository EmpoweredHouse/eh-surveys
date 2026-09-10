defmodule EhSurveys.Descriptor do
  @moduledoc """
  The frontend contract: what to ask now, what has happened so far, what was
  refused, and what may be sent next.

  **No markup, no CSS classes, no framework assumptions** (`docs/design.md`
  §4). It is data, and everything a form needs to be drawn is in it: the
  questions being asked, each with its type, label, hint, gate, options and
  current value; the errors from the last refused input, keyed by field; a
  progress estimate; and the actions that would be accepted right now.

  ## Its versioning is not the payload's, and the difference matters

  A submitted payload is frozen forever — `canon-v1` is never edited, and a
  record written today verifies unchanged in twenty years. A descriptor is
  presentation data under ordinary semantic versioning: a member may be added
  when a frontend needs one, and nothing about that touches a stored record.
  Conflating the two would freeze a UI contract by accident, or thaw a record
  format on purpose.

  ## `questions` is the page, and the page comes from the definition

  `flow-v1` §10.1 gives this library the **sequence of nodes** and leaves how
  many a renderer shows at once to the renderer. §10.2 lets it show "a whole
  page of nodes whose presentation grouping matches", and `EhSurveys.Section`
  is that grouping — declared by the author, versioned with the definition, and
  checked at publication to be a run no guard can interrupt. So `questions`
  holds every question being asked together: none once the fill is over, one
  where the node being asked is in no section, and the whole run where it is.
  A medium that shows one at a time takes the first — `asking/1` — and is not a
  special case.

  ## `section` is presentation text, and it is not in the record

  A descriptor is pinned to exactly one definition version, which is why it may
  carry text at all: `label`, `hint` and each option's label are here for the
  same reason, and `EhSurveys.Results` carries none of them because a page of
  records spans versions and would be printing one of several. A section's
  title is the same class of text as a label, so it travels here.

  What it is **not** is part of the record. `canon-v1` §6.5 is exhaustive about
  what a payload holds for a question and §6.1.1 freezes the fifteen members,
  so a section's title cannot reach a record without a `canon-v2`. Text a
  respondent read and may later have to prove they read is a `statement`
  node — which presents text, solicits nothing, and appears on the path with
  the outcome `presented`. `EhSurveys.Section` states the boundary in full; the
  short version is that a caption over three fields is a section and a
  declaration somebody may dispute is a statement.

  ## There are no shuffle fields

  Not empty ones, not `nil` ones, not a seed. The library does not randomise
  questions or options, this is a scope decision rather than a deferred
  milestone, and ADR 0011 records it. `options` on each field is the author's
  order.

  ## Progress is an estimate and must not decide completion

  `progress` is `EhSurveys.Draft.progress/1`'s, and its own documentation is
  blunt: a branching graph has no fixed length, so on a form where one early
  answer bypasses half the questions the fraction understates and then jumps.
  Whether a fill is finished is `status`, which comes from the graph reaching a
  terminal — never from a count reaching its denominator.
  """

  alias EhSurveys.Descriptor.Field
  alias EhSurveys.Draft
  alias EhSurveys.Flow.Position
  alias EhSurveys.Flow.Step
  alias EhSurveys.Gate
  alias EhSurveys.Outcome
  alias EhSurveys.Question

  @enforce_keys [:definition, :channel, :status, :questions, :path, :errors, :progress, :actions]

  defstruct [
    :definition,
    :channel,
    :status,
    :terminal,
    :questions,
    :path,
    :errors,
    :progress,
    :actions,
    section: nil,
    draft_id: nil
  ]

  @typedoc """
  Whether the graph is still asking. `:complete` means the traversal reached a
  terminal and the fill may be completed; it does not mean it has been.
  """
  @type status :: :asking | :complete

  @typedoc """
  Something the caller may send next.

  `:answer` carries a value; `:skip`, `:refuse` and `:present` are outcomes;
  `:sign` is the geometry a `signature` question takes instead of an answer;
  `:complete` closes the fill. Each names the question it applies to, except
  `:complete`, which applies to the fill.
  """
  @type action ::
          %{action: :answer | :skip | :refuse | :present | :sign, question: String.t()}
          | %{action: :complete}

  @typedoc "One recorded step, as `canon-v1` §6.6 shapes it."
  @type step :: %{question: String.t(), edge: non_neg_integer(), outcome: Outcome.t()}

  @typedoc """
  The page's section: its ordinal, which is its identity, and its text.

  `nil` when the questions being asked are in no section. See the module
  documentation for why the text is here and not in the record.
  """
  @type section :: %{
          position: non_neg_integer(),
          title: String.t(),
          description: String.t() | nil
        }

  @type t :: %__MODULE__{
          definition: %{slug: String.t(), version: pos_integer()},
          channel: String.t(),
          status: status(),
          terminal: String.t() | nil,
          questions: [Field.t()],
          section: section() | nil,
          path: [step()],
          errors: %{optional(String.t()) => [{String.t(), keyword()}]},
          progress: %{
            questions: non_neg_integer(),
            recorded: non_neg_integer(),
            answered: non_neg_integer(),
            fraction: float()
          },
          actions: [action()],
          draft_id: String.t() | nil
        }

  @doc """
  Describes a fill from the draft that holds it and the position the graph puts
  it in.

  `errors` is the reason the **last** input was refused, keyed by question key,
  and is empty after any accepted transition. It is passed in rather than read
  from the draft because a refused input changes nothing about the draft — that
  is what makes a reprompt leave no trace (`flow-v1` §6.1.1).

  `EhSurveys.Runner.descriptor/1` is how a caller usually reaches this; the
  arguments are public so that a host holding a draft and a graph of its own
  can build one without a runner.

  ## Options

    * `:channel` — required. The medium's name, as the record carries it.
    * `:errors` — the reason the last input was refused, keyed by question key.
    * `:sections` — the definition's `EhSurveys.Section` list. A page whose
      questions declare a section needs it to carry the section's text; a
      definition with no sections needs it for nothing, which is why it
      defaults to `[]`.

  Raises for a draft or a section list that does not match the position:
  `KeyError` for a draft that does not carry the question the position names,
  and `Enum.OutOfBoundsError` for a page whose section is not among the
  `:sections` given. The three have to describe the same fill, and a descriptor
  built from parts that disagree would show one form and record another — so it
  is a caller's error rather than a value, the way `Map.fetch!/2` is.
  `EhSurveys.Runner` supplies all three from one published version, which is
  why no path through this library reaches either.
  """
  @spec for(Draft.t(), Position.t(), keyword()) :: t()
  def for(%Draft{} = draft, %Position{} = position, opts \\ []) do
    errors = Keyword.get(opts, :errors, %{})
    questions = asked(draft, position)

    %__MODULE__{
      definition: %{slug: draft.definition_slug, version: draft.definition_version},
      channel: Keyword.fetch!(opts, :channel),
      status: status(position),
      terminal: Position.terminal(position),
      questions: questions,
      section: section(position, Keyword.get(opts, :sections, [])),
      path: Enum.map(position.steps, &step/1),
      errors: errors,
      progress: Draft.progress(draft),
      actions: actions(position, questions),
      draft_id: draft.id
    }
  end

  # The ordinal travels with the text, because a renderer that groups by
  # section across two descriptors needs to know they are the same section and
  # two sections may share a title.
  defp section(%Position{section: nil}, _sections), do: nil

  defp section(%Position{section: position}, sections) do
    section = Enum.fetch!(sections, position)

    %{position: position, title: section.title, description: section.description}
  end

  defp status(position) do
    if Position.complete?(position), do: :complete, else: :asking
  end

  defp step(%Step{} = step) do
    %{question: step.question, edge: step.edge, outcome: step.outcome}
  end

  defp asked(draft, position) do
    for key <- Position.page(position) do
      question = Map.fetch!(draft.questions, key)

      Field.for(question, Map.get(draft.answers, key), Map.get(draft.outcomes, key))
    end
  end

  # What the caller may send. Derived from the gate and the type rather than
  # listed per question, because the two rules that decide it are the
  # specification's: a `:blocking` node must not be skipped or refused
  # (`flow-v1` §6.2.3), and a `statement` carries only `:presented` (§6.2.2).
  #
  # Every question of the page gets its own actions, in the page's order. A
  # page is not one composite move: the respondent marks each question and the
  # graph advances once they all carry an outcome, which is what keeps the path
  # in traversal order however the screen was filled in (§10.3).
  defp actions(%Position{next: {:terminal, _name}}, _questions), do: [%{action: :complete}]

  defp actions(%Position{}, questions), do: Enum.flat_map(questions, &field_actions/1)

  defp field_actions(field) do
    key = field.key

    cond do
      field.type == "statement" -> [%{action: :present, question: key}]
      field.type == "signature" -> [%{action: :sign, question: key} | passes(field, key)]
      true -> [%{action: :answer, question: key} | passes(field, key)]
    end
  end

  defp passes(field, key) do
    for outcome <- [:skipped, :refused], Gate.permits_outcome?(field.gate, outcome) do
      %{action: pass_action(outcome), question: key}
    end
  end

  defp pass_action(:skipped), do: :skip
  defp pass_action(:refused), do: :refuse

  @doc """
  The question being asked, or `nil` once the fill has reached a terminal.

  A medium that presents one question at a time calls this and needs nothing
  else, and a page changes nothing about what it gets: this is the first
  question of the page the graph has **not** passed yet, which is the node
  `EhSurveys.Flow.advance/3` stopped at. On a page of three with the first
  answered it is the second, so a chat loop asking `asking/1` and recording the
  reply walks a page one question at a time and never re-asks one.

  It is derived from `path` rather than stored, because the two cannot then
  disagree: `advance/3` appends a step for every node it walked past, so the
  questions of the page it has passed are exactly the ones the path carries.

  ## Examples

      iex> alias EhSurveys.{Definition, Descriptor, Draft, FieldType, Flow, Question}
      iex> {:ok, definition} = Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> {:ok, question} = Question.new(%{
      ...>   key: "notes", label: "Anything else?", gate: :optional, type: %FieldType.Text{}})
      iex> definition = %{definition |
      ...>   questions: [question], entry: "notes",
      ...>   edges: %{"notes" => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, published, []} = Definition.publish(definition)
      iex> {:ok, draft} = Draft.new(%{
      ...>   definition: published, questions: [question], ttl: {:hours, 1}})
      iex> graph = Flow.Analysis.run(published).graph
      iex> {:ok, position} = Flow.advance(graph, draft.answers, draft.outcomes)
      iex> descriptor = Descriptor.for(draft, position, channel: "kiosk")
      iex> {descriptor.status, Descriptor.asking(descriptor).label}
      {:asking, "Anything else?"}

  """
  @spec asking(t()) :: Field.t() | nil
  def asking(%__MODULE__{questions: questions, path: path}) do
    passed = MapSet.new(path, & &1.question)

    Enum.find(questions, &(not MapSet.member?(passed, &1.key)))
  end

  @doc """
  Whether an action is one this descriptor says would be accepted.

  A caller building a menu from `actions` does not need this; a caller
  checking one it received does, and asking here keeps the two from drifting.
  """
  @spec permits?(t(), action()) :: boolean()
  def permits?(%__MODULE__{} = descriptor, action), do: action in descriptor.actions

  @doc """
  The errors for one question, or `[]`.
  """
  @spec errors(t(), String.t()) :: [{String.t(), keyword()}]
  def errors(%__MODULE__{} = descriptor, key), do: Map.get(descriptor.errors, key, [])

  @doc """
  Turns a changeset-shaped error list into the `errors` map this struct
  carries, keyed by question key.

  An error naming a field of the fill rather than a question — an expired
  draft, a channel that could not be read — is keyed under `"_"`, because a
  frontend rendering errors beside inputs still has to be able to show it
  somewhere and inventing an atom key from data is what the rest of the library
  refuses to do.

  ## Examples

      iex> EhSurveys.Descriptor.keyed([{"age", {"is above %{max}", [max: 120]}}])
      %{"age" => [{"is above %{max}", [max: 120]}]}

      iex> EhSurveys.Descriptor.keyed([{:expires_at, {"the draft expired", []}}])
      %{"_" => [{"the draft expired", []}]}

  """
  @spec keyed([{atom() | String.t(), {String.t(), keyword()}}]) :: %{
          optional(String.t()) => [{String.t(), keyword()}]
        }
  def keyed(errors) when is_list(errors) do
    Enum.reduce(errors, %{}, fn {field, error}, acc ->
      Map.update(acc, error_key(field), [error], &(&1 ++ [error]))
    end)
  end

  defp error_key(field) when is_binary(field), do: field
  defp error_key(_field), do: "_"

  @doc """
  Every question of a definition as a field, with whatever the draft holds.

  `questions` describes what is being asked *now*; this describes the whole
  form, which is what a page-oriented renderer showing a summary or a review
  screen needs. It is a separate function rather than a member because a
  descriptor is produced on every interaction and most of them do not need it.

  The order is the definition's declared order, which `canon-v1` §6.5.3 keeps
  and ADR 0011 does not permute.
  """
  @spec fields(Draft.t(), [Question.t()]) :: [Field.t()]
  def fields(%Draft{} = draft, questions) when is_list(questions) do
    Enum.map(questions, fn %Question{} = question ->
      Field.for(
        question,
        Map.get(draft.answers, question.key),
        Map.get(draft.outcomes, question.key)
      )
    end)
  end
end
