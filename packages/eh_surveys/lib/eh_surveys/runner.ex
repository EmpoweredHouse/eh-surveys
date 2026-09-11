defmodule EhSurveys.Runner do
  @moduledoc """
  A fill, driven by the published definition's own graph: pure functions over
  an explicit state term.

  **No processes, no I/O, no persistence and no medium** (ADR 0005). Every
  delivery mechanism is a loop around this — receive something, call
  `answer/4`, render the descriptor, send it — so adding a medium is writing a
  loop rather than implementing an interface. `EhSurveys.Fill` is that loop
  when the state lives in a store; a supervised device's `GenServer` is the
  same loop with the state in its own memory, and the library supplies neither
  (ADR 0016).

  ## The graph decides the order, and the caller does not

  A fill is pinned to an immutable published version, and both the questions
  and the route come from **that version's analysed graph**
  (`EhSurveys.Flow.Analysis`). There is no sequence a caller can choose, no
  index to increment and no list to walk: which question is being asked is
  derived from the answers recorded so far, every time.

  ## There is no cursor, and that is the whole answer to a changed answer

  `EhSurveys.Flow.advance/3` recomputes the route from the entry on every call.
  So a respondent who changes a branching answer does not need anything to be
  invalidated: the steps after the change are recomputed from the new answers,
  a node the new route no longer reaches simply has no step, and a node it does
  reach keeps whatever outcome was recorded for it. That is what makes going
  back cheap — revise an early answer, converge again, and the later work is
  still there and still on the path.

  The answers to nodes the route abandoned stay in the draft (`flow-v1` §6.4.1)
  and are **not** on the path, so they cost the respondent nothing to keep and
  contribute nothing to the record. Completion prunes to the path (§6.4.2).

  A stored cursor would have to be invalidated by hand at exactly that moment,
  and forgetting is silent: a path naming a node the answers no longer route
  through.

  ## Which question may be answered

  Any question **that has been presented** — one on the current path, or one on
  the page being asked now. Revising what you were shown is ordinary; answering
  a question the route has not reached is not, and is refused, because it would
  let a value be recorded for something nobody was shown.

  Where the definition groups questions into a page (`EhSurveys.Section`), all
  of them are being asked and any of them may be answered, in any order. The
  graph advances when they all carry an outcome, and the path still records
  them in traversal order rather than in the order the screen was filled in
  (`flow-v1` §10.3) — because the path comes from walking the graph and never
  from the sequence of calls.

  ## Reprompt, refusal and error are three different things

    * `{:reprompt, reason, descriptor, state}` — the input was an attempt to
      answer this question and was not acceptable: the channel could not read
      it, the field type refused the value, or the gate will not let a blocking
      question be passed over. **Nothing moves.** The draft is unchanged and
      the path gains no step; the state comes back carrying the reason, so that
      the descriptor can be drawn again with the errors on it, and differs in
      nothing else. Any number of reprompts leaves the record identical,
      because the path records a node's outcome and not the attempts to obtain
      one.
    * `{:error, errors}` — the call itself is not a legitimate move: a question
      that has not been presented, an outcome that is not one, an expired
      draft. A loop should not re-ask; something upstream is wrong.
    * `{:ok, descriptor, state}` — recorded.

  ## Completion is asked for, never inferred

  Reaching a terminal makes a fill **completable**, and `complete/2` is what
  completes it. The transitions never return a record: a terminal reached is
  not consent to seal, a review screen before submitting is the ordinary shape
  of a form, and canonicalising and digesting inside a transition would produce
  a record whose `submitted_at` is the moment of the last answer. ADR 0020
  records the decision and the design sentence it corrects.

  ## Examples

      iex> alias EhSurveys.{Definition, Descriptor, FieldType, Grant, Question, Runner}
      iex> {:ok, definition} = Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> {:ok, adult} = Question.new(%{
      ...>   key: "is_adult", label: "Are you 18 or over?", gate: :blocking,
      ...>   type: %FieldType.Boolean{}})
      iex> {:ok, guardian} = Question.new(%{
      ...>   key: "guardian", label: "Who is your guardian?", gate: :optional,
      ...>   type: %FieldType.Text{}})
      iex> definition = %{definition |
      ...>   questions: [adult, guardian], entry: "is_adult",
      ...>   edges: %{
      ...>     "is_adult" => [
      ...>       %{guard: ["eq", "is_adult", false], target: {:node, "guardian"}},
      ...>       %{target: {:terminal, "done"}}],
      ...>     "guardian" => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, published, []} = Definition.publish(definition)
      iex> {:ok, grant} = Grant.new(identity_method: "kiosk_operator")
      iex> {:ok, descriptor, state} = Runner.start(published, grant, channel: "kiosk", ttl: {:hours, 1})
      iex> Descriptor.asking(descriptor).key
      "is_adult"
      iex> {:ok, descriptor, state} = Runner.answer(state, "is_adult", false)
      iex> Descriptor.asking(descriptor).key
      "guardian"
      iex> {:ok, descriptor, _state} = Runner.answer(state, "is_adult", true)
      iex> {descriptor.status, descriptor.terminal}
      {:complete, "done"}

  """

  alias EhSurveys.Channel
  alias EhSurveys.Definition
  alias EhSurveys.Descriptor
  alias EhSurveys.Draft
  alias EhSurveys.Flow
  alias EhSurveys.Flow.Position
  alias EhSurveys.Gate
  alias EhSurveys.Grant
  alias EhSurveys.Ink
  alias EhSurveys.Outcome
  alias EhSurveys.Question
  alias EhSurveys.Submission

  @enforce_keys [:definition, :graph, :draft, :grant, :channel, :position]

  defstruct [:definition, :graph, :draft, :grant, :channel, :channel_module, :position, errors: %{}]

  @opaque t :: %__MODULE__{
            definition: Definition.t(),
            graph: Flow.Graph.t(),
            draft: Draft.t(),
            grant: Grant.t() | nil,
            channel: String.t(),
            channel_module: module() | nil,
            position: Position.t(),
            errors: %{optional(String.t()) => [{String.t(), keyword()}]}
          }

  @typedoc "An error in the shape the rest of the library uses."
  @type error :: {atom() | String.t(), {String.t(), keyword()}}

  @typedoc "What a transition answers."
  @type transition ::
          {:ok, Descriptor.t(), t()}
          | {:reprompt, [error()], Descriptor.t(), t()}
          | {:error, [error()]}

  @doc """
  Opens a fill against a published definition.

  Analyses the definition's own content into the graph the fill is driven from,
  checks the medium can present every question, and opens the draft with the
  grant's attribution — which is where attribution is supplied, once
  (`docs/design.md` §3).

  ## Options

    * `:channel` — required. A module implementing `EhSurveys.Channel`, or the
      medium's name. A module supplies both the name and the capability check;
      a name supplies neither and normalises nothing, which is what a loop
      handing over already-typed values wants. Written into the record as
      `channel` (`canon-v1` §6.2.1).
    * `:ttl` or `:expires_at` — required, as `EhSurveys.Draft.new/1` requires
      it. In-progress answers that outlive their purpose are the data nobody
      decided to keep.
    * `:id` — the draft's identifier, from whatever will store it. The library
      mints none.
    * `:device_ref` — which device the fill is on. Not on a grant: which tablet
      somebody used is not an authorisation.
    * `:started_at` — defaults to now, in UTC.
    * `:answers` — answers to open the draft holding, keyed by question key.
      This is what a **delta-fill** seeds: `EhSurveys.Delta.answers/1` produces
      exactly the answers a returning respondent may reuse, and this records
      them as answers on a fresh draft. Each one is cast through its question
      the way `EhSurveys.Draft.put_answer/4` casts any other, so a key this
      version does not declare, or a value it will not accept, is an error
      rather than a draft that quietly holds it.

      A seeded draft is a draft holding answers and **not** a partly completed
      fill: there is still no cursor, the position is recomputed from the
      answers and the graph every turn (`docs/design.md` §4), and a seeded
      branching answer therefore routes the fill. An answer to a node the route
      does not reach is pruned at completion, which `flow-v1` §6.4.1 permits
      and §6.4.2 requires. `EhSurveys.Delta` is where the decision about
      *which* answers may be reused lives; this option only records them.
  """
  @spec start(Definition.t(), Grant.t() | nil, keyword()) ::
          {:ok, Descriptor.t(), t()} | {:error, [error()]}
  def start(definition, grant, opts \\ [])

  def start(%Definition{} = definition, grant, opts) do
    with {:ok, graph} <- graph(definition),
         {:ok, channel, module} <- channel(definition, opts),
         {:ok, draft} <- open(definition, grant, opts) do
      build(definition, graph, draft, grant, channel, module)
    end
  end

  @doc """
  Rebuilds the state around a draft that already exists.

  This is what a loop whose state does not survive between interactions calls:
  a web request, a redelivered message, a device that was restarted. The
  position is recomputed from the draft, so resuming is exactly the same
  operation as continuing.

  The grant is checked against the attribution the draft was opened with, the
  way `EhSurveys.Submission.complete/2` checks it — a mismatch is caught at the
  start of the turn rather than after the respondent has answered.

  Takes the same `:channel` option as `start/3`.
  """
  @spec resume(Definition.t(), Draft.t(), Grant.t() | nil, keyword()) ::
          {:ok, Descriptor.t(), t()} | {:error, [error()]}
  def resume(definition, draft, grant, opts \\ [])

  def resume(%Definition{} = definition, %Draft{} = draft, grant, opts) do
    with {:ok, graph} <- graph(definition),
         {:ok, channel, module} <- channel(definition, opts),
         :ok <- pinned(definition, draft),
         :ok <- carries_questions(definition, draft),
         :ok <- attribution(draft, grant) do
      build(definition, graph, draft, grant, channel, module)
    end
  end

  @doc """
  Records an answer to a question that has been presented.

  The raw value goes through the channel's normaliser and then the question's
  field type. A refusal from either is a **reprompt**: the draft is not
  written, no step is appended, and the state comes back unchanged.

  ## Options

    * `:now` — the moment to record, defaulting to now in UTC.
  """
  @spec answer(t(), String.t(), term(), keyword()) :: transition()
  def answer(state, key, raw, opts \\ [])

  def answer(%__MODULE__{} = state, key, raw, opts) do
    now = now(opts)

    with :ok <- open?(state, now),
         {:ok, question} <- presented(state, key) do
      cast(state, question, key, raw, now)
    end
  end

  defp cast(state, question, key, raw, now) do
    case Channel.normalize(state.channel_module, question, raw) do
      {:ok, value} -> record_answer(state, key, value, now)
      {:reprompt, reason} -> reprompt(state, [{key, reason}])
      {:error, errors} -> {:error, errors}
    end
  end

  defp record_answer(state, key, value, now) do
    case Draft.put_answer(state.draft, key, value, now: now) do
      {:ok, draft} -> moved(state, draft)
      {:error, errors} -> reprompt(state, errors)
    end
  end

  @doc """
  Records that a question was shown and not answered: `:skipped`, `:refused`,
  or `:presented` for a statement.

  Three rules decide what is permitted, and all three are the specification's:
  `:answered` comes with a value and is `answer/4`'s; a `:blocking` question
  must not be skipped or refused (`flow-v1` §6.2.3); and `:presented` belongs
  to a `statement` and to nothing else (§6.2.2).

  A gate refusing a pass is a **reprompt** — the respondent tried to move on
  and cannot, and asking again is exactly right. The other two are errors: a
  caller sending `:presented` for a number question has a defect, not a
  respondent who needs asking again.

  Recording a non-answer clears any value and any ink held for that key,
  because §6.4.3 forbids one beside those outcomes.

  ## Options

    * `:now` — the moment to record, defaulting to now in UTC.
  """
  @spec outcome(t(), String.t(), Outcome.t(), keyword()) :: transition()
  def outcome(state, key, outcome, opts \\ [])

  def outcome(%__MODULE__{} = state, key, outcome, opts) do
    now = now(opts)

    with :ok <- open?(state, now),
         {:ok, question} <- presented(state, key),
         :ok <- not_answered(key, outcome) do
      pass(state, question, key, outcome, now)
    end
  end

  # `EhSurveys.Draft.put_outcome/4` is the one authority on what may be
  # recorded, and this classifies what it refused rather than checking the same
  # rules again beside it. Two copies of the specification's rules is how they
  # eventually come to disagree.
  defp pass(state, question, key, outcome, now) do
    case Draft.put_outcome(state.draft, key, outcome, now: now) do
      {:ok, draft} -> moved(state, draft)
      {:error, errors} -> classify(state, question, outcome, errors)
    end
  end

  # A gate refusing a pass is a reprompt: the respondent tried to move on and
  # cannot, and asking again is exactly right. Everything else is a caller's
  # defect — a term that is not an outcome, or `:presented` where a statement
  # is not — and a loop that re-asked would loop.
  #
  # The condition asks whether the **gate** is the reason, and not merely
  # whether the gate would also have refused. A `:blocking` statement recorded
  # as `:skipped` is refused by the statement rule, and reading the gate alone
  # would report that as a reprompt — asking a respondent again for something
  # only the caller can fix, and differing from the same call on a statement
  # that happens not to be blocking.
  defp classify(state, question, outcome, errors) do
    if gate_refused?(question, outcome) do
      reprompt(state, errors)
    else
      {:error, errors}
    end
  end

  defp gate_refused?(question, outcome) do
    outcome in [:skipped, :refused] and Question.type_name(question) != "statement" and
      not Gate.permits_outcome?(question.gate, outcome)
  end

  @doc """
  Records captured signature geometry, which is how a `signature` question is
  answered.

  A signature solicits no answer (`canon-v1` §6.4.2), so `answer/4` cannot
  record one — its field type refuses every raw value. The geometry goes to the
  draft's `ink`, together with the `:answered` outcome, because §6.6.4 makes
  the two one fact.

  Geometry outside the §6.7 range is a **reprompt**: a stroke that ran off the
  edge of the pad is something to draw again, not a defect.

  ## Options

    * `:now` — the moment to record, defaulting to now in UTC.
  """
  @spec sign(t(), String.t(), Ink.t() | map(), keyword()) :: transition()
  def sign(state, key, ink, opts \\ [])

  def sign(%__MODULE__{} = state, key, ink, opts) do
    now = now(opts)

    with :ok <- open?(state, now),
         {:ok, question} <- presented(state, key),
         :ok <- signature(question, key) do
      case Draft.put_ink(state.draft, key, ink, now: now) do
        {:ok, draft} -> moved(state, draft)
        {:error, errors} -> reprompt(state, errors)
      end
    end
  end

  @doc """
  Completes the fill into a record.

  Refuses a fill that has not reached a terminal, naming the question still
  being asked. The path handed to `EhSurveys.Submission.complete/2` is the
  position's — the same steps the descriptor showed — and the answers are
  pruned to it, so a value the route abandoned stays in the draft and does not
  reach the record (`flow-v1` §6.4.2).

  ## Options

    * `:id` — the record's identifier. The library mints none.
    * `:signer_role` — the capacity the respondent acted in. Required from
      `:signed` up, where `EhSurveys.Submission` refuses a record without one.
    * `:submitted_at`, `:received_at` — default to now, in UTC.
    * everything else `EhSurveys.Submission.complete/2` takes, except
      `:definition`, `:path`, `:channel`, `:grant` and `:ink`, which come from
      the state and are refused here rather than allowed to disagree with it.
  """
  @spec complete(t(), keyword()) :: {:ok, Submission.t()} | {:error, [error()]}
  def complete(state, opts \\ [])

  def complete(%__MODULE__{} = state, opts) do
    with :ok <- unclaimed(opts),
         {:ok, traversal} <- Position.traversal(state.position) do
      Submission.complete(
        state.draft,
        Keyword.merge(opts,
          definition: state.definition,
          path: traversal.path,
          channel: state.channel,
          grant: state.grant,
          ink: state.draft.ink,
          flow_version: Keyword.get(opts, :flow_version, Flow.version())
        )
      )
    end
  end

  @doc """
  Completes the fill as a **correction** of a record that already exists.

  Takes the same options as `complete/2` plus the required `:reason`, and is
  `EhSurveys.Submission.correct/3` with the state's definition, path and
  channel supplied. A correction supersedes rather than edits: the record being
  corrected is untouched and keeps verifying.
  """
  @spec correct(t(), Submission.t(), keyword()) :: {:ok, Submission.t()} | {:error, [error()]}
  def correct(%__MODULE__{} = state, previous, opts) do
    with :ok <- unclaimed(opts),
         {:ok, traversal} <- Position.traversal(state.position) do
      Submission.correct(
        previous,
        state.draft,
        Keyword.merge(opts,
          definition: state.definition,
          path: traversal.path,
          channel: state.channel,
          grant: state.grant,
          ink: state.draft.ink,
          flow_version: Keyword.get(opts, :flow_version, Flow.version())
        )
      )
    end
  end

  @doc """
  The descriptor for the state as it stands.

  A loop that has just been handed a state and wants to draw it again — a
  reconnected socket, a re-rendered page — calls this rather than replaying a
  transition.
  """
  @spec descriptor(t()) :: Descriptor.t()
  def descriptor(%__MODULE__{} = state), do: describe(state, state.position)

  @doc """
  The descriptor for a page the fill has already passed, and **nothing moves**.

  This is `descriptor/1`'s question asked about an earlier page:
  `EhSurveys.Flow.page_at/3` recomputes which questions that page holds and
  everything else about the fill is the state's — the same draft, the same
  path, the same progress. Call `descriptor/1` again afterwards and it answers
  exactly what it answered before, because there is no cursor to move
  (`docs/design.md` §4).

  It is what a Back button is written against. `flow-v1` §6.4.1 keeps a draft's
  answers for a respondent who "changes a gating answer and returns", and the
  returning is this. Changing one of those answers needs nothing new:
  `answer/4` already accepts a key on the path and reroutes from it.

  `{:error, errors}` names a `key` that is not on the path — see
  `EhSurveys.Flow.page_at/3` for the two nodes that deliberately are not.
  """
  @spec page_at(t(), String.t()) :: {:ok, Descriptor.t()} | {:error, [Flow.error()]}
  def page_at(%__MODULE__{} = state, key) when is_binary(key) do
    with {:ok, position} <- Flow.page_at(state.graph, state.position, key) do
      {:ok, describe(state, position)}
    end
  end

  # The errors travel with the state rather than with the page, because they
  # describe the last input and not a place: they are keyed by question, so a
  # page that does not hold that question renders none of them.
  defp describe(state, position) do
    Descriptor.for(state.draft, position,
      channel: state.channel,
      errors: state.errors,
      sections: state.definition.sections
    )
  end

  @doc """
  The draft the fill is being recorded in, which is what a host persists.
  """
  @spec draft(t()) :: Draft.t()
  def draft(%__MODULE__{} = state), do: state.draft

  @doc """
  The position the graph puts the fill in.
  """
  @spec position(t()) :: Position.t()
  def position(%__MODULE__{} = state), do: state.position

  @doc """
  The published definition the fill is pinned to.
  """
  @spec definition(t()) :: Definition.t()
  def definition(%__MODULE__{} = state), do: state.definition

  @doc """
  Replaces the draft in a state — after a store assigned it an id and a
  `lock_version`, and after nothing else.

  A `EhSurveys.DraftStore` returns the draft it stored rather than the one it
  was given (ADR 0014), and a loop that persists on every turn has to put that
  answer back. The draft must be the same fill: a different definition,
  identity or content is refused rather than swapped in, because a state whose
  draft is not the draft its position was computed from would describe one fill
  and record another.
  """
  @spec put_draft(t(), Draft.t()) :: {:ok, t()} | {:error, [error()]}
  def put_draft(%__MODULE__{} = state, %Draft{} = draft) do
    if same_fill?(state.draft, draft) do
      {:ok, %{state | draft: draft}}
    else
      {:error,
       [
         draft:
           {"is not the draft this state is running; %{stored} was stored",
            [stored: inspect(draft.id)]}
       ]}
    end
  end

  defp same_fill?(held, stored) do
    Map.take(held, [:definition_slug, :definition_version, :answers, :outcomes, :ink]) ==
      Map.take(stored, [:definition_slug, :definition_version, :answers, :outcomes, :ink])
  end

  # --- building ---------------------------------------------------------------

  # Starting and moving are the same operation, so they are one function: the
  # position is always the graph's answer about the draft as it stands, and
  # there is one place a graph and a draft can be found to disagree. The
  # position the state is built with is a placeholder at the entry, replaced
  # before it is returned or looked at.
  defp build(definition, graph, draft, grant, channel, module) do
    moved(
      %__MODULE__{
        definition: definition,
        graph: graph,
        draft: draft,
        grant: grant,
        channel: channel,
        channel_module: module,
        position: %Position{
          steps: [],
          next: {:question, graph.entry},
          page: [],
          section: nil,
          answers: %{}
        }
      },
      draft
    )
  end

  defp moved(state, draft) do
    case Flow.advance(state.graph, draft.answers, draft.outcomes) do
      {:ok, position} ->
        state = %{state | draft: draft, position: position, errors: %{}}
        {:ok, descriptor(state), state}

      {:error, errors} ->
        {:error, errors}
    end
  end

  defp reprompt(state, errors) do
    reprompted = %{state | errors: Descriptor.keyed(errors)}
    {:reprompt, errors, descriptor(reprompted), reprompted}
  end

  defp graph(%Definition{status: :published} = definition) do
    analysis = Flow.Analysis.run(definition)

    case analysis.errors do
      [] -> {:ok, analysis.graph}
      errors -> {:error, errors}
    end
  end

  defp graph(%Definition{}) do
    {:error, [definition: {"must be published before it can be filled", []}]}
  end

  defp channel(definition, opts) do
    case Keyword.get(opts, :channel) do
      nil ->
        {:error,
         [channel: {"is required; %{clause} names the medium", [clause: "canon-v1 §6.2.1"]}]}

      name when is_binary(name) and name != "" ->
        {:ok, name, nil}

      module when is_atom(module) ->
        module_channel(definition, module)

      _other ->
        {:error, [channel: {"must be a medium name or a %{behaviour}", [behaviour: Channel]}]}
    end
  end

  defp module_channel(definition, module) do
    with {:ok, capabilities} <- Channel.capabilities(module),
         :ok <- Channel.presentable(capabilities, definition.questions) do
      {:ok, capabilities.name, module}
    end
  end

  defp open(definition, grant, opts) do
    attrs =
      opts
      |> Keyword.take([:id, :ttl, :expires_at, :device_ref, :started_at])
      |> Map.new()
      |> Map.merge(%{definition: definition, questions: definition.questions})

    with {:ok, draft} <- Draft.new(if(grant, do: Map.put(attrs, :grant, grant), else: attrs)) do
      seeded(draft, Keyword.get(opts, :answers, %{}))
    end
  end

  # Seeded answers go in through `EhSurveys.Draft.put_answer/4` rather than
  # into the map, so a seed is cast, gated and stamped exactly as a respondent's
  # answer is — a delta that had produced a value this version will not accept
  # is then an error here rather than a draft nobody can complete.
  #
  # Stamped at `started_at`, because an answer carried into a draft was not
  # given after the draft was opened, and sorted so that a bad seed reports the
  # same error whichever order the map happened to be in.
  @spec seeded(Draft.t(), term()) :: {:ok, Draft.t()} | {:error, [error()]}
  defp seeded(%Draft{} = draft, answers) when is_map(answers) and not is_struct(answers) do
    Enum.reduce_while(Enum.sort(answers), {:ok, draft}, fn {key, raw}, {:ok, draft} ->
      case Draft.put_answer(draft, key, raw, now: draft.started_at) do
        {:ok, draft} -> {:cont, {:ok, draft}}
        {:error, errors} -> {:halt, {:error, errors}}
      end
    end)
  end

  # The message names the shape and **not** the value, unlike the rest of this
  # library's "is %{given}" refusals. Those interpolate a configuration a host
  # chose — an atom, a scope; this one would interpolate the seed, which is a
  # respondent's answers. An error travels to a log line, to an error tracker
  # and out through `EhSurveys.Web.Json.error/1`'s params, which is exactly
  # where `Inspect` refuses to put them.
  defp seeded(%Draft{}, _other) do
    {:error, [answers: {"must be a map keyed by question key", []}]}
  end

  defp pinned(definition, draft) do
    if definition.slug == draft.definition_slug and definition.version == draft.definition_version do
      :ok
    else
      {:error,
       [
         definition:
           {"is %{slug} v%{version}, and the draft was opened against %{pinned}",
            [
              slug: definition.slug,
              version: definition.version,
              pinned: "#{draft.definition_slug} v#{draft.definition_version}"
            ]}
       ]}
    end
  end

  # A draft carries its questions and does not own them: they belong to the
  # published version, which cannot change, so a resumed draft reloads them
  # rather than trusting a copy (`EhSurveys.Store.Draft`). This is the other
  # half of that rule — a `EhSurveys.DraftStore` that built the draft itself
  # and handed back a stale or partial question set is refused here, rather
  # than raising out of the descriptor when the graph names a key the draft
  # does not carry.
  defp carries_questions(definition, draft) do
    if draft.questions == Map.new(definition.questions, &{&1.key, &1}) do
      :ok
    else
      {:error,
       [
         questions:
           {"are not %{slug} v%{version}'s; a resumed draft reloads them from the published version",
            [slug: definition.slug, version: definition.version]}
       ]}
    end
  end

  defp attribution(_draft, nil), do: :ok

  defp attribution(draft, %Grant{} = grant) do
    mismatched =
      for {field, given} <- Grant.attribution(grant), Map.fetch!(draft, field) != given do
        {field,
         {"is %{given} on the grant and %{opened} on the draft it is resuming",
          [given: inspect(given), opened: inspect(Map.fetch!(draft, field))]}}
      end

    if mismatched == [], do: :ok, else: {:error, mismatched}
  end

  # --- moves -------------------------------------------------------------------

  defp open?(state, now) do
    if Draft.expired?(state.draft, now) do
      {:error, [expires_at: {"the draft expired at %{at}", [at: state.draft.expires_at]}]}
    else
      :ok
    end
  end

  # A question may be revised while it is on the path, and answered while it is
  # on the page being asked. Anything else has not been presented, and
  # recording a value for a question nobody was shown is exactly what the path
  # exists to make impossible (`canon-v1` §6.6.2).
  defp presented(state, key) do
    case Map.fetch(state.draft.questions, key) do
      {:ok, question} -> asked?(state, question, key)
      :error -> {:error, [{key, {"is not a question of this definition", []}}]}
    end
  end

  defp asked?(state, question, key) do
    if key in presented_keys(state) do
      {:ok, question}
    else
      {:error, [{key, unpresented(state)}]}
    end
  end

  # Two messages, because a fill that is over and a fill on another page are
  # different refusals, and neither option is a pre-formatted sentence: an
  # error's options carry data so that a host renders it in its own domain.
  # `page` is the whole page rather than one node, so that a refusal on a
  # page-oriented form names what the respondent is looking at.
  defp unpresented(state) do
    case Position.page(state.position) do
      [] ->
        {"has not been presented; the fill has reached %{terminal}",
         [terminal: Position.terminal(state.position)]}

      keys ->
        {"has not been presented; %{page} is being asked", [page: keys]}
    end
  end

  defp presented_keys(state) do
    steps = for step <- state.position.steps, do: step.question

    Position.page(state.position) ++ steps
  end

  # The one rule this module answers rather than the draft, because the draft
  # would name `put_answer/4` and a caller of a runner has `answer/4`.
  defp not_answered(key, :answered) do
    {:error, [{key, {"comes with a value; record it with %{function}", [function: "answer/4"]}}]}
  end

  defp not_answered(_key, _outcome), do: :ok

  defp signature(question, key) do
    if Question.type_name(question) == "signature" do
      :ok
    else
      {:error,
       [
         {key,
          {"is a %{type}; only a %{signature} is signed",
           [type: Question.type_name(question), signature: "signature"]}}
       ]}
    end
  end

  @claimed [:definition, :path, :channel, :grant, :ink]

  defp unclaimed(opts) do
    claimed =
      for key <- @claimed, Keyword.has_key?(opts, key) do
        {key, {"is supplied by the runner and cannot be overridden here", []}}
      end

    if claimed == [], do: :ok, else: {:error, claimed}
  end

  defp now(opts), do: Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)

  defimpl Inspect do
    import Inspect.Algebra

    # The draft's own `Inspect` redacts its answers, and this must not undo
    # that by printing the struct it holds. Everything here is a count or a
    # name.
    def inspect(state, opts) do
      fields = %{
        definition: "#{state.definition.slug} v#{state.definition.version}",
        channel: state.channel,
        next: state.position.next,
        steps: length(state.position.steps),
        answers: "#{map_size(state.draft.answers)} redacted"
      }

      concat(["#EhSurveys.Runner<", to_doc(fields, opts), ">"])
    end
  end
end
