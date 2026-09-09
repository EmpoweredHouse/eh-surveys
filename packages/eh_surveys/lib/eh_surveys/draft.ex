defmodule EhSurveys.Draft do
  @moduledoc """
  A fill in progress: answers given so far, outcomes recorded so far, and a
  time it stops being kept.

  A draft is **not a submission**, and the distinction is not stylistic. A
  submission is a record — immutable, pinned, digestible. A draft is working
  state: it changes on almost every interaction, it may hold answers to
  questions the respondent will not end up being asked, and it is thrown away
  once it has become a record. There is deliberately no function here that
  turns one into the other; `complete/2` arrives in `M11`, where pruning and
  canonicalisation happen together because they have to.

  ## It keeps work the record will not

  A respondent who answers "yes, I have allergies", describes them, then
  changes the first answer to "no", has not withdrawn the description — they
  have changed one answer. `spec/flow-v1.md` §6.4.1 permits a draft to retain
  answers to nodes that are not on the current path, and this one does:
  `put_answer/4` only ever adds. Change the gating answer back and the work is
  still there.

  The pruning that makes a *record* truthful happens at completion (§6.4.2),
  and §6.4.3 says why that is not an optimisation: retaining an answer to a
  question the respondent was not shown inflates a denominator in analysis and,
  in a dispute, asserts that something was asked when it was not. Two
  obligations, at two different moments, and collapsing them loses one.

  ## What persists, and where

  `answers`, `outcomes` and `ink` are what `drafts.state` holds — the one place
  in this design where a whole document lives in `jsonb`, because that state is
  written on nearly every interaction, is never queried across rows, and
  becomes ordinary columns at completion.

  `ink` is there for the same reason the other two are: a signature drawn
  halfway through a fill is work, and a respondent who reloads the page has not
  withdrawn it. It holds the `canon-v1` §6.7 shape, keyed by question key, and
  `Submission.complete/2` takes it unchanged.

  Everything a sweep or an operator needs to *query* is a field beside it, and
  `expires_at` above all. A TTL buried inside the state would mean reading and
  decoding every draft in the table to find the stale ones — and in-progress
  answers are exactly the data that should not outlive its purpose.

  ## Questions are carried, not owned

  A draft holds the questions it may take answers for, keyed by key, because
  `put_answer/4` casts through the field type and needs them. They are not part
  of the persisted state: they belong to the published definition, which cannot
  change, so a resumed draft reloads them rather than trusting a copy.

  ## Examples

      iex> alias EhSurveys.{Definition, Draft, FieldType, Question}
      iex> {:ok, definition} = Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> {:ok, question} = Question.new(%{
      ...>   key: "notes", label: "Anything else?", gate: :optional, type: %FieldType.Text{}})
      iex> definition = %{definition | questions: [question], entry: question.key, edges: %{question.key => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, published, []} = Definition.publish(definition)
      iex> {:ok, draft} = Draft.new(%{
      ...>   definition: published, questions: [question], ttl: {:hours, 2}})
      iex> {:ok, draft} = Draft.put_answer(draft, "notes", "thank you")
      iex> draft.answers
      %{"notes" => "thank you"}

  """

  alias EhSurveys.Definition
  alias EhSurveys.Gate
  alias EhSurveys.Grant
  alias EhSurveys.Ink
  alias EhSurveys.Outcome
  alias EhSurveys.Question

  @enforce_keys [:definition_slug, :definition_version, :questions, :expires_at]

  defstruct [
    :id,
    :lock_version,
    :definition_slug,
    :definition_version,
    :questions,
    :expires_at,
    :subject_ref,
    :operator_ref,
    :device_ref,
    :scope,
    :started_at,
    :updated_at,
    answers: %{},
    outcomes: %{},
    ink: %{}
  ]

  @typedoc "A time to live, in the same shape as a definition's `validity`."
  @type ttl :: {:minutes, pos_integer()} | {:hours, pos_integer()} | {:days, pos_integer()}

  @typedoc """
  An error. The field position is an **atom** when it names a field of the
  draft, and a **question key** — a string — when it names an answer. A host
  adapter turning these into a changeset knows the definition's keys and can
  map the latter; this library does not create atoms from data.
  """
  @type error :: {atom() | String.t(), {String.t(), keyword()}}

  @type t :: %__MODULE__{
          id: String.t() | nil,
          lock_version: pos_integer() | nil,
          definition_slug: String.t(),
          definition_version: pos_integer(),
          questions: %{optional(String.t()) => Question.t()},
          expires_at: DateTime.t(),
          subject_ref: String.t() | nil,
          operator_ref: String.t() | nil,
          device_ref: String.t() | nil,
          scope: map() | nil,
          started_at: DateTime.t(),
          updated_at: DateTime.t(),
          answers: %{optional(String.t()) => term()},
          outcomes: %{optional(String.t()) => Outcome.t()},
          ink: %{optional(String.t()) => map()}
        }

  @units %{minutes: 60, hours: 3600, days: 86_400}

  @doc """
  Opens a draft against a **published** definition.

  An unpublished definition is refused: a fill is pinned to the version it was
  made against, and a version that can still change is nothing to pin to.

  ## Attributes

    * `:definition` — a published `EhSurveys.Definition`. Required.
    * `:questions` — the questions this draft may take answers for, as a list
      or as a map keyed by key. Required.
    * `:ttl` or `:expires_at` — one of them is required. There is no default,
      because in-progress answers that outlive their purpose are precisely the
      data nobody decided to keep.
    * `:id` — assigned by whatever stores the draft. This library mints no
      identifiers.
    * `:lock_version` — assigned by whatever stores the draft, and the token an
      `EhSurveys.DraftStore` compares to refuse a stale write. `nil` means this
      draft has never been stored, so it cannot be an update of anything.
    * `:grant` — the `EhSurveys.Grant` the fill was authorised with. Supplies
      `subject_ref`, `operator_ref` and `scope`, and is checked against the
      definition: an anonymous grant is refused at `:signed` and above, because
      a signature whose signatory cannot be named is not a documentary-form
      signature. This is "the host supplies attribution once, at draft open"
      (`docs/design.md` §3), so supplying a grant **and** any of the three
      references it carries is refused rather than merged.
    * `:subject_ref`, `:operator_ref`, `:device_ref`, `:scope` — opaque host
      references, recorded and never interpreted. `:device_ref` is not on a
      grant: which tablet somebody used is not an authorisation.
    * `:started_at` — defaults to now, in UTC.
  """
  @spec new(map() | keyword()) :: {:ok, t()} | {:error, [error()]}
  def new(attrs) do
    attrs = Map.new(attrs)

    with {:ok, started_at} <- take_started_at(attrs),
         {:ok, definition} <- take_definition(attrs),
         {:ok, attrs} <- take_grant(attrs, definition),
         {:ok, questions} <- take_questions(attrs),
         {:ok, expires_at} <- take_expiry(attrs, started_at),
         {:ok, refs} <- take_refs(attrs) do
      {:ok,
       struct!(
         __MODULE__,
         Map.merge(refs, %{
           id: Map.get(attrs, :id),
           lock_version: Map.get(attrs, :lock_version),
           definition_slug: definition.slug,
           definition_version: definition.version,
           questions: questions,
           expires_at: expires_at,
           started_at: started_at,
           updated_at: started_at
         })
       )}
    end
  end

  @doc """
  Records an answer, casting it through the question's field type.

  Only ever adds: an answer held for another question is untouched, including
  one on a branch that this answer abandons. That is `flow-v1` §6.4.1, and it
  is the difference between changing an answer and losing work.

  Refuses an expired draft. The TTL is a decision the host made, and accepting
  writes after it would make that decision meaningless — a host that means to
  continue calls `extend/3` first.

  ## Options

    * `:now` — the moment to record, defaulting to now in UTC.
  """
  @spec put_answer(t(), String.t(), term(), keyword()) :: {:ok, t()} | {:error, [error()]}
  def put_answer(draft, key, raw, opts \\ [])

  def put_answer(%__MODULE__{} = draft, key, raw, opts) do
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)

    with :ok <- still_open(draft, now),
         {:ok, question} <- fetch_question(draft, key),
         {:ok, value} <- cast(question, key, raw) do
      {:ok,
       %{
         draft
         | answers: Map.put(draft.answers, key, value),
           outcomes: Map.put(draft.outcomes, key, :answered),
           updated_at: now
       }}
    end
  end

  @doc """
  Records an outcome other than `:answered` — that a question was shown and
  passed over, declined, or merely displayed.

  Three rules are enforced, each from the specification:

    * `:answered` is not recorded this way. An answer comes with a value, and
      `put_answer/4` is the only way to put one in.
    * a `:blocking` question must not be `:skipped` or `:refused`
      (`flow-v1` §6.2.3): it is blocking precisely because the fill cannot
      advance past it unanswered, and recording it as passed over would
      contradict that.
    * `:presented` belongs to a `statement` and to nothing else, and a
      `statement` may carry nothing else (`canon-v1` §6.6.0).

  Recording a non-answer **clears** any value held for that key, because
  §6.4.3 forbids a value beside those outcomes and a value left in the draft
  would be carried into the record.

  ## Options

    * `:now` — the moment to record, defaulting to now in UTC.
  """
  @spec put_outcome(t(), String.t(), Outcome.t(), keyword()) :: {:ok, t()} | {:error, [error()]}
  def put_outcome(draft, key, outcome, opts \\ [])

  def put_outcome(%__MODULE__{} = draft, key, outcome, opts) do
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)

    with :ok <- still_open(draft, now),
         {:ok, question} <- fetch_question(draft, key),
         :ok <- permitted_outcome(question, key, outcome) do
      {:ok,
       %{
         draft
         | answers: Map.delete(draft.answers, key),
           ink: Map.delete(draft.ink, key),
           outcomes: Map.put(draft.outcomes, key, outcome),
           updated_at: now
       }}
    end
  end

  @doc """
  Records captured signature geometry, which is how a `signature` question is
  answered.

  A signature solicits no answer (`canon-v1` §6.4.2), so `put_answer/4` cannot
  record one and its field type refuses every raw value. Its geometry goes to
  `ink` instead, and this is the only function that puts it there — together
  with the `:answered` outcome, because §6.6.4 makes the two one fact: a key is
  in `ink` **if and only if** it is on the path, answered, and its type is
  `signature`. Recording either half alone would produce a record
  `EhSurveys.Submission.load/1` refuses.

  `ink` is an `EhSurveys.Ink` or the §6.7 payload map, and is validated either
  way: coordinates outside `0..1` are refused here rather than at the encoder.
  `put_outcome/4` clears it, so a respondent who signs and then declines leaves
  nothing behind.

  ## Options

    * `:now` — the moment to record, defaulting to now in UTC.
  """
  @spec put_ink(t(), String.t(), Ink.t() | map(), keyword()) :: {:ok, t()} | {:error, [error()]}
  def put_ink(draft, key, ink, opts \\ [])

  def put_ink(%__MODULE__{} = draft, key, ink, opts) do
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)

    with :ok <- still_open(draft, now),
         {:ok, question} <- fetch_question(draft, key),
         :ok <- signature(question, key),
         {:ok, payload} <- ink_payload(ink, key) do
      {:ok,
       %{
         draft
         | ink: Map.put(draft.ink, key, payload),
           outcomes: Map.put(draft.outcomes, key, :answered),
           updated_at: now
       }}
    end
  end

  @doc """
  Whether this draft has passed its expiry.

  ## Examples

      iex> alias EhSurveys.{Definition, Draft, FieldType, Question}
      iex> {:ok, definition} = Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> {:ok, question} = Question.new(%{
      ...>   key: "notes", label: "Notes", gate: :optional, type: %FieldType.Text{}})
      iex> definition = %{definition | questions: [question], entry: question.key, edges: %{question.key => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, published, []} = Definition.publish(definition)
      iex> {:ok, draft} = Draft.new(%{
      ...>   definition: published, questions: [question],
      ...>   expires_at: ~U[2026-01-01 00:00:00Z], started_at: ~U[2025-12-31 23:00:00Z]})
      iex> Draft.expired?(draft, ~U[2026-01-02 00:00:00Z])
      true

  """
  @spec expired?(t(), DateTime.t()) :: boolean()
  def expired?(draft, now \\ DateTime.utc_now())

  def expired?(%__MODULE__{} = draft, now) do
    DateTime.compare(now, draft.expires_at) != :lt
  end

  @doc """
  Pushes the expiry out by a fresh time to live, measured from now.

  This is what a supervised device's activity refresh is: the draft lives as
  long as somebody is filling it, and no longer.

  ## Options

    * `:now` — the moment to measure from, defaulting to now in UTC.
  """
  @spec extend(t(), ttl(), keyword()) :: {:ok, t()} | {:error, [error()]}
  def extend(draft, ttl, opts \\ [])

  def extend(%__MODULE__{} = draft, ttl, opts) do
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)

    case expiry_from_ttl(ttl, now) do
      {:ok, expires_at} -> {:ok, %{draft | expires_at: expires_at, updated_at: now}}
      {:error, error} -> {:error, [error]}
    end
  end

  @doc """
  How far along this fill appears to be. **An estimate, and not a promise.**

  A branching graph has no fixed length. The denominator here is every question
  the draft carries, and almost no respondent is asked all of them: on a form
  where one early answer bypasses half the questions, this understates progress
  by half and then jumps.

  It is offered anyway, because a progress indication is something respondents
  want and an honest estimate beats a fabricated precision. What it must not be
  used for is deciding whether a fill is finished — that is the graph's answer,
  from traversal reaching a terminal, not a count reaching its denominator.

  Returns the question count, how many have any outcome recorded, how many are
  answered, and `recorded / questions` as a fraction.
  """
  @spec progress(t()) :: %{
          questions: non_neg_integer(),
          recorded: non_neg_integer(),
          answered: non_neg_integer(),
          fraction: float()
        }
  def progress(%__MODULE__{} = draft) do
    questions = map_size(draft.questions)

    %{
      questions: questions,
      recorded: map_size(draft.outcomes),
      answered: map_size(draft.answers),
      fraction: fraction(map_size(draft.outcomes), questions)
    }
  end

  # `new/1` refuses an empty question set, but the struct is public and a store
  # rebuilding a draft from a row may hold one before the questions are loaded.
  # Nothing about that deserves an ArithmeticError.
  defp fraction(_recorded, 0), do: 0.0
  defp fraction(recorded, questions), do: recorded / questions

  # Validated like every other attribute, and for a specific reason: it is fed
  # straight to `DateTime.add/3` and `DateTime.compare/2`, so a string — which
  # is how a moment arrives from JSON or a query string — used to raise out of
  # a function that returns an error list for everything else.
  defp take_started_at(attrs) do
    case Map.get(attrs, :started_at) do
      nil -> {:ok, DateTime.utc_now()}
      %DateTime{} = started_at -> {:ok, started_at}
      _other -> {:error, [started_at: {"must be a %{struct}, or absent", [struct: DateTime]}]}
    end
  end

  defp take_definition(attrs) do
    case Map.get(attrs, :definition) do
      %Definition{status: :published} = definition ->
        {:ok, definition}

      %Definition{} ->
        {:error, [definition: {"must be published before it can be filled", []}]}

      _other ->
        {:error, [definition: {"must be an %{struct}", [struct: Definition]}]}
    end
  end

  # The grant is folded into the ordinary attributes rather than carried
  # separately, so that everything after this point sees one shape and a draft
  # opened with a grant is indistinguishable from one opened with the same
  # references written out. What a grant adds is the check.
  defp take_grant(attrs, definition) do
    case Map.get(attrs, :grant) do
      nil ->
        {:ok, attrs}

      %Grant{} = grant ->
        attribution = Grant.attribution(grant)

        with :ok <- valid_grant(grant),
             :ok <- unclaimed(attrs, attribution),
             :ok <- Grant.check(grant, definition) do
          {:ok, attrs |> Map.delete(:grant) |> Map.merge(attribution)}
        end

      _other ->
        {:error, [grant: {"must be an %{struct}, or absent", [struct: Grant]}]}
    end
  end

  # A struct can be assembled by hand, and a grant nobody validated is how an
  # unenforceable `one_per` reaches a record. `EhSurveys.Submission.complete/2`
  # checks the same thing at the other end of the fill.
  defp valid_grant(grant) do
    case Grant.errors(grant) do
      [] -> :ok
      errors -> {:error, errors}
    end
  end

  defp unclaimed(attrs, attribution) do
    claimed =
      for {field, _value} <- attribution, Map.has_key?(attrs, field) do
        {field, {"is supplied by the grant; attribution is given once, at draft open", []}}
      end

    if claimed == [], do: :ok, else: {:error, claimed}
  end

  defp take_questions(attrs) do
    case Map.get(attrs, :questions) do
      questions when is_list(questions) and questions != [] -> index(questions)
      questions when is_map(questions) and map_size(questions) > 0 -> index(Map.values(questions))
      _other -> {:error, [questions: {"must be a non-empty list of questions", []}]}
    end
  end

  defp index(questions) do
    duplicate = duplicate_key(questions)

    cond do
      not Enum.all?(questions, &match?(%Question{}, &1)) ->
        {:error, [questions: {"must all be an %{struct}", [struct: Question]}]}

      not is_nil(duplicate) ->
        {:error, [questions: {"holds %{key} twice", [key: duplicate]}]}

      true ->
        {:ok, Map.new(questions, &{&1.key, &1})}
    end
  end

  defp duplicate_key(questions) do
    keys = for %Question{key: key} <- questions, do: key

    case keys -- Enum.uniq(keys) do
      [] -> nil
      [key | _rest] -> key
    end
  end

  defp take_expiry(attrs, started_at) do
    case {Map.get(attrs, :ttl), Map.get(attrs, :expires_at)} do
      {nil, %DateTime{} = expires_at} ->
        after_start(expires_at, started_at)

      {nil, nil} ->
        {:error, [expires_at: {"needs %{options}", [options: ":ttl or :expires_at"]}]}

      # Before the catch-all, so that a wrong *type* is reported as a wrong
      # type. It used to fall through and be reported as a conflict with a
      # `:ttl` the caller had not passed.
      {nil, _other} ->
        {:error, [expires_at: {"must be a %{struct}", [struct: DateTime]}]}

      {ttl, nil} ->
        wrap(expiry_from_ttl(ttl, started_at))

      {_ttl, _expires_at} ->
        {:error, [expires_at: {"is already set by %{options}", [options: ":ttl"]}]}
    end
  end

  defp after_start(expires_at, started_at) do
    if DateTime.compare(expires_at, started_at) == :gt do
      {:ok, expires_at}
    else
      {:error, [expires_at: {"is not after the draft started", []}]}
    end
  end

  defp wrap({:ok, expires_at}), do: {:ok, expires_at}
  defp wrap({:error, error}), do: {:error, [error]}

  defp expiry_from_ttl({unit, amount}, from)
       when is_integer(amount) and amount > 0 and is_map_key(@units, unit) do
    {:ok, DateTime.add(from, amount * Map.fetch!(@units, unit), :second)}
  end

  defp expiry_from_ttl(_ttl, _from) do
    {:error, {:ttl, {"must be %{shape}", [shape: "{:minutes | :hours | :days, positive integer}"]}}}
  end

  defp take_refs(attrs) do
    # Absence is `Map.fetch/2` returning `:error`, or an explicit `nil` — not
    # "the value is falsy". Written as a truthiness filter, this skipped
    # validation for `false` and then copied it into the struct.
    errors =
      Enum.flat_map([:subject_ref, :operator_ref, :device_ref], fn ref ->
        case Map.fetch(attrs, ref) do
          :error -> []
          {:ok, nil} -> []
          {:ok, value} when is_binary(value) and value != "" -> []
          {:ok, _value} -> [{ref, {"must be an opaque reference, or absent", []}}]
        end
      end)

    scope = Map.get(attrs, :scope)

    cond do
      errors != [] -> {:error, errors}
      not (is_nil(scope) or is_map(scope)) -> {:error, [scope: {"must be a map, or absent", []}]}
      true -> {:ok, Map.take(attrs, [:subject_ref, :operator_ref, :device_ref, :scope])}
    end
  end

  defp still_open(draft, now) do
    if expired?(draft, now) do
      {:error, [expires_at: {"the draft expired at %{at}", [at: draft.expires_at]}]}
    else
      :ok
    end
  end

  defp fetch_question(draft, key) do
    case Map.fetch(draft.questions, key) do
      {:ok, question} ->
        {:ok, question}

      :error ->
        {:error,
         [
           {key,
            {"is not a question in %{slug} v%{version}",
             [slug: draft.definition_slug, version: draft.definition_version]}}
         ]}
    end
  end

  defp cast(question, key, raw) do
    case Question.cast(question, raw) do
      {:ok, value} -> {:ok, value}
      {:error, error} -> {:error, [{key, error}]}
    end
  end

  defp signature(question, key) do
    if Question.type_name(question) == "signature" do
      :ok
    else
      {:error,
       [
         {key,
          {"is a %{type}, and only a %{signature} carries ink",
           [type: Question.type_name(question), signature: "signature"]}}
       ]}
    end
  end

  defp ink_payload(%Ink{} = ink, _key), do: {:ok, Ink.to_payload(ink)}

  defp ink_payload(payload, key) when is_map(payload) do
    case Ink.from_payload(payload) do
      {:ok, ink} -> {:ok, Ink.to_payload(ink)}
      {:error, [{_field, error} | _rest]} -> {:error, [{key, error}]}
    end
  end

  defp ink_payload(_other, key) do
    {:error,
     [
       {key,
        {"must be an %{struct} or the %{shape} of canon-v1 §6.7",
         [struct: Ink, shape: "h, strokes, w"]}}
     ]}
  end

  defp permitted_outcome(_question, key, :answered) do
    {:error,
     [{key, {"comes with a value; record it with %{function}", [function: "put_answer/4"]}}]}
  end

  defp permitted_outcome(question, key, outcome) do
    statement? = Question.type_name(question) == "statement"

    cond do
      not Outcome.outcome?(outcome) ->
        {:error, [{key, {"must be one of %{outcomes}", [outcomes: Outcome.outcomes()]}}]}

      outcome == :presented and not statement? ->
        {:error, [{key, {"only a %{type} is recorded as presented", [type: "statement"]}}]}

      outcome != :presented and statement? ->
        {:error,
         [
           {key, {"a %{type} carries only %{outcome}", [type: "statement", outcome: :presented]}}
         ]}

      not Gate.permits_outcome?(question.gate, outcome) ->
        {:error,
         [{key, {"is %{gate} and cannot be %{outcome}", [gate: question.gate, outcome: outcome]}}]}

      true ->
        :ok
    end
  end

  defimpl Inspect do
    import Inspect.Algebra

    # The likeliest leak of a respondent's answers is not an attacker, it is an
    # error tracker printing a struct. Counts are safe; values are not.
    def inspect(draft, opts) do
      fields = %{
        definition: "#{draft.definition_slug} v#{draft.definition_version}",
        answers: "#{map_size(draft.answers)} redacted",
        ink: "#{map_size(draft.ink)} redacted",
        outcomes: map_size(draft.outcomes),
        expires_at: draft.expires_at
      }

      concat(["#EhSurveys.Draft<", to_doc(fields, opts), ">"])
    end
  end
end
