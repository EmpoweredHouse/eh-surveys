defmodule EhSurveys.Policy do
  @moduledoc """
  What happens to a record over time: how long it stays valid, how it is
  withdrawn, and what becomes of a fill nobody finished.

  Three answers, and each is a decision about who decides.

  ## Expiry prompts and never blocks

  A definition may declare `validity: {:days, n}`, counted **from the fill**.
  When it lapses, this library says so and does nothing else: `review/3`
  returns a prompt, and no function here refuses an action because a record is
  old.

  That is deliberate. A record does not stop being what happened; a consent
  from four years ago is still evidence that consent was given four years ago.
  Whether it is still *operative* is the host's rule, not this library's, and
  a library that blocked would be making a policy decision on behalf of every
  consumer — including the ones for whom the answer is "ask again next time
  they visit, and carry on".

  ## Validity is a period; consent is not

  A definition with `validity: nil` has no expiry at all, and that is what a
  consent looks like: it holds until it is **withdrawn**, not until it lapses.
  Nothing here inspects `kind` to work that out — `kind` is a host-chosen atom
  this library never interprets — so a consent is recognised by having no
  validity period, which is a property of the document rather than of a label.

  ## Withdrawal has two shapes, because sealed rows cannot change

  At `:plain` a withdrawal is a state change: the record is ordinary data and
  `EhSurveys.Submission.withdraw/1` marks it.

  From `:sealed` up it is a **new record**. The original row cannot be touched
  — altering it would break the digest that is the reason it exists — so
  `withdraw/2` produces a `EhSurveys.Policy.Withdrawal` referencing the
  submission and its digest. The original stays exactly as it was and keeps
  verifying; what changed is that something now says it was withdrawn.

  ## Retroactive sealing is impossible

  It looks reversible and it is not, which is why it is stated here rather
  than in a footnote. A `:plain` record has no canonical bytes, and a digest
  cannot be taken over bytes nobody encoded — so raising a definition's level
  does not seal the records already made under it. Raising the level is a new
  definition version; existing records keep the level they were sealed at, and
  `EhSurveys.Assurance.below_current/2` is how you find out which ones are
  behind. There is no function in this library that turns an unsealed record
  into a sealed one, and there cannot be.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.Policy.Withdrawal
  alias EhSurveys.Submission

  @typedoc "An error or a prompt, in the shape the rest of the library uses."
  @type message :: {String.t(), keyword()}

  @typedoc """
  What a review found. `:indefinite` is a document with no validity period —
  a consent — which holds until withdrawn.
  """
  @type state :: :indefinite | :valid | :expired | :withdrawn

  @doc """
  When a record stops being valid, or `nil` for a document with no validity
  period.

  Counted from the fill, not from publication: what matters is when this
  respondent answered.

  ## Examples

      iex> alias EhSurveys.{Definition, Policy}
      iex> {:ok, definition} = Definition.new(
      ...>   slug: "screening", kind: :survey, assurance: :plain,
      ...>   signature_required: :none, validity: {:days, 30})
      iex> question = %EhSurveys.Question{key: "a", label: "A", gate: :optional, type: %EhSurveys.FieldType.Boolean{}}
      iex> definition = %{definition | questions: [question], entry: "a", edges: %{"a" => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, published, []} = Definition.publish(definition)
      iex> Policy.valid_until(published, ~U[2026-09-07 09:00:00Z])
      ~U[2026-10-07 09:00:00Z]

  """
  @spec valid_until(Definition.t(), DateTime.t() | Submission.t()) :: DateTime.t() | nil
  def valid_until(definition, filled_at)

  def valid_until(%Definition{validity: nil}, _filled_at), do: nil

  def valid_until(%Definition{validity: {:days, days}}, %DateTime{} = filled_at) do
    DateTime.add(filled_at, days * 86_400, :second)
  end

  def valid_until(%Definition{} = definition, filled_at) do
    if Submission.submission?(filled_at) do
      valid_until(definition, Submission.submitted_at(filled_at))
    else
      raise ArgumentError,
            "a validity period is counted from a moment or a record, and " <>
              "#{inspect(filled_at)} is neither"
    end
  end

  @doc """
  Reviews a record against its definition's validity period.

  Returns the state, when it lapses, and a prompt — never a refusal. The
  prompt is a message and its interpolation values, so a host renders it in
  the host's own words and language.

  ## Options

    * `:now` — the moment to review at, defaulting to now in UTC. Injectable
      because a policy that can only be tested by waiting is a policy nobody
      tests.
    * `:withdrawal` — the withdrawal of this record, if there is one. **From
      `:sealed` up this is the only way a review can know**, because a
      withdrawal there is a separate record rather than a state on this one
      (`withdraw/2`), and a review that was not told would answer that a
      withdrawn consent still holds. No store callback persists it, so it
      comes from wherever the host kept it.

  Raises `ArgumentError` when the definition is not the one the record was made
  against, or when the withdrawal belongs to another record: both would produce
  a confident answer about the wrong document.
  """
  @spec review(Definition.t(), Submission.t(), keyword()) :: %{
          state: state(),
          valid_until: DateTime.t() | nil,
          prompt: message() | nil
        }
  def review(%Definition{} = definition, submission, opts \\ []) do
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)
    withdrawal = Keyword.get(opts, :withdrawal)

    same_definition!(definition, submission)
    of_this_record!(withdrawal, submission)

    until = valid_until(definition, submission)

    cond do
      Submission.withdrawn?(submission) or not is_nil(withdrawal) ->
        %{state: :withdrawn, valid_until: until, prompt: withdrawn_prompt()}

      is_nil(until) ->
        %{state: :indefinite, valid_until: nil, prompt: nil}

      DateTime.compare(now, until) == :lt ->
        %{state: :valid, valid_until: until, prompt: nil}

      true ->
        %{state: :expired, valid_until: until, prompt: expired_prompt(definition, until)}
    end
  end

  @doc """
  Whether a record's validity period has lapsed.

  False for a document with no validity period: a consent does not expire.

  ## Options

    * `:now` — as in `review/3`.
  """
  @spec expired?(Definition.t(), Submission.t(), keyword()) :: boolean()
  def expired?(%Definition{} = definition, submission, opts \\ []) do
    review(definition, submission, opts).state == :expired
  end

  @doc """
  Withdraws a record, in whichever of the two shapes its level allows.

  Returns `{:ok, {:state_change, submission}}` at `:plain`, where the record
  is ordinary data, and `{:ok, {:new_record, withdrawal}}` from `:sealed` up,
  where the original cannot be touched. The state change is persisted by
  `EhSurveys.Store.withdraw_submission/2`; the new record is the host's to
  keep, since no store callback takes it. What this function decides is which
  one is correct.

  ## Options

    * `:ground` — why it was withdrawn. Required, for the same reason a
      correction's reason is: a withdrawal with no ground cannot be told from
      a mistake.
    * `:withdrawn_at` — defaults to now, in UTC.
  """
  @spec withdraw(Submission.t(), keyword()) ::
          {:ok, {:state_change, Submission.t()} | {:new_record, Withdrawal.t()}}
          | {:error, [{atom(), message()}]}
  def withdraw(submission, opts) do
    with {:ok, ground} <- take_ground(opts),
         {:ok, at} <- take_moment(opts) do
      if Submission.sealed?(submission) do
        {:ok, {:new_record, Withdrawal.of(submission, ground, at)}}
      else
        case Submission.withdraw(submission) do
          {:ok, withdrawn} -> {:ok, {:state_change, withdrawn}}
          {:error, errors} -> {:error, errors}
        end
      end
    end
  end

  @doc """
  What to do with a draft nobody finished.

  `:keep` while it is within its time to live, and `{:discard, reason}` once it
  is past. Discard means **delete**, and there is no tombstone: a tombstone
  records that a record existed, and a draft was never a record. In-progress
  answers to a form nobody completed are the clearest case of data with no
  remaining purpose, and keeping them would need a justification nobody has.

  ## Options

    * `:now` — the moment to judge at, defaulting to now in UTC.

  ## Examples

      iex> alias EhSurveys.{Definition, Draft, FieldType, Policy, Question}
      iex> {:ok, definition} = Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> {:ok, question} = Question.new(%{
      ...>   key: "notes", label: "Notes", gate: :optional, type: %FieldType.Text{}})
      iex> definition = %{definition | questions: [question], entry: question.key, edges: %{question.key => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, published, []} = Definition.publish(definition)
      iex> {:ok, draft} = Draft.new(%{
      ...>   definition: published, questions: [question], ttl: {:hours, 1},
      ...>   started_at: ~U[2026-09-07 09:00:00Z]})
      iex> Policy.on_abandon(draft, now: ~U[2026-09-07 09:30:00Z])
      :keep
      iex> {:discard, {message, _opts}} = Policy.on_abandon(draft, now: ~U[2026-09-07 11:00:00Z])
      iex> message
      "expired at %{at}; delete it, and write no tombstone — a draft was never a record"

  """
  @spec on_abandon(Draft.t(), keyword()) :: :keep | {:discard, message()}
  def on_abandon(%Draft{} = draft, opts \\ []) do
    now = Keyword.get_lazy(opts, :now, &DateTime.utc_now/0)

    if Draft.expired?(draft, now) do
      {:discard,
       {"expired at %{at}; delete it, and write no tombstone — a draft was never a record",
        [at: draft.expires_at]}}
    else
      :keep
    end
  end

  # A review of record A against definition B would answer B's question about
  # A's dates: a confident answer about the wrong document, which is worse than
  # no answer. It cannot be an error tuple, because a review returns a map, so
  # it is a caller error and it raises.
  defp same_definition!(definition, submission) do
    slug = Submission.definition_slug(submission)

    unless definition.slug == slug do
      raise ArgumentError,
            "this record was made against #{slug}, and #{definition.slug} was given"
    end
  end

  defp of_this_record!(nil, _submission), do: :ok

  defp of_this_record!(%Withdrawal{} = withdrawal, submission) do
    id = Submission.id(submission)
    digest = Submission.digest(submission)

    matches? =
      (not is_nil(id) and withdrawal.submission_id == id) or
        (not is_nil(digest) and withdrawal.digest == digest)

    unless matches? do
      raise ArgumentError, "the withdrawal given does not reference this record"
    end
  end

  defp of_this_record!(other, _submission) do
    raise ArgumentError,
          ":withdrawal must be an #{inspect(Withdrawal)}, and #{inspect(other)} is not"
  end

  defp expired_prompt(definition, until) do
    {"lapsed at %{at}, %{period} after it was filled; ask again rather than refusing",
     [at: until, period: period(definition.validity)]}
  end

  defp withdrawn_prompt do
    {"was withdrawn; it remains a record of what happened and is not operative", []}
  end

  defp period({:days, days}), do: "#{days} days"

  defp take_ground(opts) do
    case Keyword.get(opts, :ground) do
      ground when is_binary(ground) and ground != "" ->
        {:ok, ground}

      _other ->
        {:error,
         [ground: {"is required: a withdrawal with no ground cannot be told from a mistake", []}]}
    end
  end

  defp take_moment(opts) do
    case Keyword.get_lazy(opts, :withdrawn_at, &DateTime.utc_now/0) do
      %DateTime{} = at -> {:ok, at}
      _other -> {:error, [withdrawn_at: {"must be a %{struct}", [struct: DateTime]}]}
    end
  end
end
