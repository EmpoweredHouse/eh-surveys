defmodule EhSurveys.MemoryStore do
  @moduledoc false
  # The second implementation of `EhSurveys.Store` and `EhSurveys.DraftStore`,
  # and the reason `EhSurveys.Store.Conformance` is a contract rather than a
  # description of PostgreSQL. It stores maps in an `Agent` and shares nothing
  # with the optional package: no SQL, no transactions, no triggers, no
  # deferred constraints. Anything both of them satisfy is the behaviour's.
  #
  # An `Agent` is doing two jobs a database does with locks. Every write runs
  # inside one `get_and_update/3`, which is why a half-written record cannot
  # exist and why exactly one of two concurrent draft writers wins.

  @behaviour EhSurveys.DraftStore
  @behaviour EhSurveys.InvitationStore
  @behaviour EhSurveys.Store

  alias EhSurveys.Definition
  alias EhSurveys.Invitation
  alias EhSurveys.Orphans.Reference
  alias EhSurveys.Store

  @empty %{
    definitions: %{},
    submissions: %{},
    drafts: %{},
    invitations: %{},
    tombstones: %{},
    timestamps: %{}
  }

  @spec start_link(keyword()) :: Agent.on_start()
  def start_link(_opts \\ []), do: Agent.start_link(fn -> @empty end)

  # --- definitions -----------------------------------------------------------

  @impl EhSurveys.Store
  def put_definition(%Definition{} = definition, opts) do
    if Definition.published?(definition) do
      validation(
        status:
          {"is published; publish a stored draft with %{function}",
           [function: "publish_definition/3"]}
      )
    else
      with {:ok, rows} <- rows(Store.Definition.to_rows(definition, opts)) do
        write(opts, fn state ->
          case state.definitions[{rows.slug, rows.version}] do
            %{status: :published} ->
              {conflict(:published_definition), state}

            _absent_or_draft ->
              {read_definition(rows, opts),
               put_in(state.definitions[{rows.slug, rows.version}], rows)}
          end
        end)
      end
    end
  end

  @impl EhSurveys.Store
  def fetch_definition(slug, version, opts) do
    read(opts, fn state ->
      case state.definitions[{slug, version}] do
        nil -> {:error, :not_found}
        rows -> read_definition(rows, opts)
      end
    end)
  end

  @impl EhSurveys.Store
  def fetch_published_definition(slug, opts) do
    read(opts, fn state ->
      case latest_published(state, slug) do
        nil -> {:error, :not_found}
        rows -> read_definition(rows, opts)
      end
    end)
  end

  @impl EhSurveys.Store
  def publish_definition(slug, version, opts) do
    write(opts, fn state ->
      case state.definitions[{slug, version}] do
        nil ->
          {{:error, :not_found}, state}

        %{status: :published} ->
          {conflict(:published_definition), state}

        rows ->
          publish(state, rows, opts)
      end
    end)
  end

  @impl EhSurveys.Store
  def delete_definition(slug, version, opts) do
    write(opts, fn state ->
      case state.definitions[{slug, version}] do
        nil -> {{:error, :not_found}, state}
        %{status: :published} -> {conflict(:published_definition), state}
        _draft -> {:ok, %{state | definitions: Map.delete(state.definitions, {slug, version})}}
      end
    end)
  end

  defp publish(state, rows, opts) do
    with {:ok, draft} <- read_definition(rows, opts) do
      previous = published_struct(state, rows.slug, opts)

      case Definition.publish(draft, publish_opts(opts, previous)) do
        {:ok, published, warnings} ->
          case Store.Definition.to_rows(published, opts) do
            {:ok, written} ->
              state = put_in(state.definitions[{rows.slug, rows.version}], written)

              case read_definition(written, opts) do
                {:ok, stored} -> {{:ok, stored, warnings}, state}
                {:error, error} -> {{:error, error}, state}
              end

            {:error, errors} ->
              {{:validation, errors} |> then(&{:error, &1}), state}
          end

        {:error, errors} ->
          {{:error, {:validation, errors}}, state}
      end
    else
      {:error, error} -> {{:error, error}, state}
    end
  end

  defp publish_opts(opts, previous) do
    opts
    |> Keyword.take([:published_at, :published_by, :config])
    |> Keyword.put(:previous, previous)
  end

  defp published_struct(state, slug, opts) do
    with rows when not is_nil(rows) <- latest_published(state, slug),
         {:ok, definition} <- read_definition(rows, opts) do
      definition
    else
      _none -> nil
    end
  end

  defp latest_published(state, slug) do
    state.definitions
    |> Map.values()
    |> Enum.filter(&(&1.slug == slug and &1.status == :published))
    |> Enum.max_by(& &1.version, fn -> nil end)
  end

  defp read_definition(rows, opts) do
    case Store.Definition.from_rows(rows, opts) do
      {:ok, definition} -> {:ok, definition}
      {:error, errors} -> {:error, {:validation, errors}}
    end
  end

  # --- records ---------------------------------------------------------------

  @impl EhSurveys.Store
  def put_submission(submission, opts) do
    write(opts, fn state ->
      with {:ok, definition} <- stored_definition(state, submission, opts),
           {:ok, rows} <- to_submission_rows(submission, definition, opts),
           :ok <- unerased(state, rows),
           :ok <- linkable(state, rows),
           :ok <- unanswered(state, rows) do
        case state.submissions[rows.id] do
          nil ->
            {read_submission(rows, definition, opts), put_in(state.submissions[rows.id], rows)}

          ^rows ->
            {read_submission(rows, definition, opts), state}

          _different ->
            {conflict(:content_differs), state}
        end
      else
        {:error, error} -> {{:error, error}, state}
      end
    end)
  end

  @impl EhSurveys.Store
  def fetch_submission(id, opts) do
    read(opts, fn state ->
      with {:ok, rows} <- stored_submission(state, id),
           {:ok, definition} <- pinned_definition(state, rows, opts) do
        read_submission(rows, definition, opts)
      end
    end)
  end

  @impl EhSurveys.Store
  def fetch_successor(id, opts) do
    read(opts, fn state ->
      successor =
        state.submissions
        |> Map.values()
        |> Enum.find(&(&1.supersedes_id == id))

      with rows when not is_nil(rows) <- successor,
           {:ok, definition} <- pinned_definition(state, rows, opts) do
        read_submission(rows, definition, opts)
      else
        nil -> {:error, :not_found}
        {:error, error} -> {:error, error}
      end
    end)
  end

  @impl EhSurveys.Store
  def withdraw_submission(id, opts) do
    write(opts, fn state ->
      with {:ok, rows} <- stored_submission(state, id),
           {:ok, definition} <- pinned_definition(state, rows, opts),
           {:ok, record} <- read_submission(rows, definition, opts),
           {:ok, withdrawn} <- withdraw(record),
           {:ok, written} <- to_submission_rows(withdrawn, definition, opts) do
        {read_submission(written, definition, opts), put_in(state.submissions[id], written)}
      else
        {:error, error} -> {{:error, error}, state}
      end
    end)
  end

  defp withdraw(record) do
    if EhSurveys.Submission.sealed?(record) do
      conflict(:sealed_record)
    else
      case EhSurveys.Submission.withdraw(record) do
        {:ok, withdrawn} -> {:ok, withdrawn}
        {:error, errors} -> {:error, {:validation, errors}}
      end
    end
  end

  # A tombstone is written once and says the record with that id is gone, so an
  # id it names cannot be claimed again. In PostgreSQL the tombstone's primary
  # key refuses the second erasure of a reused id with a constraint violation;
  # this refuses the reuse itself, and both adapters have to say the same thing.
  defp unerased(state, rows) do
    if Map.has_key?(state.tombstones, rows.id), do: conflict(:erased), else: :ok
  end

  # A correction is refused before anything is written, so a refused chain
  # leaves nothing behind. The unique-successor rule is the store's here; in
  # PostgreSQL it is a unique index, and both have to say the same thing.
  defp linkable(_state, %{supersedes_id: nil}), do: :ok

  defp linkable(state, rows) do
    cond do
      not Map.has_key?(state.submissions, rows.supersedes_id) ->
        conflict(:missing_predecessor)

      Enum.any?(state.submissions, fn {id, stored} ->
        stored.supersedes_id == rows.supersedes_id and id != rows.id
      end) ->
        conflict(:already_superseded)

      true ->
        :ok
    end
  end

  # One slot per definition slug, held by whichever record claimed it first. A
  # record with no key claims nothing.
  defp unanswered(_state, %{dedup_key: nil}), do: :ok

  defp unanswered(state, rows) do
    taken =
      Enum.any?(state.submissions, fn {id, stored} ->
        id != rows.id and stored.dedup_key == rows.dedup_key and
          stored.definition_slug == rows.definition_slug
      end)

    if taken, do: conflict(:already_answered), else: :ok
  end

  defp stored_definition(state, submission, opts) do
    slug = EhSurveys.Submission.definition_slug(submission)
    version = EhSurveys.Submission.definition_version(submission)

    case state.definitions[{slug, version}] do
      nil -> {:error, :not_found}
      %{status: :draft} -> conflict(:unpublished_definition)
      rows -> read_definition(rows, opts)
    end
  end

  defp pinned_definition(state, rows, opts) do
    case state.definitions[{rows.definition_slug, rows.definition_version}] do
      nil -> {:error, :not_found}
      definition -> read_definition(definition, opts)
    end
  end

  defp stored_submission(state, id) do
    case state.submissions[id] do
      nil -> {:error, :not_found}
      rows -> {:ok, rows}
    end
  end

  defp to_submission_rows(submission, definition, opts) do
    rows(Store.Submission.to_rows(submission, definition, opts))
  end

  defp read_submission(rows, definition, opts) do
    case Store.Submission.from_rows(rows, definition, opts) do
      {:ok, record} -> {:ok, record}
      {:error, errors} -> {:error, {:validation, errors}}
    end
  end

  # --- erasure ---------------------------------------------------------------

  # A record and its children are one map entry here, so "delete the record and
  # its children and write the tombstone atomically" is one `get_and_update`.
  # What is not free is the rule, and that is deliberately not written here:
  # `EhSurveys.Store.Erasure.check/3` is the same function the PostgreSQL
  # adapter calls, so the two cannot disagree about which records may go.
  @impl EhSurveys.Store
  def erase_submission(id, tombstone, opts) do
    write(opts, fn state ->
      with {:ok, rows} <- stored_submission(state, id),
           {:ok, definition} <- pinned_definition(state, rows, opts),
           {:ok, record} <- read_submission(rows, definition, opts),
           :ok <- unsuperseded(state, id),
           :ok <- Store.Erasure.check(record, definition, tombstone),
           {:ok, row} <- erasure_rows(tombstone) do
        state =
          state
          |> Map.update!(:submissions, &Map.delete(&1, id))
          |> put_in([:tombstones, id], row)

        {read_tombstone(row), state}
      else
        {:error, error} -> {{:error, error}, state}
      end
    end)
  end

  @impl EhSurveys.Store
  def fetch_tombstone(id, opts) do
    read(opts, fn state ->
      case state.tombstones[id] do
        nil -> {:error, :not_found}
        row -> read_tombstone(row)
      end
    end)
  end

  # The successor's foreign key is what refuses this in PostgreSQL; here it is
  # a scan, and both have to say the same thing.
  defp unsuperseded(state, id) do
    if Enum.any?(state.submissions, fn {_id, rows} -> rows.supersedes_id == id end) do
      conflict(:already_superseded)
    else
      :ok
    end
  end

  defp erasure_rows(tombstone), do: rows(Store.Erasure.to_row(tombstone))

  defp read_tombstone(row) do
    case Store.Erasure.from_row(row) do
      {:ok, tombstone} -> {:ok, tombstone}
      {:error, errors} -> {:error, {:validation, errors}}
    end
  end

  # --- timestamps ------------------------------------------------------------

  # Keyed by `{submission_id, token_digest}`, which is what makes a repeat of
  # one token the same entry and a re-stamp a new one. In PostgreSQL that is a
  # primary key; here it is a map key, and both have to say the same thing.
  @impl EhSurveys.Store
  def put_timestamp(timestamp, opts) do
    write(opts, fn state ->
      with :ok <- storable(timestamp),
           {:ok, rows} <- stored_submission(state, timestamp.submission_id),
           :ok <- stampable(rows, timestamp) do
        # Normalised before it is compared or kept, because that is what the
        # PostgreSQL adapter's columns do to it — and a repeat of one token has
        # to be the same answer in both adapters whether or not the caller went
        # through `EhSurveys.Timestamp.new/1`.
        timestamp = EhSurveys.Timestamp.stored(timestamp)
        key = {timestamp.submission_id, EhSurveys.Timestamp.token_digest(timestamp)}

        case state.timestamps[key] do
          nil -> {{:ok, timestamp}, put_in(state.timestamps[key], timestamp)}
          ^timestamp -> {{:ok, timestamp}, state}
          _different -> {conflict(:content_differs), state}
        end
      else
        {:error, error} -> {{:error, error}, state}
      end
    end)
  end

  @impl EhSurveys.Store
  def list_timestamps(id, opts) do
    read(opts, fn state ->
      with {:ok, _rows} <- stored_submission(state, id) do
        {:ok, timestamps_of(state, id)}
      end
    end)
  end

  defp timestamps_of(state, id) do
    state.timestamps
    |> Enum.filter(fn {{submission_id, _token}, _timestamp} -> submission_id == id end)
    |> Enum.sort_by(fn {{_id, token}, timestamp} -> {timestamp.stamped_at, token} end)
    |> Enum.map(fn {_key, timestamp} -> timestamp end)
  end

  defp storable(timestamp) do
    case EhSurveys.Timestamp.validate(timestamp) do
      [] -> :ok
      errors -> validation(errors)
    end
  end

  # The two things a store is the only party able to check: that the record is
  # at the level a token asserts evidence for, and that the digest the token
  # claims is the digest the record has. Whether the token's own imprint is
  # that digest is `EhSurveys.Tsa`'s, and a store cannot parse a token.
  defp stampable(rows, timestamp) do
    with {:ok, digest} <- record_digest(rows) do
      cond do
        rows.assurance != :timestamped ->
          validation(
            assurance:
              {"record is %{level}; a timestamp asserts evidence only %{needed} claims",
               [level: rows.assurance, needed: :timestamped]}
          )

        digest != timestamp.digest ->
          validation(digest: {"is not the digest of the record it names", []})

        true ->
          :ok
      end
    end
  end

  defp record_digest(rows) do
    case Store.Submission.to_seal(rows) do
      {:ok, %{digest: nil}} -> validation(digest: {"record has no digest to stamp", []})
      {:ok, seal} -> {:ok, seal.digest}
      {:error, errors} -> validation(errors)
    end
  end

  # --- sweeps ----------------------------------------------------------------

  @impl EhSurveys.Store
  def list_seals(after_id, limit, opts) do
    read(opts, fn state ->
      state.submissions
      |> Map.values()
      |> Enum.sort_by(& &1.id)
      |> Enum.filter(&(is_nil(after_id) or &1.id > after_id))
      |> Enum.take(limit)
      |> Store.Normalize.collect(fn rows ->
        case Store.Submission.to_seal(rows) do
          {:ok, seal} -> {:ok, [seal]}
          {:error, errors} -> {:error, errors}
        end
      end)
      |> rows()
    end)
  end

  @impl EhSurveys.Store
  def list_unstamped(after_id, limit, opts) do
    read(opts, fn state ->
      state.submissions
      |> Map.values()
      |> Enum.filter(&(&1.assurance == :timestamped))
      |> Enum.filter(&(timestamps_of(state, &1.id) == []))
      |> Enum.sort_by(& &1.id)
      |> Enum.filter(&(is_nil(after_id) or &1.id > after_id))
      |> Enum.take(limit)
      |> Store.Normalize.collect(fn rows ->
        case Store.Submission.to_candidate(rows) do
          {:ok, candidate} -> {:ok, [candidate]}
          {:error, errors} -> {:error, errors}
        end
      end)
      |> rows()
    end)
  end

  @impl EhSurveys.Store
  def list_references(kind, after_ref, limit, opts) do
    read(opts, fn state ->
      column = reference_column(kind)

      counted =
        Enum.reduce(count_of(state, :submissions, column), %{}, fn {ref, count}, acc ->
          Map.update(acc, ref, %{submissions: count, drafts: 0}, &%{&1 | submissions: count})
        end)

      counted =
        Enum.reduce(count_of(state, :drafts, column), counted, fn {ref, count}, acc ->
          Map.update(acc, ref, %{submissions: 0, drafts: count}, &%{&1 | drafts: count})
        end)

      references =
        counted
        |> Enum.sort_by(fn {ref, _counts} -> ref end)
        |> Enum.filter(fn {ref, _counts} -> is_nil(after_ref) or ref > after_ref end)
        |> Enum.take(limit)
        |> Enum.map(fn {ref, counts} ->
          %Reference{
            kind: kind,
            ref: ref,
            submissions: counts.submissions,
            drafts: counts.drafts
          }
        end)

      {:ok, references}
    end)
  end

  # `nil` is not a reference: an anonymous record carries no subject, and a
  # subject nobody supplied cannot fail to resolve.
  defp count_of(state, table, column) do
    state
    |> Map.fetch!(table)
    |> Map.values()
    |> Enum.map(&Map.get(&1, column))
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
  end

  defp reference_column(:subject), do: :subject_ref
  defp reference_column(:operator), do: :operator_ref
  defp reference_column(:device), do: :device_ref

  # --- reading answers back --------------------------------------------------

  # The reads of `M35` over maps in an `Agent`. Everything the PostgreSQL
  # adapter expresses as `WHERE`, `ORDER BY` and `GROUP BY` is written out here
  # in Elixir — which is the point of a second implementation: a filter both of
  # them answer the same way is the contract's, and one only PostgreSQL answers
  # is PostgreSQL's.
  #
  # It is deliberately naive. It maps and filters every stored record on every
  # call, because a store whose whole state is one map has nothing to optimise
  # and pretending otherwise would hide the difference that matters.

  @impl EhSurveys.Store
  def list_submissions(%Store.Filters{} = filters, opts) do
    read(opts, fn state ->
      state
      |> matching(filters)
      |> Enum.sort_by(&{DateTime.to_iso8601(&1.submitted_at), &1.id})
      |> Enum.filter(&after_submission?(&1, filters.after))
      |> Enum.take(filters.limit)
      |> Store.Normalize.collect(fn rows ->
        case Store.Submission.to_summary(rows) do
          {:ok, summary} -> {:ok, [summary]}
          {:error, errors} -> {:error, errors}
        end
      end)
      |> rows()
    end)
  end

  @impl EhSurveys.Store
  def list_answers(%Store.Filters{} = filters, opts) do
    read(opts, fn state ->
      state
      |> matching(filters)
      |> Enum.flat_map(&answer_rows_of(&1, filters))
      |> Enum.sort_by(&{DateTime.to_iso8601(&1.submitted_at), &1.submission_id, &1.question_key})
      |> Enum.filter(&after_answer?(&1, filters.after))
      |> Enum.take(filters.limit)
      |> Store.Normalize.collect(fn rows ->
        case Store.Submission.to_answer(rows) do
          {:ok, answer} -> {:ok, [answer]}
          {:error, errors} -> {:error, errors}
        end
      end)
      |> rows()
    end)
  end

  @impl EhSurveys.Store
  def tally(%Store.Filters{} = filters, opts) do
    read(opts, fn state ->
      matched = matching(state, filters)

      {:ok,
       %{
         versions: tallied_versions(matched),
         outcomes: tallied_outcomes(matched, filters),
         selections: tallied_selections(matched, filters)
       }}
    end)
  end

  defp tallied_versions(matched) do
    matched
    |> Enum.frequencies_by(& &1.definition_version)
    |> Enum.map(fn {version, count} -> %{version: version, submissions: count} end)
  end

  defp tallied_outcomes(matched, filters) do
    matched
    |> Enum.flat_map(fn rows ->
      for step <- rows.path,
          reported?(filters, step.question_key),
          do: {step.question_key, step.outcome}
    end)
    |> Enum.frequencies()
    |> Enum.map(fn {{key, outcome}, count} ->
      %{question_key: key, outcome: outcome, count: count}
    end)
  end

  defp tallied_selections(matched, filters) do
    matched
    |> Enum.flat_map(fn rows ->
      for answer <- rows.answers,
          reported?(filters, answer.question_key),
          selection <- answer.selections,
          do: {answer.question_key, selection.option_value}
    end)
    |> Enum.frequencies()
    |> Enum.map(fn {{key, value}, count} ->
      %{question_key: key, option_value: value, count: count}
    end)
  end

  # Every record the filters select, with the successor's id attached: `M35`'s
  # `superseded_by` is a fact about another row, so it is resolved here rather
  # than left for each read to find again.
  defp matching(state, %Store.Filters{} = filters) do
    successors =
      Map.new(state.submissions, fn {id, rows} -> {rows.supersedes_id, id} end)
      |> Map.delete(nil)

    state.submissions
    |> Map.values()
    |> Enum.map(&Map.put(&1, :superseded_by, Map.get(successors, &1.id)))
    |> Enum.filter(&selected?(&1, filters))
  end

  defp selected?(rows, %Store.Filters{} = filters) do
    rows.definition_slug == filters.slug and
      (filters.include == :superseded or is_nil(rows.superseded_by)) and
      (is_nil(filters.version) or rows.definition_version == filters.version) and
      (is_nil(filters.state) or rows.state == filters.state) and
      from?(rows, filters.submitted_from) and until?(rows, filters.submitted_until) and
      is?(filters.subject_ref, rows.subject_ref) and scoped?(rows, filters.scope) and
      Enum.all?(filters.answers, &answered?(rows, &1))
  end

  defp from?(_rows, nil), do: true
  defp from?(rows, at), do: DateTime.compare(rows.submitted_at, at) != :lt

  defp until?(_rows, nil), do: true
  defp until?(rows, at), do: DateTime.compare(rows.submitted_at, at) == :lt

  defp is?(nil, _stored), do: true
  defp is?({:is, wanted}, stored), do: stored == wanted

  defp scoped?(_rows, :any), do: true
  defp scoped?(rows, {:is, wanted}), do: rows.scope == wanted

  # A condition matches a record when it matches that record's answer to the
  # key — and a record with no answer row for the key matches nothing, which is
  # what `NULL` does to a comparison in SQL. `EhSurveys.Store.Filters.matches?/3`
  # is the shared rule, so the two adapters cannot drift apart on it.
  defp answered?(rows, condition) do
    case Enum.find(rows.answers, &(&1.question_key == condition.key)) do
      nil -> false
      answer -> Store.Filters.matches?(condition, answer.question_type, answer.value)
    end
  end

  defp reported?(%Store.Filters{keys: nil}, _key), do: true
  defp reported?(%Store.Filters{keys: keys}, key), do: key in keys

  defp answer_rows_of(rows, filters) do
    for answer <- rows.answers, reported?(filters, answer.question_key) do
      %{
        submission_id: rows.id,
        definition_slug: rows.definition_slug,
        definition_version: rows.definition_version,
        state: rows.state,
        question_key: answer.question_key,
        question_type: answer.question_type,
        value: answer.value,
        submitted_at: rows.submitted_at,
        superseded_by: rows.superseded_by
      }
    end
  end

  defp after_submission?(_rows, nil), do: true

  defp after_submission?(rows, cursor) do
    {DateTime.to_iso8601(rows.submitted_at), rows.id} >
      {DateTime.to_iso8601(cursor.submitted_at), cursor.id}
  end

  defp after_answer?(_row, nil), do: true

  defp after_answer?(row, cursor) do
    {DateTime.to_iso8601(row.submitted_at), row.submission_id, row.question_key} >
      {DateTime.to_iso8601(cursor.submitted_at), cursor.id, Map.get(cursor, :question_key, "")}
  end

  # --- drafts ----------------------------------------------------------------

  @impl EhSurveys.DraftStore
  def insert_draft(draft, opts) do
    with {:ok, row} <- draft_rows(draft, opts) do
      write(opts, fn state ->
        with :ok <- identified(row),
             {:ok, definition} <- draft_definition(state, row, opts) do
          if Map.has_key?(state.drafts, row.id) do
            {conflict(:content_differs), state}
          else
            row = %{row | lock_version: 1}
            {read_draft(row, definition, opts), put_in(state.drafts[row.id], row)}
          end
        else
          {:error, error} -> {{:error, error}, state}
        end
      end)
    end
  end

  @impl EhSurveys.DraftStore
  def fetch_draft(id, opts) do
    read(opts, fn state ->
      with {:ok, row} <- stored_draft(state, id),
           {:ok, definition} <- draft_definition(state, row, opts) do
        read_draft(row, definition, opts)
      end
    end)
  end

  @impl EhSurveys.DraftStore
  def update_draft(draft, opts) do
    with {:ok, row} <- draft_rows(draft, opts) do
      write(opts, fn state ->
        with :ok <- identified(row),
             :ok <- versioned(row),
             {:ok, stored} <- stored_draft(state, row.id),
             {:ok, definition} <- draft_definition(state, row, opts) do
          if stored.lock_version == row.lock_version do
            row = %{row | lock_version: row.lock_version + 1}
            {read_draft(row, definition, opts), put_in(state.drafts[row.id], row)}
          else
            {conflict(:stale), state}
          end
        else
          {:error, error} -> {{:error, error}, state}
        end
      end)
    end
  end

  @impl EhSurveys.DraftStore
  def delete_draft(id, opts) do
    write(opts, fn state ->
      if Map.has_key?(state.drafts, id) do
        {:ok, %{state | drafts: Map.delete(state.drafts, id)}}
      else
        {{:error, :not_found}, state}
      end
    end)
  end

  @impl EhSurveys.DraftStore
  def delete_expired_drafts(%DateTime{} = at, opts) do
    write(opts, fn state ->
      {expired, live} =
        Map.split_with(state.drafts, fn {_id, row} ->
          DateTime.compare(row.expires_at, at) != :gt
        end)

      {{:ok, map_size(expired)}, %{state | drafts: live}}
    end)
  end

  defp identified(%{id: id}) when is_binary(id) and id != "", do: :ok

  defp identified(_row) do
    {:error, {:validation, [id: {"is absent, and a stored draft is identified", []}]}}
  end

  defp versioned(%{lock_version: version}) when is_integer(version) and version > 0, do: :ok

  defp versioned(_row) do
    {:error,
     {:validation,
      [
        lock_version:
          {"is absent, so this draft has never been stored and cannot be an update of one", []}
      ]}}
  end

  defp draft_definition(state, row, opts) do
    case state.definitions[{row.definition_slug, row.definition_version}] do
      nil -> {:error, :not_found}
      %{status: :draft} -> conflict(:unpublished_definition)
      rows -> read_definition(rows, opts)
    end
  end

  defp stored_draft(state, id) do
    case state.drafts[id] do
      nil -> {:error, :not_found}
      row -> {:ok, row}
    end
  end

  defp draft_rows(draft, opts) do
    rows(Store.Draft.to_row(draft, opts))
  end

  defp read_draft(row, definition, opts) do
    case Store.Draft.from_row(row, definition, opts) do
      {:ok, draft} -> {:ok, draft}
      {:error, errors} -> {:error, {:validation, errors}}
    end
  end

  # --- invitations -----------------------------------------------------------

  @impl EhSurveys.InvitationStore
  def put_invitation(%Invitation{} = invitation, opts) do
    case Invitation.errors(invitation) do
      [] ->
        write(opts, fn state ->
          if Map.has_key?(state.invitations, invitation.id) do
            {conflict(:content_differs), state}
          else
            {{:ok, invitation}, put_in(state.invitations[invitation.id], invitation)}
          end
        end)

      errors ->
        validation(errors)
    end
  end

  @impl EhSurveys.InvitationStore
  def fetch_invitation(id, opts) do
    read(opts, fn state ->
      case state.invitations[id] do
        nil -> {:error, :not_found}
        invitation -> {:ok, invitation}
      end
    end)
  end

  @impl EhSurveys.InvitationStore
  def redeem_invitation(token, %DateTime{} = now, opts) when is_binary(token) do
    hash = Invitation.token_hash(token)

    write(opts, fn state ->
      case Enum.find(state.invitations, fn {_id, stored} -> stored.token_hash == hash end) do
        nil ->
          {{:error, :not_found}, state}

        {id, invitation} ->
          case Invitation.redeem(invitation, now) do
            {:ok, grant, spent} ->
              {{:ok, grant, spent}, put_in(state.invitations[id], spent)}

            {:error, reason} when is_atom(reason) ->
              {conflict(reason), state}

            {:error, errors} ->
              {validation(errors), state}
          end
      end
    end)
  end

  @impl EhSurveys.InvitationStore
  def revoke_invitation(id, %DateTime{} = at, opts) do
    write(opts, fn state ->
      case state.invitations[id] do
        nil ->
          {{:error, :not_found}, state}

        invitation ->
          revoked = Invitation.revoke(invitation, at)
          {{:ok, revoked}, put_in(state.invitations[id], revoked)}
      end
    end)
  end

  @impl EhSurveys.InvitationStore
  def delete_expired_invitations(%DateTime{} = at, opts) do
    write(opts, fn state ->
      {expired, live} =
        Map.split_with(state.invitations, fn {_id, invitation} ->
          DateTime.compare(invitation.expires_at, at) != :gt
        end)

      {{:ok, map_size(expired)}, %{state | invitations: live}}
    end)
  end

  # --- the agent -------------------------------------------------------------

  defp write(opts, fun), do: Agent.get_and_update(table!(opts), fun, 30_000)
  defp read(opts, fun), do: Agent.get(table!(opts), fun, 30_000)

  defp table!(opts), do: Keyword.fetch!(opts, :table)

  defp rows({:ok, rows}), do: {:ok, rows}
  defp rows({:error, errors}), do: {:error, {:validation, errors}}

  defp conflict(reason), do: {:error, {:conflict, reason}}
  defp validation(errors), do: {:error, {:validation, errors}}
end
