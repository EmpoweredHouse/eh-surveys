defmodule EhSurveys.Delta do
  @moduledoc """
  What a returning respondent still has to answer, and what they do not.

  A form filled last year is filled again this year, sometimes against a newer
  version of the same document. Asking all of it again wastes somebody's
  afternoon; carrying all of it forward produces a record that says they
  answered things they never saw. This module is the line between those two,
  and it is drawn where `canon-v1` draws it.

  ## The decision this module exists to make

  **A carried answer must not make the new record lie.**

  `canon-v1` §6.5.1 puts the question text inside the payload so that a record
  does not depend on the definition table being unaltered — the text is what
  *that* respondent saw. So if an answer is carried into a question whose label,
  hint, gate, options or type have moved, the new record's snapshot carries the
  **new** text beside an outcome of `answered`, and the record asserts
  something that did not happen. §6.5.2 says why that is not a technicality:
  option labels and guidance text can be load-bearing in a dispute.

  So a carried answer passes two gates, and they are independent:

  1. **The same question.** The five members of §6.5 — `gate`, `hint`, `label`,
     `options`, `type` — equal, compared through the one projection a record is
     written with (`EhSurveys.Question.snapshot/1`).
  2. **Still acceptable.** The previous value re-cast through *this* version's
     field type.

  The second gate exists because **`config` is not in the payload.** `type` is
  the type's name; a field type's configuration is one of the five permitted
  `jsonb` locations and reaches no record. A `text` whose `min_length` rose
  from 2 to 10 has five unchanged members and a previously valid answer that no
  longer casts, and a reworded label is the mirror case: changed text, unchanged
  validation. Folding the two gates into one loses whichever half the
  implementer happened to think of.

  `EhSurveys.Delta.Decision` documents the five outcomes those gates produce.

  ## It reads the record, and no second definition

  `between/2` takes one record and one target definition. The previous
  version's text comes from the record's own snapshot — which is what §6.5.1
  bought — so a delta needs no access to the version that was filled, works
  after that version has been archived, and cannot be wrong about it.

  ## It decides answers, and the graph decides the route

  There is no cursor here and none is produced (`docs/design.md` §4). A delta
  answers *which answers may be reused*; which questions get asked is the
  traversal's answer, recomputed from the seeded answers every turn. Two
  consequences fall out rather than being implemented:

    * a carried answer to a node the new route does not reach simply sits in
      the draft, and completion prunes it — `flow-v1` §6.4.1 permits exactly
      that and §6.4.2 requires the pruning. A reachability analysis here would
      also be wrong, because what is reachable depends on the answers being
      seeded.
    * a node the old route never reached is reachable if the carried answers
      route to it, and it is `:unanswered`, so it is asked. No set difference
      of keys gets that right.

  ## It is pure, and it authorises nothing

  No store, no options, no `EhSurveys.Access` question. A caller holding a
  record already holds every fact a delta reports, so this discloses nothing
  new — the reading ADR 0023 established for `EhSurveys.Submission.verify/1`
  and `M22` used again for `EhSurveys.Evidence.of/1`. Getting the record past
  `{:read, id}` was the authorisation.

  ## What never carries

  **An outcome.** Only `answered` values carry. A skip and a refusal are acts
  performed against a particular form at a particular moment, and replaying one
  as though it happened again is the same falsification, in the case where it
  would be easiest to excuse.

  **A signature.** At any level, ever. `docs/design.md` §1.2 makes the
  signature a property of the **form**, and the form is what changed; a
  geometry replayed onto a new version would be a declaration of intent about
  a document nobody declared it about.

  ## What it is not

  It does not choose which record to delta from — that needs a host's notion of
  a subject, which is the obligation model ADR 0016 retired — and it does not
  decide whether a delta is warranted. `EhSurveys.Policy.review/3` answers
  whether a record the host selected has gone stale.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Delta.Decision
  alias EhSurveys.Outcome
  alias EhSurveys.Question
  alias EhSurveys.Submission

  @enforce_keys [:slug, :from_version, :to_version, :decisions]

  defstruct [:slug, :from_version, :to_version, :decisions]

  @typedoc "An error, in the shape the rest of the library uses."
  @type error :: {atom() | String.t(), {String.t(), keyword()}}

  @type t :: %__MODULE__{
          slug: String.t(),
          from_version: pos_integer(),
          to_version: pos_integer(),
          decisions: [Decision.t()]
        }

  @doc """
  The delta between a record and the version about to be filled.

  Answers one `EhSurveys.Delta.Decision` per key the target version declares,
  in the author's declared order (§4.1), followed by the `:gone` keys — which
  have no position in a version that does not declare them.

  Two refusals, and they send a caller to different places: a target that is
  not published, and a record of another document.

  The target may be a newer version, the **same** version — which is what a
  re-verification of an unchanged form runs, and where everything answered
  carries — or an older one. Nothing here requires it to be newer, because
  nothing here needs to be.

  There is deliberately no example: writing one would mean building a record by
  hand, which `EhSurveys.Submission` says nobody does. See `EhSurveys.DeltaTest`.
  """
  @spec between(Submission.t(), Definition.t()) :: {:ok, t()} | {:error, [error()]}
  def between(previous, %Definition{} = definition) do
    with :ok <- published(definition),
         :ok <- same_document(previous, definition) do
      {:ok, built(previous, definition)}
    end
  end

  @doc """
  The answers a fill may start from: exactly the `:carried` values, cast.

  Computed rather than carried, so that "exactly the carried values and nothing
  else" lives in one place instead of being a coincidence between two members
  that were built together. Hand it to `EhSurveys.Runner.start/3` as
  `:answers`.

  ## Examples

      iex> alias EhSurveys.Delta
      iex> delta = %Delta{slug: "intake", from_version: 1, to_version: 2,
      ...>   decisions: [
      ...>     %Delta.Decision{key: "a", outcome: :carried, value: true},
      ...>     %Delta.Decision{key: "b", outcome: :changed, previous: "old"}]}
      iex> Delta.answers(delta)
      %{"a" => true}

  """
  @spec answers(t()) :: %{optional(String.t()) => term()}
  def answers(%__MODULE__{} = delta) do
    for %Decision{outcome: :carried} = decision <- delta.decisions,
        into: %{},
        do: {decision.key, decision.value}
  end

  @doc """
  The keys a delta reached one outcome about, in the order it reports them.

  ## Examples

      iex> alias EhSurveys.Delta
      iex> delta = %Delta{slug: "intake", from_version: 1, to_version: 2,
      ...>   decisions: [
      ...>     %Delta.Decision{key: "a", outcome: :carried, value: true},
      ...>     %Delta.Decision{key: "b", outcome: :changed, previous: "old"}]}
      iex> Delta.keys(delta, :changed)
      ["b"]

  """
  @spec keys(t(), Decision.outcome()) :: [String.t()]
  def keys(%__MODULE__{} = delta, outcome) do
    for %Decision{outcome: ^outcome} = decision <- delta.decisions, do: decision.key
  end

  @doc """
  What a delta decided about one key, or `nil` for a key it says nothing about.

  ## Examples

      iex> alias EhSurveys.Delta
      iex> delta = %Delta{slug: "intake", from_version: 1, to_version: 1,
      ...>   decisions: [%Delta.Decision{key: "a", outcome: :carried, value: true}]}
      iex> Delta.decision(delta, "a").outcome
      :carried

      iex> alias EhSurveys.Delta
      iex> delta = %Delta{slug: "intake", from_version: 1, to_version: 1, decisions: []}
      iex> Delta.decision(delta, "a")
      nil

  """
  @spec decision(t(), String.t()) :: Decision.t() | nil
  def decision(%__MODULE__{} = delta, key) when is_binary(key) do
    Enum.find(delta.decisions, &(&1.key == key))
  end

  # --- building ---------------------------------------------------------------

  @spec built(Submission.t(), Definition.t()) :: t()
  defp built(previous, %Definition{} = definition) do
    answered = Submission.answers(previous)
    seen = Submission.questions(previous)
    outcomes = Map.new(Submission.path(previous), &{&1.question, &1.outcome})

    declared = for question <- definition.questions, do: decide(question, answered, seen, outcomes)

    %__MODULE__{
      slug: definition.slug,
      from_version: Submission.definition_version(previous),
      to_version: definition.version,
      decisions: declared ++ gone(definition, answered, outcomes)
    }
  end

  # The two gates, in order, and the order is the argument: whether the record
  # may say this was answered is decided before whether the answer would still
  # be accepted. A question whose text moved is asked again whatever its
  # configuration now says, so casting it first would be work whose result is
  # discarded — and, worse, would let a cast failure report a rule change over
  # a question that had really had its wording rewritten.
  @spec decide(Question.t(), map(), map(), %{optional(String.t()) => Outcome.t()}) ::
          Decision.t()
  defp decide(%Question{} = question, answered, seen, outcomes) do
    key = question.key
    was = Map.get(outcomes, key)

    cond do
      not Map.has_key?(answered, key) ->
        %Decision{key: key, outcome: :unanswered, was: was}

      Map.get(seen, key) != Question.snapshot(question) ->
        %Decision{key: key, outcome: :changed, previous: Map.fetch!(answered, key), was: was}

      true ->
        cast(question, Map.fetch!(answered, key), was)
    end
  end

  defp cast(%Question{} = question, previous, was) do
    case Question.cast(question, previous) do
      {:ok, value} ->
        %Decision{key: question.key, outcome: :carried, value: value, was: was}

      {:error, _reason} ->
        %Decision{key: question.key, outcome: :unacceptable, previous: previous, was: was}
    end
  end

  # A key the record answered and this version does not declare. Sorted, so
  # that a delta is deterministic: these keys have no author order to inherit,
  # because the version that ordered them is not the one being filled.
  defp gone(%Definition{} = definition, answered, outcomes) do
    declared = MapSet.new(definition.questions, & &1.key)

    for {key, value} <- Enum.sort(answered), key not in declared do
      %Decision{
        key: key,
        outcome: :gone,
        previous: value,
        was: Map.get(outcomes, key)
      }
    end
  end

  # A delta onto an unpublished definition is a prefill against text nobody has
  # frozen, which is the falsification this module exists to prevent one step
  # earlier, where it is harder to see. `EhSurveys.Runner.start/3` refuses to
  # fill one for the same reason.
  defp published(%Definition{status: :published}), do: :ok

  defp published(%Definition{}) do
    {:error, [definition: {"must be published before a delta is taken against it", []}]}
  end

  defp same_document(previous, %Definition{} = definition) do
    slug = Submission.definition_slug(previous)

    if slug == definition.slug do
      :ok
    else
      {:error,
       [
         previous:
           {"is a record of %{slug}, and this definition is %{other}",
            [slug: slug, other: definition.slug]}
       ]}
    end
  end

  defimpl Inspect do
    import Inspect.Algebra

    def inspect(delta, opts) do
      fields = %{
        template: "#{delta.slug} v#{delta.from_version} to v#{delta.to_version}",
        decisions: decisions(delta)
      }

      concat(["#EhSurveys.Delta<", to_doc(fields, opts), ">"])
    end

    # Counts by outcome rather than the decisions themselves: a delta carries
    # a respondent's answers, and this is what a log line may say about them.
    # Total on purpose — a partially built struct still prints, because an
    # `Inspect` that raises turns the log line the redaction exists for into a
    # crash.
    defp decisions(%{decisions: decisions}) when is_list(decisions) do
      Enum.frequencies_by(decisions, & &1.outcome)
    end

    defp decisions(%{decisions: other}), do: inspect(other)
  end
end
