defmodule EhSurveys.Erasure do
  @moduledoc """
  Erasure against an append-only store: the one place two obligations point in
  opposite directions.

  **A sealed record cannot be redacted.** Altering the content breaks the
  digest, which destroys the property the record exists for — so an erasure
  that edited a record would leave something worse than either obligation
  asked for: a record that neither proves anything nor has been erased.

  So the library **refuses** from `:sealed` up, and supports erasure at
  `:plain`. ADR 0022 is the decision and the reasoning; what follows is what a
  caller needs.

  ## What is refused, and what is offered instead

  The refusal is not "the storage does not support that". It could not be: a
  system may not answer an erasure request with its own schema, and the
  append-only triggers would be the schema. It is refused because the library
  cannot make the determination the request needs — whether the erasure right
  prevails over a retention obligation or over the establishment, exercise or
  defence of legal claims depends on facts about a dispute that are not in this
  library — and because a store whose application role can delete sealed rows
  has no sealed rows at all.

  A host holding an erasure request against a sealed record has three moves,
  and the library is honest about all three:

    1. **Unlink.** The mapping from `subject_ref` to a person lives in the
       host's own identity tables and never in these
       (`docs/design.md` §3): the library holds an opaque token. Deleting that
       mapping leaves a record naming a token nobody can resolve, and
       `mix eh_surveys.orphans` reports exactly those records, so the act is
       auditable. This is the ordinary answer and it needs no operation here.
       It has a limit worth stating: unlinking does not make what remains
       anonymous by itself, because a free-text answer may carry whatever the
       respondent wrote about themselves. Whether the residue is anonymous is
       the controller's assessment.
    2. **Wait, with a date.** Where a statutory retention applies,
       `retained_until/2` says when it lapses and the refusal carries that
       date. Telling somebody *until when* is a different answer from no.
    3. **Decide, and act with authority the application does not have.** Where
       the controller determines the erasure right prevails, the deletion is
       the database owner's — the role that may drop the trigger — and
       `EhSurveys.Erasure.Tombstone.of/3` stays public as the shape of the
       trace to leave behind.

  ## Statutory retention refuses, and says so

  A definition may declare `retention: {:statutory, years}`. Where that
  applies, `erase/2` **refuses with a reason** rather than silently complying
  or silently deleting — because where a retention obligation overrides an
  erasure right, refusing is the correct answer and the host needs it in
  writing, with the date the obligation lapses. That holds at `:plain` too.

  The retention period is counted from the fill and in **calendar years**, not
  in 365-day blocks: seven years from a leap day is the same day seven years
  later, which is how such an obligation is written down.

  ## Two functions, and only one of them touches a store

  `erase/2` is the **decision**: given a record and its definition it says
  whether an erasure may proceed and produces what must be written. There is no
  database in it, which is what lets the decision — the part that must be
  right — be tested without one.

  `execute/2` is the **operation**: `EhSurveys.Access` in front, an
  `EhSurveys.Store` behind, and the same six outcomes
  `EhSurveys.Authoring` answers with. It asks `{:erase, id}`, which is its own
  authority (ADR 0023), and a granted one still does not make a sealed record
  removable.
  """

  alias EhSurveys.Authoring
  alias EhSurveys.Definition
  alias EhSurveys.Erasure.Tombstone
  alias EhSurveys.Submission

  @typedoc "An error, in the shape the rest of the library uses."
  @type error :: {atom(), {String.t(), keyword()}}

  @doc """
  Decides whether a record may be erased, and produces the tombstone if it may.

  On success the caller receives the tombstone to write, and must delete the
  submission and its children in the same transaction —
  `EhSurveys.Store.erase_submission/3` is that transaction, and `execute/2` is
  the whole operation. On refusal the caller receives the reason: that the
  record is sealed, or the date a retention obligation lapses.

  ## Options

    * `:definition` — the published definition the record was made against.
      Required: the retention obligation is declared there.
    * `:ground` — why the record is being erased. Required.
    * `:erased_at` — defaults to now, in UTC.
  """
  @spec erase(Submission.t(), keyword()) :: {:ok, Tombstone.t()} | {:error, [error()]}
  def erase(submission, opts) do
    with {:ok, definition} <- take_definition(submission, opts),
         {:ok, ground} <- take_ground(opts),
         {:ok, at} <- take_moment(opts),
         :ok <- erasable(submission),
         :ok <- identifiable(submission),
         :ok <- permitted(definition, submission, at) do
      {:ok, Tombstone.of(submission, ground, at)}
    end
  end

  @doc """
  Erases a stored record: authorised, decided, and written in one transaction.

  Asks `{:erase, id}` **first**, so a refusal cannot have read or written
  anything. Then the record and the definition it pins are read, `erase/2`
  decides, and `EhSurveys.Store.erase_submission/3` deletes the record with its
  children and writes the tombstone atomically. The store refuses a sealed
  record and an unlapsed retention independently, whatever was decided here.

  Answers with `EhSurveys.Authoring`'s six outcomes. A decision this module
  refuses is `{:error, {:validation, errors}}`, because what was asked for is
  not a thing that can be done rather than a state the store is in.

  ## Idempotency and concurrency

  Erasing a record that is already erased answers `{:ok, tombstone}` with the
  tombstone that is stored — the same reading `EhSurveys.Store.put_submission/2`
  gives a retry. An id that names neither a record nor a tombstone is
  `{:error, :not_found}`. Two concurrent erasures of one record serialise on
  the record's own lock, and the second sees the tombstone.

  A record that has been **superseded** is `{:error, {:conflict,
  :already_superseded}}`: its successor names it, and erasing it would leave a
  correction pointing at nothing. A chain is erased newest first.

  ## Options

    * `:store` — the `EhSurveys.Store` implementation. Required.
    * `:ground` — why the record is being erased. Required.
    * `:erased_at` — defaults to now, in UTC.
    * `:context`, `:config` — as everywhere in this layer.

  Everything else is passed to the store untouched.
  """
  @spec execute(String.t(), keyword()) :: {:ok, Tombstone.t()} | {:error, Authoring.error()}
  def execute(id, opts) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         {:ok, _grant} <- Authoring.authorize({:erase, id}, opts) do
      # A record that is already erased is not there to be read, so the
      # idempotent answer comes from the tombstone rather than from the record:
      # an id naming neither is the `:not_found` this returns.
      case unwrap(store.fetch_submission(id, opts), store) do
        {:ok, record} -> written(store, id, record, opts)
        {:error, :not_found} -> unwrap(store.fetch_tombstone(id, opts), store)
        {:error, error} -> {:error, error}
      end
    end
  end

  @spec written(module(), String.t(), Submission.t(), keyword()) ::
          {:ok, Tombstone.t()} | {:error, Authoring.error()}
  defp written(store, id, record, opts) do
    with {:ok, definition} <- pinned(store, record, opts),
         {:ok, tombstone} <- decided(record, definition, opts) do
      unwrap(store.erase_submission(id, tombstone, opts), store)
    end
  end

  @doc """
  When a statutory retention obligation lapses, or `nil` where there is none.

  Counted from the fill, in calendar years.

  ## Examples

      iex> alias EhSurveys.{Definition, Erasure}
      iex> {:ok, definition} = Definition.new(
      ...>   slug: "consent", kind: :consent, assurance: :plain,
      ...>   signature_required: :none, retention: {:statutory, 7})
      iex> question = %EhSurveys.Question{key: "a", label: "A", gate: :optional, type: %EhSurveys.FieldType.Boolean{}}
      iex> definition = %{definition | questions: [question], entry: "a", edges: %{"a" => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, published, []} = Definition.publish(definition)
      iex> Erasure.retained_until(published, ~U[2024-02-29 09:00:00Z])
      ~U[2031-02-28 09:00:00Z]

  """
  @spec retained_until(Definition.t(), DateTime.t() | Submission.t()) :: DateTime.t() | nil
  def retained_until(definition, filled_at)

  def retained_until(%Definition{retention: nil}, _filled_at), do: nil

  def retained_until(%Definition{retention: {:statutory, years}}, %DateTime{} = filled_at) do
    add_years(filled_at, years)
  end

  def retained_until(%Definition{} = definition, filled_at) do
    if Submission.submission?(filled_at) do
      retained_until(definition, Submission.submitted_at(filled_at))
    else
      raise ArgumentError,
            "a retention period is counted from a moment or a record, and " <>
              "#{inspect(filled_at)} is neither"
    end
  end

  # A tombstone answers "a record existed and is gone", and it can only answer
  # that if it names which one. Asked after `erasable/1`, so the record here is
  # `:plain` and has no digest to be named by — which leaves the id, and a
  # record with no id has never been stored and so has nothing to erase.
  defp identifiable(submission) do
    case Submission.id(submission) do
      id when is_binary(id) and id != "" ->
        :ok

      _absent ->
        {:error,
         [
           submission:
             {"carries no id, and a %{plain} record has no digest to be named by, so its " <>
                "tombstone would identify nothing; store it before erasing it", [plain: :plain]}
         ]}
    end
  end

  # The policy of ADR 0022, decided here because this is where the decision
  # lives. It is checked before retention: a sealed record is refused whatever
  # the date, and leading with the reason that never lapses is what stops a
  # host waiting for one that does.
  defp erasable(submission) do
    level = Submission.assurance(submission)

    if level == :plain do
      :ok
    else
      {:error,
       [
         assurance:
           {"is %{level}, and a %{level} record is not erased in place: the content is " <>
              "the bytes the digest proves. See the module documentation for what a host " <>
              "answers instead", [level: level]}
       ]}
    end
  end

  defp permitted(definition, submission, at) do
    case retained_until(definition, submission) do
      nil ->
        :ok

      until ->
        if DateTime.compare(at, until) == :lt do
          {:error,
           [
             retention:
               {"a statutory retention of %{years} years applies until %{until}, and " <>
                  "overrides the erasure until then",
                [years: years(definition.retention), until: until]}
           ]}
        else
          :ok
        end
    end
  end

  # Calendar years, with the leap-day case clamped to the last day of the
  # month: 29 February plus seven years is 28 February, because there is no
  # 29 February 2031 and an obligation written in years does not skip a year.
  defp add_years(%DateTime{} = moment, years) do
    year = moment.year + years
    day = min(moment.day, :calendar.last_day_of_the_month(year, moment.month))

    %{moment | year: year, day: day}
  end

  defp years({:statutory, years}), do: years

  defp take_definition(submission, opts) do
    case Keyword.get(opts, :definition) do
      %Definition{status: :published} = definition ->
        if definition.slug == Submission.definition_slug(submission) do
          {:ok, definition}
        else
          {:error,
           [
             definition:
               {"is %{slug}, and this record was made against %{other}",
                [slug: definition.slug, other: Submission.definition_slug(submission)]}
           ]}
        end

      %Definition{} ->
        {:error, [definition: {"must be published", []}]}

      _other ->
        {:error, [definition: {"must be an %{struct}", [struct: Definition]}]}
    end
  end

  defp take_ground(opts) do
    case Keyword.get(opts, :ground) do
      ground when is_binary(ground) and ground != "" ->
        {:ok, ground}

      _other ->
        {:error,
         [
           ground:
             {"is required: a tombstone whose ground is not recorded cannot answer why " <>
                "the record is gone", []}
         ]}
    end
  end

  defp take_moment(opts) do
    case Keyword.get_lazy(opts, :erased_at, &DateTime.utc_now/0) do
      %DateTime{} = at -> {:ok, at}
      _other -> {:error, [erased_at: {"must be a %{struct}", [struct: DateTime]}]}
    end
  end

  # --- the operation ------------------------------------------------------------

  defp pinned(store, record, opts) do
    unwrap(
      store.fetch_definition(
        Submission.definition_slug(record),
        Submission.definition_version(record),
        opts
      ),
      store
    )
  end

  # The decision's refusal is a validation error rather than a conflict: a
  # sealed record does not become erasable later and neither does a record with
  # no ground, so a caller retrying either is retrying something that cannot
  # start working. An unlapsed retention is the one that does become permitted,
  # and it is refused here with the date rather than as a bare conflict, which
  # is the whole reason the decision is made outside the store as well as
  # inside it.
  @spec decided(Submission.t(), Definition.t(), keyword()) ::
          {:ok, Tombstone.t()} | {:error, Authoring.error()}
  defp decided(record, definition, opts) do
    case erase(record, Keyword.put(opts, :definition, definition)) do
      {:ok, tombstone} -> {:ok, tombstone}
      {:error, errors} -> {:error, {:validation, errors}}
    end
  end

  # Specified for the reason `EhSurveys.Authoring`'s helpers are: a store is a
  # module named at runtime, so without a declared shape at this boundary the
  # whole function's return type becomes whatever a store might say.
  @spec unwrap(term(), module()) :: {:ok, term()} | {:error, Authoring.error()}
  defp unwrap(answer, store) do
    case Authoring.checked(answer, store) do
      {:ok, value} -> {:ok, value}
      {:error, error} -> {:error, error}
    end
  end
end
