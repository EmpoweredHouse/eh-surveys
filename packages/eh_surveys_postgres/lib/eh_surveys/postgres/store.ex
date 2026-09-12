defmodule EhSurveys.Postgres.Store do
  @moduledoc """
  `EhSurveys.Store` and `EhSurveys.DraftStore` over the tables
  `EhSurveys.Migration` installs.

  The host supplies the Repo and the schema; this module starts nothing, owns
  no pool and reads no application environment. Every call takes them:

      opts = [repo: MyApp.Repo, prefix: "public", loaders: [MyApp.Types]]

      EhSurveys.Postgres.Store.put_definition(definition, opts)

  ## What the database is doing, and what this module is doing

  M16 put the immutability rules in the schema: a published definition's
  content and a sealed record's rows reject every mutation, a child cannot be
  reassigned to another parent, a submission must finalize in the transaction
  that created it, and a sealed one must carry bytes and a digest by then.
  Those are triggers and constraints, and they hold against a writer that is
  not this module.

  What this module adds is the part SQL cannot express: the graph analysis at
  publication, the canonical bytes, the digest, and the reconstruction that
  proves the rows still describe the record. `EhSurveys.Store.Definition` and
  `EhSurveys.Store.Submission` do the mapping, shared with every other store,
  so nothing about the normalisation is specific to PostgreSQL.

  ## Serialisation, and why it is explicit

  ADR 0012 requires publication to hold the definition's own lock while it
  analyses the draft. Locking the row is not enough on its own: a definition
  that does not exist yet cannot be locked, so two concurrent first writes
  would race to `INSERT`. Every definition write therefore takes a transaction
  advisory lock keyed by schema, slug and version — the same mechanism the
  migration uses — and every record write takes one keyed by its id, with a
  correction taking its predecessor's too, in a fixed order so two corrections
  cannot deadlock.

  Drafts need none of that: `update_draft/2` is a conditional `UPDATE` on the
  version token, which is one statement and therefore already atomic. That is
  the whole of the optimistic concurrency, and it is why a stale write cannot
  overwrite a newer fill.

  ## Every write is read back

  `EhSurveys.Store` says a write returns what the next read returns, and this
  adapter satisfies it literally: it reads the rows back inside the same
  transaction and rebuilds the struct from them. For a sealed record that read
  re-encodes the projection and compares it to the stored bytes, so a value the
  column could not carry exactly is refused at the write rather than discovered
  by whoever reads it next.
  """

  @behaviour EhSurveys.DraftStore
  @behaviour EhSurveys.InvitationStore
  @behaviour EhSurveys.Store

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.Invitation
  alias EhSurveys.Orphans.Reference
  alias EhSurveys.Outcome
  alias EhSurveys.Postgres.Json
  alias EhSurveys.Store
  alias EhSurveys.Submission
  alias EhSurveys.Timestamp

  @definition_columns ~w(slug version status kind assurance signature_required
    subject_required validity_days retention_years entry_key published_at published_by
    checksum)

  @submission_columns ~w(id definition_id definition_slug definition_version assurance
    state subject_ref operator_ref device_ref scope channel identity_method signer_role
    submitted_at received_at supersedes_id superseded_reason signed_payload
    canon_version flow_version dedup_key)

  @draft_columns ~w(id definition_id subject_ref operator_ref device_ref scope
    state lock_version started_at updated_at expires_at)

  @tombstone_columns ~w(submission_id definition_slug definition_version assurance digest
    submitted_at received_at erased_at ground)

  @timestamp_columns ~w(submission_id token_digest digest token anchors certificates
    gen_time stamped_at)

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
      with {:ok, ctx} <- context(opts),
           {:ok, rows} <- rows(Store.Definition.to_rows(definition, opts)) do
        transaction(ctx, fn ->
          :ok = lock_definition(ctx, rows.slug, rows.version)

          case current(ctx, rows.slug, rows.version) do
            %{status: "published"} -> rollback({:conflict, :published_definition})
            %{id: id} -> replace_definition(ctx, id, rows)
            nil -> create_definition(ctx, rows)
          end

          read_definition!(ctx, rows.slug, rows.version)
        end)
      end
    end
  end

  @impl EhSurveys.Store
  def fetch_definition(slug, version, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn -> read_definition!(ctx, slug, version) end)
    end
  end

  @impl EhSurveys.Store
  def fetch_published_definition(slug, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        case latest_published(ctx, slug) do
          nil -> rollback(:not_found)
          version -> read_definition!(ctx, slug, version)
        end
      end)
    end
  end

  @impl EhSurveys.Store
  def publish_definition(slug, version, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        :ok = lock_definition(ctx, slug, version)

        case current(ctx, slug, version) do
          nil -> rollback(:not_found)
          %{status: "published"} -> rollback({:conflict, :published_definition})
          _draft -> freeze(ctx, slug, version, opts)
        end
      end)
    end
  end

  @impl EhSurveys.Store
  def delete_definition(slug, version, opts) do
    with {:ok, ctx} <- context(opts),
         {:ok, :deleted} <-
           transaction(ctx, fn ->
             :ok = lock_definition(ctx, slug, version)

             case current(ctx, slug, version) do
               nil -> rollback(:not_found)
               %{status: "published"} -> rollback({:conflict, :published_definition})
               %{id: id} -> delete_definition_row(ctx, id)
             end
           end) do
      :ok
    end
  end

  defp freeze(ctx, slug, version, opts) do
    draft = read_definition!(ctx, slug, version)
    previous = previous_published(ctx, slug)

    case Definition.publish(draft, publish_opts(opts, previous)) do
      {:ok, published, warnings} ->
        rows = rows!(Store.Definition.to_rows(published, opts))

        _updated =
          query!(
            ctx,
            "UPDATE #{table(ctx, "definitions")} SET status = 'published', published_at = $3,
              published_by = $4, checksum = $5 WHERE slug = $1 AND version = $2",
            [slug, version, rows.published_at, rows.published_by, rows.checksum]
          )

        {:published, read_definition!(ctx, slug, version), warnings}

      {:error, errors} ->
        rollback({:validation, errors})
    end
  end

  defp publish_opts(opts, previous) do
    opts
    |> Keyword.take([:published_at, :published_by, :config])
    |> Keyword.put(:previous, previous)
  end

  defp previous_published(ctx, slug) do
    case latest_published(ctx, slug) do
      nil -> nil
      version -> read_definition!(ctx, slug, version)
    end
  end

  defp latest_published(ctx, slug) do
    case query!(
           ctx,
           "SELECT version FROM #{table(ctx, "definitions")}
             WHERE slug = $1 AND status = 'published' ORDER BY version DESC LIMIT 1",
           [slug]
         ).rows do
      [[version]] -> version
      [] -> nil
    end
  end

  defp current(ctx, slug, version) do
    case query!(
           ctx,
           "SELECT id, status FROM #{table(ctx, "definitions")}
             WHERE slug = $1 AND version = $2 FOR UPDATE",
           [slug, version]
         ).rows do
      [[id, status]] -> %{id: id, status: status}
      [] -> nil
    end
  end

  defp create_definition(ctx, rows) do
    columns = Enum.join(@definition_columns, ", ")
    slots = Enum.map_join(1..length(@definition_columns), ", ", &"$#{&1}")

    [[id]] =
      query!(
        ctx,
        "INSERT INTO #{table(ctx, "definitions")} (#{columns}) VALUES (#{slots}) RETURNING id",
        definition_values(rows)
      ).rows

    write_content(ctx, id, rows)
  end

  defp replace_definition(ctx, id, rows) do
    delete_content(ctx, id)

    sets =
      @definition_columns
      |> Enum.with_index(2)
      |> Enum.map_join(", ", fn {column, slot} -> "#{column} = $#{slot}" end)

    _updated =
      query!(
        ctx,
        "UPDATE #{table(ctx, "definitions")} SET #{sets} WHERE id = $1",
        [id | definition_values(rows)]
      )

    write_content(ctx, id, rows)
  end

  defp definition_values(rows) do
    [
      rows.slug,
      rows.version,
      Atom.to_string(rows.status),
      Atom.to_string(rows.kind),
      Atom.to_string(rows.assurance),
      Atom.to_string(rows.signature_required),
      subject_required(rows.subject_required),
      rows.validity_days,
      rows.retention_years,
      rows.entry_key,
      rows.published_at,
      rows.published_by,
      rows.checksum
    ]
  end

  # `EhSurveys.Store.Definition.t()` permits `nil` here, because the column is
  # nullable and absent means `:either`. `Atom.to_string/1` would write the
  # string "nil" and trip the column's own CHECK, so the absence is carried
  # through as SQL NULL and read back by `from_rows/2` as `:either`.
  defp subject_required(nil), do: nil
  defp subject_required(rule), do: Atom.to_string(rule)

  # Sections go in before questions and come out after them, because
  # `questions.section_position` is a foreign key into them. Both directions
  # run through the same statements as everything else, so the content trigger
  # sees an ordinary write of an unpublished definition rather than a special
  # case it would refuse.
  defp write_content(ctx, id, rows) do
    insert_many(
      ctx,
      "sections",
      ~w(definition_id position title description),
      Enum.map(rows.sections, fn section ->
        [id, section.position, section.title, section.description]
      end)
    )

    insert_many(
      ctx,
      "questions",
      ~w(definition_id key position section_position type label hint gate config options_present),
      Enum.map(rows.questions, fn question ->
        [
          id,
          question.key,
          question.position,
          question.section_position,
          question.type,
          question.label,
          question.hint,
          Atom.to_string(question.gate),
          {:jsonb, question.config},
          question.options_present
        ]
      end)
    )

    insert_many(
      ctx,
      "question_options",
      ~w(definition_id question_key kind position value label),
      for question <- rows.questions, option <- question.options do
        [
          id,
          question.key,
          Atom.to_string(option.kind),
          option.position,
          option.value,
          option.label
        ]
      end
    )

    insert_many(
      ctx,
      "flow_edges",
      ~w(definition_id from_key position to_key terminal guard),
      Enum.map(rows.edges, fn edge ->
        [id, edge.from_key, edge.position, edge.to_key, edge.terminal, {:jsonb, edge.guard}]
      end)
    )

    insert_many(
      ctx,
      "flow_edge_deps",
      ~w(definition_id from_key edge_position question_key),
      for edge <- rows.edges, dependency <- edge.dependencies do
        [id, edge.from_key, edge.position, dependency]
      end
    )
  end

  @spec delete_content(map(), integer()) :: :ok
  defp delete_content(ctx, id) do
    Enum.each(~w(flow_edge_deps flow_edges question_options questions sections), fn name ->
      _deleted = query!(ctx, "DELETE FROM #{table(ctx, name)} WHERE definition_id = $1", [id])
    end)
  end

  defp delete_definition_row(ctx, id) do
    :ok = delete_content(ctx, id)
    _deleted = query!(ctx, "DELETE FROM #{table(ctx, "definitions")} WHERE id = $1", [id])
    :deleted
  end

  defp read_definition!(ctx, slug, version) do
    row =
      case query!(
             ctx,
             "SELECT #{Enum.join(@definition_columns, ", ")}, id
               FROM #{table(ctx, "definitions")} WHERE slug = $1 AND version = $2",
             [slug, version]
           ).rows do
        [row] -> row
        [] -> rollback(:not_found)
      end

    {values, [id]} = Enum.split(row, length(@definition_columns))
    fields = Map.new(Enum.zip(@definition_columns, values))

    rows =
      %{
        slug: fields["slug"],
        version: fields["version"],
        status: fields["status"],
        kind: fields["kind"],
        assurance: fields["assurance"],
        signature_required: fields["signature_required"],
        subject_required: fields["subject_required"],
        validity_days: fields["validity_days"],
        retention_years: fields["retention_years"],
        entry_key: fields["entry_key"],
        published_at: fields["published_at"],
        published_by: fields["published_by"],
        checksum: fields["checksum"],
        sections: read_sections(ctx, id),
        questions: read_questions(ctx, id),
        edges: read_edges(ctx, id)
      }

    case Store.Definition.from_rows(rows, ctx.opts) do
      {:ok, definition} -> definition
      {:error, errors} -> rollback({:validation, errors})
    end
  end

  defp read_sections(ctx, id) do
    query!(
      ctx,
      "SELECT position, title, description FROM #{table(ctx, "sections")}
        WHERE definition_id = $1 ORDER BY position",
      [id]
    ).rows
    |> Enum.map(fn [position, title, description] ->
      %{position: position, title: title, description: description}
    end)
  end

  defp read_questions(ctx, id) do
    options =
      query!(
        ctx,
        "SELECT question_key, kind, position, value, label FROM #{table(ctx, "question_options")}
          WHERE definition_id = $1 ORDER BY question_key, kind, position",
        [id]
      ).rows
      |> Enum.group_by(&hd/1, fn [_key, kind, position, value, label] ->
        %{kind: kind(kind), position: position, value: value, label: label}
      end)

    query!(
      ctx,
      "SELECT key, position, section_position, type, label, hint, gate, config::text,
          options_present
        FROM #{table(ctx, "questions")} WHERE definition_id = $1 ORDER BY position",
      [id]
    ).rows
    |> Enum.map(fn [
                     key,
                     position,
                     section_position,
                     type,
                     label,
                     hint,
                     gate,
                     config,
                     options_present
                   ] ->
      %{
        key: key,
        position: position,
        section_position: section_position,
        type: type,
        label: label,
        hint: hint,
        gate: gate,
        config: decode!(config, :config),
        options_present: options_present,
        options: Map.get(options, key, [])
      }
    end)
  end

  defp read_edges(ctx, id) do
    dependencies =
      query!(
        ctx,
        "SELECT from_key, edge_position, question_key FROM #{table(ctx, "flow_edge_deps")}
          WHERE definition_id = $1 ORDER BY question_key",
        [id]
      ).rows
      |> Enum.group_by(fn [from_key, position, _key] -> {from_key, position} end, &List.last/1)

    query!(
      ctx,
      "SELECT from_key, position, to_key, terminal, guard::text FROM #{table(ctx, "flow_edges")}
        WHERE definition_id = $1 ORDER BY from_key, position",
      [id]
    ).rows
    |> Enum.map(fn [from_key, position, to_key, terminal, guard] ->
      %{
        from_key: from_key,
        position: position,
        to_key: to_key,
        terminal: terminal,
        guard: decode!(guard, :guard),
        dependencies: Map.get(dependencies, {from_key, position}, [])
      }
    end)
  end

  # --- records ---------------------------------------------------------------

  @impl EhSurveys.Store
  def put_submission(submission, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        definition = pinned_definition!(ctx, submission)
        rows = rows!(Store.Submission.to_rows(submission, definition, opts))

        lock_submissions(ctx, [rows.id, rows.supersedes_id])

        case stored_rows(ctx, rows.id) do
          nil ->
            :ok = unerased!(ctx, rows)
            :ok = linkable!(ctx, rows)
            :ok = write_submission(ctx, definition_id!(ctx, rows), rows)
            read_submission!(ctx, rows.id)

          _stored ->
            same_record!(ctx, rows)
        end
      end)
    end
  end

  @impl EhSurveys.Store
  def fetch_submission(id, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn -> read_submission!(ctx, id) end)
    end
  end

  @impl EhSurveys.Store
  def fetch_successor(id, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        case query!(
               ctx,
               "SELECT id FROM #{table(ctx, "submissions")} WHERE supersedes_id = $1",
               [id]
             ).rows do
          [[successor]] -> read_submission!(ctx, successor)
          [] -> rollback(:not_found)
        end
      end)
    end
  end

  @impl EhSurveys.Store
  def withdraw_submission(id, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        lock_submissions(ctx, [id])
        record = read_submission!(ctx, id)

        if Submission.sealed?(record) do
          rollback({:conflict, :sealed_record})
        end

        case Submission.withdraw(record) do
          {:ok, _withdrawn} ->
            _updated =
              query!(
                ctx,
                "UPDATE #{table(ctx, "submissions")} SET state = 'withdrawn' WHERE id = $1",
                [id]
              )

            read_submission!(ctx, id)

          {:error, errors} ->
            rollback({:validation, errors})
        end
      end)
    end
  end

  # Sameness is decided over the rows the stored record produces, not over the
  # columns as they came out of the database: a column holds `"sealed"` where a
  # row holds `:sealed`, and comparing those would report every retry as a
  # different record. Going back through the record also means the comparison
  # is the same one every other store makes.
  #
  # The stored record is mapped through **its own** pinned definition, not the
  # incoming one. Reusing an id across two definitions is a conflict like any
  # other reuse; mapping the stored record through the incoming definition
  # would refuse it as a validation error instead, which tells a caller to stop
  # retrying something that is a genuine collision.
  defp same_record!(ctx, rows) do
    {record, _definition} = read_record!(ctx, rows.id)
    pinned = read_definition!(ctx, rows.definition_slug, rows.definition_version)

    if Submission.definition_slug(record) == rows.definition_slug and
         Submission.definition_version(record) == rows.definition_version and
         rows!(Store.Submission.to_rows(record, pinned, ctx.opts)) == rows do
      record
    else
      rollback({:conflict, :content_differs})
    end
  end

  defp pinned_definition!(ctx, submission) do
    slug = Submission.definition_slug(submission)
    version = Submission.definition_version(submission)

    case query!(
           ctx,
           "SELECT status FROM #{table(ctx, "definitions")}
             WHERE slug = $1 AND version = $2 FOR SHARE",
           [slug, version]
         ).rows do
      [["published"]] -> read_definition!(ctx, slug, version)
      [[_draft]] -> rollback({:conflict, :unpublished_definition})
      [] -> rollback(:not_found)
    end
  end

  defp definition_id!(ctx, rows) do
    [[id]] =
      query!(
        ctx,
        "SELECT id FROM #{table(ctx, "definitions")} WHERE slug = $1 AND version = $2",
        [rows.definition_slug, rows.definition_version]
      ).rows

    id
  end

  # Checked here as well as constrained by the unique index on `supersedes_id`,
  # because the two say different things: the index refuses the second writer of
  # a concurrent pair, and this refuses the second writer of a sequential one
  # with a reason that names the chain rather than the constraint.
  @spec linkable!(map(), map()) :: :ok
  # Checked while the id's own advisory lock is held, so it cannot be claimed
  # between this and the insert. The tombstone's primary key would refuse the
  # *second erasure* of a reused id with a constraint violation, which is not
  # one of the four outcomes and arrives long after the mistake — so the reuse
  # is refused instead, at the moment it is made.
  @spec unerased!(map(), map()) :: :ok
  defp unerased!(ctx, rows) do
    case query!(ctx, "SELECT 1 FROM #{table(ctx, "tombstones")} WHERE submission_id = $1", [
           rows.id
         ]).rows do
      [] -> :ok
      _tombstone -> rollback({:conflict, :erased})
    end
  end

  defp linkable!(_ctx, %{supersedes_id: nil}), do: :ok

  defp linkable!(ctx, rows) do
    predecessor =
      query!(ctx, "SELECT 1 FROM #{table(ctx, "submissions")} WHERE id = $1", [
        rows.supersedes_id
      ]).rows

    successor =
      query!(ctx, "SELECT 1 FROM #{table(ctx, "submissions")} WHERE supersedes_id = $1", [
        rows.supersedes_id
      ]).rows

    cond do
      predecessor == [] -> rollback({:conflict, :missing_predecessor})
      successor != [] -> rollback({:conflict, :already_superseded})
      true -> :ok
    end
  end

  @spec write_submission(map(), integer(), map()) :: :ok
  defp write_submission(ctx, definition_id, rows) do
    columns = Enum.join(@submission_columns, ", ")
    slots = Enum.map_join(1..length(@submission_columns), ", ", &"$#{&1}")

    _inserted =
      query!(
        ctx,
        "INSERT INTO #{table(ctx, "submissions")} (#{columns}) VALUES (#{slots})",
        [
          rows.id,
          definition_id,
          rows.definition_slug,
          rows.definition_version,
          Atom.to_string(rows.assurance),
          Atom.to_string(rows.state),
          rows.subject_ref,
          rows.operator_ref,
          rows.device_ref,
          rows.scope,
          rows.channel,
          rows.identity_method,
          rows.signer_role,
          rows.submitted_at,
          rows.received_at,
          rows.supersedes_id,
          rows.superseded_reason,
          rows.signed_payload,
          rows.canon_version,
          rows.flow_version,
          rows.dedup_key
        ]
      )

    :ok =
      insert_many(
        ctx,
        "submission_path",
        ~w(submission_id definition_id position question_key edge_position outcome),
        Enum.map(rows.path, fn step ->
          [
            rows.id,
            definition_id,
            step.position,
            step.question_key,
            step.edge_position,
            Atom.to_string(step.outcome)
          ]
        end)
      )

    insert_many(
      ctx,
      "answers",
      ~w(submission_id definition_id question_key question_type value),
      Enum.map(rows.answers, fn answer ->
        [
          rows.id,
          definition_id,
          answer.question_key,
          answer.question_type,
          {:jsonb, answer.value}
        ]
      end)
    )

    insert_many(
      ctx,
      "answer_selections",
      ~w(submission_id definition_id question_key position option_value),
      for answer <- rows.answers, selection <- answer.selections do
        [rows.id, definition_id, answer.question_key, selection.position, selection.option_value]
      end
    )

    insert_many(
      ctx,
      "submission_ink",
      ~w(submission_id definition_id question_key strokes w h),
      Enum.map(rows.ink, fn ink ->
        [rows.id, definition_id, ink.question_key, {:jsonb, ink.strokes}, ink.w, ink.h]
      end)
    )

    insert_many(
      ctx,
      "submission_hashes",
      ~w(submission_id algo digest computed_at),
      Enum.map(rows.hashes, fn hash ->
        [rows.id, hash.algo, hash.digest, hash.computed_at]
      end)
    )

    _finalized =
      query!(
        ctx,
        "UPDATE #{table(ctx, "submissions")} SET storage_state = 'finalized' WHERE id = $1",
        [rows.id]
      )

    :ok
  end

  defp stored_rows(ctx, id) do
    case query!(
           ctx,
           "SELECT #{Enum.join(@submission_columns -- ["definition_id"], ", ")}
             FROM #{table(ctx, "submissions")} WHERE id = $1",
           [id]
         ).rows do
      [] -> nil
      [row] -> submission_rows(ctx, id, row)
    end
  end

  defp submission_rows(ctx, id, row) do
    [
      _id,
      definition_slug,
      definition_version,
      assurance,
      state,
      subject_ref,
      operator_ref,
      device_ref,
      scope,
      channel,
      identity_method,
      signer_role,
      submitted_at,
      received_at,
      supersedes_id,
      superseded_reason,
      signed_payload,
      canon_version,
      flow_version,
      dedup_key
    ] = row

    %{
      id: id,
      definition_slug: definition_slug,
      definition_version: definition_version,
      assurance: assurance,
      state: state,
      subject_ref: subject_ref,
      operator_ref: operator_ref,
      device_ref: device_ref,
      scope: scope,
      channel: channel,
      identity_method: identity_method,
      signer_role: signer_role,
      submitted_at: submitted_at,
      received_at: received_at,
      supersedes_id: supersedes_id,
      superseded_reason: superseded_reason,
      signed_payload: signed_payload,
      canon_version: canon_version,
      flow_version: flow_version,
      dedup_key: dedup_key,
      path: read_path(ctx, id),
      answers: read_answers(ctx, id),
      ink: read_ink(ctx, id),
      hashes: read_hashes(ctx, id)
    }
  end

  defp read_path(ctx, id) do
    query!(
      ctx,
      "SELECT position, question_key, edge_position, outcome
        FROM #{table(ctx, "submission_path")} WHERE submission_id = $1 ORDER BY position",
      [id]
    ).rows
    |> Enum.map(fn [position, question_key, edge_position, outcome] ->
      %{
        position: position,
        question_key: question_key,
        edge_position: edge_position,
        outcome: outcome
      }
    end)
  end

  defp read_answers(ctx, id) do
    selections =
      query!(
        ctx,
        "SELECT question_key, position, option_value FROM #{table(ctx, "answer_selections")}
          WHERE submission_id = $1 ORDER BY question_key, position",
        [id]
      ).rows
      |> Enum.group_by(&hd/1, fn [_key, position, value] ->
        %{position: position, option_value: value}
      end)

    query!(
      ctx,
      "SELECT question_key, question_type, value::text FROM #{table(ctx, "answers")}
        WHERE submission_id = $1 ORDER BY question_key",
      [id]
    ).rows
    |> Enum.map(fn [question_key, question_type, value] ->
      %{
        question_key: question_key,
        question_type: question_type,
        value: decode!(value, question_key),
        selections: Map.get(selections, question_key, [])
      }
    end)
  end

  defp read_ink(ctx, id) do
    query!(
      ctx,
      "SELECT question_key, strokes::text, w, h FROM #{table(ctx, "submission_ink")}
        WHERE submission_id = $1 ORDER BY question_key",
      [id]
    ).rows
    |> Enum.map(fn [question_key, strokes, w, h] ->
      %{question_key: question_key, strokes: decode!(strokes, question_key), w: w, h: h}
    end)
  end

  defp read_hashes(ctx, id) do
    query!(
      ctx,
      "SELECT algo, digest, computed_at FROM #{table(ctx, "submission_hashes")}
        WHERE submission_id = $1 ORDER BY algo",
      [id]
    ).rows
    |> Enum.map(fn [algo, digest, computed_at] ->
      %{algo: algo, digest: digest, computed_at: computed_at}
    end)
  end

  defp read_submission!(ctx, id) do
    {record, _definition} = read_record!(ctx, id)
    record
  end

  defp read_record!(ctx, id) do
    case stored_rows(ctx, id) do
      nil ->
        rollback(:not_found)

      rows ->
        definition = read_definition!(ctx, rows.definition_slug, rows.definition_version)

        case Store.Submission.from_rows(rows, definition, ctx.opts) do
          {:ok, record} -> {record, definition}
          {:error, errors} -> rollback({:validation, errors})
        end
    end
  end

  # --- erasure ---------------------------------------------------------------

  # The triggers already refuse a `DELETE` of a finalized row above `:plain`,
  # so this could not delete a sealed record even if it tried. It refuses
  # first, and with the reason `EhSurveys.Store` documents rather than with a
  # constraint violation — `EhSurveys.Store.Erasure.check/3` is the same rule
  # the in-memory adapter applies, so the two cannot disagree about it.
  #
  # The children go before the parent, and the order among them is the one the
  # foreign keys require: a selection references an answer, and an answer
  # references a path step.
  @impl EhSurveys.Store
  def erase_submission(id, tombstone, opts) do
    with {:ok, ctx} <- context(opts),
         {:ok, row} <- rows(Store.Erasure.to_row(tombstone)) do
      transaction(ctx, fn ->
        lock_submissions(ctx, [id])
        {record, definition} = read_record!(ctx, id)

        case Store.Erasure.check(record, definition, tombstone) do
          :ok -> :ok
          {:error, refusal} -> rollback(refusal)
        end

        superseded!(ctx, id)
        delete_record(ctx, id)
        insert_tombstone(ctx, row)

        read_tombstone!(ctx, id)
      end)
    end
  end

  @impl EhSurveys.Store
  def fetch_tombstone(id, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn -> read_tombstone!(ctx, id) end)
    end
  end

  # A successor's `supersedes_id` is a foreign key, so the database would refuse
  # this with a constraint violation. It is checked here so the caller is told
  # which chain it is in the middle of, rather than being handed a constraint
  # name — the same reading `linkable!/2` takes of the same relationship.
  @spec superseded!(map(), String.t()) :: :ok
  defp superseded!(ctx, id) do
    case query!(ctx, "SELECT 1 FROM #{table(ctx, "submissions")} WHERE supersedes_id = $1", [id]).rows do
      [] -> :ok
      _successor -> rollback({:conflict, :already_superseded})
    end
  end

  @spec delete_record(map(), String.t()) :: :ok
  defp delete_record(ctx, id) do
    Enum.each(
      ~w(answer_selections answers submission_ink submission_hashes submission_path),
      fn name ->
        _deleted =
          query!(ctx, "DELETE FROM #{table(ctx, name)} WHERE submission_id = $1", [id])

        :ok
      end
    )

    _deleted = query!(ctx, "DELETE FROM #{table(ctx, "submissions")} WHERE id = $1", [id])

    :ok
  end

  @spec insert_tombstone(map(), map()) :: :ok
  defp insert_tombstone(ctx, row) do
    insert_many(ctx, "tombstones", @tombstone_columns, [
      [
        row.submission_id,
        row.definition_slug,
        row.definition_version,
        Atom.to_string(row.assurance),
        row.digest,
        row.submitted_at,
        row.received_at,
        row.erased_at,
        row.ground
      ]
    ])
  end

  defp read_tombstone!(ctx, id) do
    case query!(
           ctx,
           "SELECT #{Enum.join(@tombstone_columns, ", ")} FROM #{table(ctx, "tombstones")}
             WHERE submission_id = $1",
           [id]
         ).rows do
      [] ->
        rollback(:not_found)

      [row] ->
        case Store.Erasure.from_row(tombstone_row(row)) do
          {:ok, tombstone} -> tombstone
          {:error, errors} -> rollback({:validation, errors})
        end
    end
  end

  defp tombstone_row(row) do
    @tombstone_columns
    |> Enum.map(&String.to_existing_atom/1)
    |> Enum.zip(row)
    |> Map.new()
  end

  # --- timestamps ------------------------------------------------------------

  # An append beside the record and nothing else. The record's row is not read
  # for update, not touched and not locked *for* modification — the advisory
  # lock is taken so that two writers of the same token cannot both see no row
  # and both insert, and the trigger takes the record's own row lock so a
  # concurrent finalization cannot slip past the level check.
  @impl EhSurveys.Store
  def put_timestamp(timestamp, opts) do
    with {:ok, ctx} <- context(opts),
         :ok <- storable(timestamp),
         timestamp = Timestamp.stored(timestamp),
         {:ok, row} <- timestamp_row(timestamp) do
      transaction(ctx, fn ->
        lock_submissions(ctx, [timestamp.submission_id])
        stampable!(ctx, timestamp)

        # Compared against the *normalised* struct, because that is what the
        # columns will hand back: a caller who wrote a millisecond moment and
        # reads a microsecond one has two terms naming one instant, and calling
        # an idempotent retry a conflict would be the worst reading of the
        # difference. `EhSurveys.Timestamp.stored/1` is where the rule lives, so
        # the in-memory adapter answers the same.
        case read_timestamp(ctx, timestamp.submission_id, row.token_digest) do
          nil -> insert_timestamp(ctx, row)
          ^timestamp -> :ok
          _different -> rollback({:conflict, :content_differs})
        end

        read_timestamp!(ctx, timestamp.submission_id, row.token_digest)
      end)
    end
  end

  @impl EhSurveys.Store
  def list_timestamps(id, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        _record = stored_id!(ctx, id)

        ctx
        |> query!(
          "SELECT #{Enum.join(@timestamp_columns, ", ")}
             FROM #{table(ctx, "submission_timestamps")}
             WHERE submission_id = $1 ORDER BY stamped_at, token_digest",
          [id]
        )
        |> Map.fetch!(:rows)
        |> Enum.map(&timestamp!/1)
      end)
    end
  end

  # `NOT EXISTS` rather than a left join with a null test: the two plan the
  # same way here, and an anti-join written as a join stops being one the day
  # somebody adds a column from the outer table to the `SELECT` list.
  @impl EhSurveys.Store
  def list_unstamped(after_id, limit, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        rows =
          query!(
            ctx,
            "SELECT s.id, s.submitted_at FROM #{table(ctx, "submissions")} AS s
               WHERE s.assurance = 'timestamped' AND s.storage_state = 'finalized'
                 AND ($1::text IS NULL OR s.id > $1)
                 AND NOT EXISTS (
                   SELECT 1 FROM #{table(ctx, "submission_timestamps")} AS t
                     WHERE t.submission_id = s.id)
               ORDER BY s.id LIMIT $2",
            [after_id, limit]
          ).rows

        hashes = page_hashes(ctx, Enum.map(rows, &hd/1))

        Enum.map(rows, &candidate!(&1, hashes))
      end)
    end
  end

  @spec storable(Timestamp.t()) :: :ok | {:error, EhSurveys.Store.error()}
  defp storable(timestamp) do
    case Timestamp.validate(timestamp) do
      [] -> :ok
      errors -> validation(errors)
    end
  end

  # The two things a store is the only party able to check, and the reason both
  # are validation errors rather than conflicts: a record's level and its digest
  # never move, so no amount of retrying makes this write land. Whether the
  # token's own imprint *is* this digest is `EhSurveys.Tsa`'s question, asked
  # before the timestamp was built and again on every verification; a store
  # cannot parse a token and must not try.
  #
  # The trigger checks both again, because it holds against a writer that is
  # not this module. What it cannot do is answer in the four outcomes
  # `EhSurveys.Store` documents, which is why this is here as well.
  @spec stampable!(map(), Timestamp.t()) :: :ok
  defp stampable!(ctx, timestamp) do
    case query!(
           ctx,
           "SELECT s.assurance, h.algo || ':' || encode(h.digest, 'hex') = $2 AS binds
              FROM #{table(ctx, "submissions")} AS s
              LEFT JOIN #{table(ctx, "submission_hashes")} AS h ON h.submission_id = s.id
              WHERE s.id = $1",
           [timestamp.submission_id, timestamp.digest]
         ).rows do
      [] ->
        rollback(:not_found)

      rows ->
        levels = Enum.map(rows, &hd/1) |> Enum.uniq()

        cond do
          levels != ["timestamped"] ->
            rollback(
              {:validation,
               [
                 assurance:
                   {"record is %{level}; a timestamp asserts evidence only %{needed} claims",
                    [level: hd(levels), needed: :timestamped]}
               ]}
            )

          not Enum.any?(rows, &(Enum.at(&1, 1) == true)) ->
            rollback({:validation, [digest: {"is not the digest of the record it names", []}]})

          true ->
            :ok
        end
    end
  end

  @spec stored_id!(map(), String.t()) :: String.t()
  defp stored_id!(ctx, id) do
    case query!(ctx, "SELECT id FROM #{table(ctx, "submissions")} WHERE id = $1", [id]).rows do
      [[^id]] -> id
      [] -> rollback(:not_found)
    end
  end

  @spec timestamp_row(Timestamp.t()) :: {:ok, map()} | {:error, EhSurveys.Store.error()}
  defp timestamp_row(timestamp) do
    with {:ok, anchors} <- chain(:anchors, timestamp.anchors),
         {:ok, certificates} <- chain(:certificates, timestamp.certificates) do
      {:ok,
       %{
         submission_id: timestamp.submission_id,
         token_digest: Timestamp.token_digest(timestamp),
         digest: timestamp.digest,
         token: timestamp.token,
         anchors: anchors,
         certificates: certificates,
         gen_time: timestamp.gen_time,
         stamped_at: timestamp.stamped_at
       }}
    end
  end

  defp chain(field, certificates) do
    case Store.Chain.encode(certificates) do
      {:ok, bytes} -> {:ok, bytes}
      {:error, error} -> validation([{field, error}])
    end
  end

  @spec insert_timestamp(map(), map()) :: :ok
  defp insert_timestamp(ctx, row) do
    insert_many(ctx, "submission_timestamps", @timestamp_columns, [
      [
        row.submission_id,
        row.token_digest,
        row.digest,
        row.token,
        row.anchors,
        row.certificates,
        row.gen_time,
        row.stamped_at
      ]
    ])
  end

  @spec read_timestamp(map(), String.t(), String.t()) :: Timestamp.t() | nil
  defp read_timestamp(ctx, id, token_digest) do
    case query!(
           ctx,
           "SELECT #{Enum.join(@timestamp_columns, ", ")}
              FROM #{table(ctx, "submission_timestamps")}
              WHERE submission_id = $1 AND token_digest = $2",
           [id, token_digest]
         ).rows do
      [] -> nil
      [row] -> timestamp!(row)
    end
  end

  @spec read_timestamp!(map(), String.t(), String.t()) :: Timestamp.t()
  defp read_timestamp!(ctx, id, token_digest) do
    case read_timestamp(ctx, id, token_digest) do
      nil -> rollback(:not_found)
      timestamp -> timestamp
    end
  end

  defp timestamp!([
         submission_id,
         token_digest,
         digest,
         token,
         anchors,
         certificates,
         gen_time,
         stamped_at
       ]) do
    with {:ok, anchors} <- decode_chain(:anchors, anchors),
         {:ok, certificates} <- decode_chain(:certificates, certificates),
         {:ok, timestamp} <-
           Timestamp.new(
             submission_id: submission_id,
             digest: digest,
             token: token,
             anchors: anchors,
             certificates: certificates,
             gen_time: gen_time,
             stamped_at: stamped_at
           ) do
      # The stored identity and the one derived from the bytes are compared
      # rather than assumed equal: they are two answers to "which token is
      # this", and a row where they disagree is a row whose primary key does
      # not name its own contents.
      if Timestamp.token_digest(timestamp) == token_digest do
        timestamp
      else
        rollback(
          {:validation, [token: {"does not digest to the token_digest stored beside it", []}]}
        )
      end
    else
      {:error, errors} -> rollback({:validation, errors})
    end
  end

  defp decode_chain(field, bytes) do
    case Store.Chain.decode(bytes) do
      {:ok, certificates} -> {:ok, certificates}
      {:error, error} -> {:error, [{field, error}]}
    end
  end

  defp candidate!([id, submitted_at], hashes) do
    rows = %{id: id, submitted_at: submitted_at, hashes: Map.get(hashes, id, [])}

    case Store.Submission.to_candidate(rows) do
      {:ok, candidate} -> candidate
      {:error, errors} -> rollback({:validation, errors})
    end
  end

  # --- sweeps ----------------------------------------------------------------

  # Six columns and the hash rows, and nothing else: no answers, no path and no
  # ink. `EhSurveys.Verification.Seal` says why the bytes are among them.
  @impl EhSurveys.Store
  def list_seals(after_id, limit, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        rows =
          query!(
            ctx,
            "SELECT id, assurance, canon_version, flow_version, signed_payload
               FROM #{table(ctx, "submissions")}
               WHERE ($1::text IS NULL OR id > $1) ORDER BY id LIMIT $2",
            [after_id, limit]
          ).rows

        hashes = page_hashes(ctx, Enum.map(rows, &hd/1))

        Enum.map(rows, &seal!(&1, hashes))
      end)
    end
  end

  # One `SELECT` per kind over both tables, grouped so that a reference with
  # forty rows is one row here. A `nil` reference is not a reference and is
  # excluded, because a subject nobody supplied cannot fail to resolve.
  @impl EhSurveys.Store
  def list_references(kind, after_ref, limit, opts) do
    with {:ok, ctx} <- context(opts),
         {:ok, column} <- reference_column(kind) do
      transaction(ctx, fn ->
        ctx
        |> query!(
          "SELECT ref, sum(submissions)::bigint, sum(drafts)::bigint FROM (
               SELECT #{column} AS ref, 1 AS submissions, 0 AS drafts
                 FROM #{table(ctx, "submissions")} WHERE #{column} IS NOT NULL
             UNION ALL
               SELECT #{column} AS ref, 0 AS submissions, 1 AS drafts
                 FROM #{table(ctx, "drafts")} WHERE #{column} IS NOT NULL
             ) AS carried
             WHERE ($1::text IS NULL OR ref > $1)
             GROUP BY ref ORDER BY ref LIMIT $2",
          [after_ref, limit]
        )
        |> Map.fetch!(:rows)
        |> Enum.map(fn [ref, submissions, drafts] ->
          %Reference{kind: kind, ref: ref, submissions: submissions, drafts: drafts}
        end)
      end)
    end
  end

  defp seal!([id, assurance, canon_version, flow_version, signed_payload], hashes) do
    rows = %{
      id: id,
      assurance: assurance,
      canon_version: canon_version,
      flow_version: flow_version,
      signed_payload: signed_payload,
      hashes: Map.get(hashes, id, [])
    }

    case Store.Submission.to_seal(rows) do
      {:ok, seal} -> seal
      {:error, errors} -> rollback({:validation, errors})
    end
  end

  # One query for the whole page rather than one per record: a sweep over a
  # large table is the operation `EhSurveys.Verification` exists for, and a
  # round trip per record is the difference between a page and a page of
  # queries. `read_hashes/2` stays for the single-record read beside it.
  @spec page_hashes(map(), [String.t()]) :: %{optional(String.t()) => [map()]}
  defp page_hashes(_ctx, []), do: %{}

  defp page_hashes(ctx, ids) do
    ctx
    |> query!(
      "SELECT submission_id, algo, digest, computed_at FROM #{table(ctx, "submission_hashes")}
        WHERE submission_id = ANY($1) ORDER BY submission_id, algo",
      [ids]
    )
    |> Map.fetch!(:rows)
    |> Enum.group_by(&hd/1, fn [_id, algo, digest, computed_at] ->
      %{algo: algo, digest: digest, computed_at: computed_at}
    end)
  end

  # The column name reaches the query as an identifier, so it comes from this
  # list and never from the caller: `EhSurveys.References.kind?/1` says which
  # three exist, and anything else is refused before a statement is built.
  defp reference_column(:subject), do: {:ok, "subject_ref"}
  defp reference_column(:operator), do: {:ok, "operator_ref"}
  defp reference_column(:device), do: {:ok, "device_ref"}

  defp reference_column(other) do
    validation(
      kind:
        {"is %{given}, and a reference is one of %{kinds}",
         [given: inspect(other), kinds: inspect(EhSurveys.References.kinds())]}
    )
  end

  # --- reading answers back --------------------------------------------------

  # `M35`'s three reads. Everything about them is one `WHERE` — built once by
  # `selection/2` — so that a page, an answer page and a tally cannot disagree
  # about which records they are about, which is the failure ADR 0017 exists to
  # prevent and the reason `EhSurveys.Store.Filters` is one struct.
  #
  # Two things the SQL does deliberately:
  #
  #   * **the successor is read two different ways, and the difference is a
  #     measured one.** With `include: :superseded` it is a `LEFT JOIN` on
  #     `UNIQUE (supersedes_id)`: at most one row, so it cannot multiply a
  #     page, and it plans as a nested loop over the ordered index that stops
  #     at the limit. With the default `include: :current` it is a
  #     `NOT EXISTS` and the column is a literal `NULL`, because every row of
  #     that read has no successor by construction.
  #
  #     Writing the default as the same `LEFT JOIN` with `succ.id IS NULL`
  #     looks tidier and is much worse: selecting `succ.id` means the join's
  #     right side is needed, so PostgreSQL cannot turn it into an anti-join,
  #     and it sorts the whole slug before applying the limit. That was
  #     measured on four thousand records — a `Seq Scan` and a top-N sort of
  #     everything, against an index scan of one page — and it is the kind of
  #     defect that is invisible until the table is large.
  #   * **no `signed_payload` appears in any of them.** A page carries no
  #     canonical byte: the bytes are for proving and the rows are for reading
  #     (`canon-v1` §8.2, design §2.7).

  @impl EhSurveys.Store
  def list_submissions(%Store.Filters{} = filters, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        {where, params} = selection(ctx, filters)
        {keyset, params} = keyset(filters, params)
        {limit, params} = limit(filters, params)

        ctx
        |> query!(
          "SELECT s.id, s.definition_slug, s.definition_version, s.assurance, s.state::text,
                  s.channel, s.identity_method, s.signer_role, s.subject_ref, s.operator_ref,
                  s.device_ref, s.scope, s.submitted_at, s.received_at, s.canon_version,
                  s.flow_version, s.supersedes_id, s.superseded_reason, #{successor(filters)}
             FROM #{from(ctx, filters)}
            WHERE #{where}#{keyset}
            ORDER BY s.submitted_at, s.id
            LIMIT #{limit}",
          params
        )
        |> Map.fetch!(:rows)
        |> Enum.map(&summary!/1)
      end)
    end
  end

  @impl EhSurveys.Store
  def list_answers(%Store.Filters{} = filters, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        {where, params} = selection(ctx, filters)
        {reported, params} = reported(ctx, filters, params, "a")

        {keyset, params} = answer_keyset(filters, params)
        {limit, params} = limit(filters, params)

        ctx
        |> query!(
          "SELECT s.id, s.definition_slug, s.definition_version, s.state::text,
                  a.question_key, a.question_type, a.value::text, s.submitted_at,
                  #{successor(filters)}
             FROM #{from(ctx, filters)}
             JOIN #{table(ctx, "answers")} a ON a.submission_id = s.id
            WHERE #{where}#{reported}#{keyset}
            ORDER BY s.submitted_at, s.id, a.question_key
            LIMIT #{limit}",
          params
        )
        |> Map.fetch!(:rows)
        |> Enum.map(&answer!/1)
      end)
    end
  end

  @impl EhSurveys.Store
  def tally(%Store.Filters{} = filters, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        %{
          versions: counted_versions(ctx, filters),
          outcomes: counted_outcomes(ctx, filters),
          selections: counted_selections(ctx, filters)
        }
      end)
    end
  end

  defp counted_versions(ctx, filters) do
    {where, params} = selection(ctx, filters)

    ctx
    |> query!(
      "SELECT s.definition_version, count(*)::bigint FROM #{from(ctx, filters)}
        WHERE #{where} GROUP BY s.definition_version",
      params
    )
    |> Map.fetch!(:rows)
    |> Enum.map(fn [version, count] -> %{version: version, submissions: count} end)
  end

  defp counted_outcomes(ctx, filters) do
    {where, params} = selection(ctx, filters)
    {reported, params} = reported(ctx, filters, params, "p")

    ctx
    |> query!(
      "SELECT p.question_key, p.outcome, count(*)::bigint
         FROM #{from(ctx, filters)}
         JOIN #{table(ctx, "submission_path")} p ON p.submission_id = s.id
        WHERE #{where}#{reported}
        GROUP BY p.question_key, p.outcome",
      params
    )
    |> Map.fetch!(:rows)
    |> Enum.map(fn [key, outcome, count] ->
      %{question_key: key, outcome: outcome!(outcome), count: count}
    end)
  end

  defp counted_selections(ctx, filters) do
    {where, params} = selection(ctx, filters)
    {reported, params} = reported(ctx, filters, params, "sel")

    ctx
    |> query!(
      "SELECT sel.question_key, sel.option_value, count(*)::bigint
         FROM #{from(ctx, filters)}
         JOIN #{table(ctx, "answer_selections")} sel ON sel.submission_id = s.id
        WHERE #{where}#{reported}
        GROUP BY sel.question_key, sel.option_value",
      params
    )
    |> Map.fetch!(:rows)
    |> Enum.map(fn [key, value, count] ->
      %{question_key: key, option_value: value, count: count}
    end)
  end

  # The chain read joins its successors; the default read has none to join, and
  # joining anyway is what costs the ordered index scan. See the section
  # comment above for the measurement.
  defp from(ctx, %Store.Filters{include: :superseded}) do
    "#{table(ctx, "submissions")} s
       LEFT JOIN #{table(ctx, "submissions")} succ ON succ.supersedes_id = s.id"
  end

  defp from(ctx, %Store.Filters{}), do: "#{table(ctx, "submissions")} s"

  # `NULL` rather than a column, and it is not a shortcut: a row of the default
  # read is the current record of its chain, so it has no successor and saying
  # so costs nothing to look up.
  defp successor(%Store.Filters{include: :superseded}), do: "succ.id"
  defp successor(%Store.Filters{}), do: "NULL::text"

  # The `WHERE` every read shares. Each term carries the SQL it needs and the
  # parameters it binds, and the index it binds them at is decided here rather
  # than counted by hand — a `$n` off by one is a filter reading another
  # filter's value, which is a wrong answer rather than an error.
  @spec selection(map(), Store.Filters.t()) :: {String.t(), list()}
  defp selection(ctx, %Store.Filters{} = filters) do
    filters
    |> terms(ctx)
    |> bind()
  end

  defp bind(terms) do
    {clauses, params} =
      Enum.reduce(terms, {[], []}, fn {build, values}, {clauses, params} ->
        {[build.(length(params) + 1) | clauses], params ++ values}
      end)

    {clauses |> Enum.reverse() |> Enum.join(" AND "), params}
  end

  defp terms(%Store.Filters{} = filters, ctx) do
    [{&"s.definition_slug = $#{&1}", [filters.slug]}] ++
      version_term(filters) ++
      moment_term(">=", filters.submitted_from) ++
      moment_term("<", filters.submitted_until) ++
      state_term(filters) ++
      reference_term(filters.subject_ref) ++
      scope_term(filters.scope) ++
      include_term(filters, ctx) ++
      Enum.map(filters.answers, &condition_term(&1, ctx))
  end

  defp version_term(%Store.Filters{version: nil}), do: []

  defp version_term(%Store.Filters{version: version}),
    do: [{&"s.definition_version = $#{&1}", [version]}]

  defp moment_term(_comparison, nil), do: []

  defp moment_term(comparison, %DateTime{} = at),
    do: [{&"s.submitted_at #{comparison} $#{&1}", [at]}]

  defp state_term(%Store.Filters{state: nil}), do: []

  defp state_term(%Store.Filters{state: state}),
    do: [{&"s.state = $#{&1}", [Atom.to_string(state)]}]

  defp reference_term(nil), do: []
  defp reference_term({:is, nil}), do: [{fn _next -> "s.subject_ref IS NULL" end, []}]
  defp reference_term({:is, ref}), do: [{&"s.subject_ref = $#{&1}", [ref]}]

  defp scope_term(:any), do: []
  defp scope_term({:is, nil}), do: [{fn _next -> "s.scope IS NULL" end, []}]
  defp scope_term({:is, bytes}), do: [{&"s.scope = $#{&1}", [bytes]}]

  # A record with a successor is superseded, and design §2.7 excludes it unless
  # the read asked for the chain. `NOT EXISTS` rather than a join whose right
  # side is null: it is a true anti-join, so PostgreSQL keeps the ordered index
  # scan and stops at the limit.
  defp include_term(%Store.Filters{include: :superseded}, _ctx), do: []

  defp include_term(%Store.Filters{}, ctx) do
    [
      {fn _next ->
         "NOT EXISTS (SELECT 1 FROM #{table(ctx, "submissions")} x
                       WHERE x.supersedes_id = s.id)"
       end, []}
    ]
  end

  # A condition selects **records**, so it is an `EXISTS` over that record's
  # answers rather than a join: joining would multiply a page by the number of
  # answers that matched, and two conditions would multiply it twice.
  #
  # The value is bound as text and cast in the statement, which is the same
  # discipline `placeholders/1` applies to `jsonb`: a float that reached
  # PostgreSQL in exponent notation, or a date that reached it as a timestamp,
  # would be compared against a column that never holds either.
  defp condition_term(condition, ctx) do
    {column, cast} = generated(condition.type)

    build = fn next ->
      "EXISTS (SELECT 1 FROM #{table(ctx, "answers")} c
                WHERE c.submission_id = s.id AND c.question_key = $#{next}
                  AND c.#{column} #{operator(condition.op)} $#{next + 1}#{cast})"
    end

    {build, [condition.key, literal(condition)]}
  end

  # `$n::text::numeric`, never `$n::numeric`: a bare cast makes PostgreSQL
  # infer the parameter's own type as `numeric`, and Postgrex then wants a
  # `Decimal` rather than the text this binds. It is the same reason every
  # `jsonb` parameter in this module goes through `::text::jsonb`.
  defp generated(:text), do: {"value_text", "::text"}
  defp generated(:number), do: {"value_number", "::text::numeric"}
  defp generated(:boolean), do: {"value_bool", "::text::boolean"}
  defp generated(:date), do: {"value_date", "::text::date"}

  defp operator(:eq), do: "="
  defp operator(:ne), do: "<>"
  defp operator(:lt), do: "<"
  defp operator(:lte), do: "<="
  defp operator(:gt), do: ">"
  defp operator(:gte), do: ">="

  defp literal(%{type: :text, value: value}), do: value
  defp literal(%{type: :boolean, value: value}), do: to_string(value)
  defp literal(%{type: :date, value: value}), do: Date.to_iso8601(value)
  defp literal(%{type: :number, value: value}), do: encode!(value, :answers)

  # Which question keys a read reports on, which is a filter over the joined
  # child rather than over the record — `EhSurveys.Store.Filters` says why the
  # two are different filters.
  defp reported(_ctx, %Store.Filters{keys: nil}, params, _alias), do: {"", params}

  defp reported(_ctx, %Store.Filters{keys: keys}, params, name) do
    {" AND #{name}.question_key = ANY($#{length(params) + 1})", params ++ [keys]}
  end

  # A row comparison, so that PostgreSQL can resume the ordered index scan at
  # the cursor rather than filter after sorting.
  defp keyset(%Store.Filters{after: nil}, params), do: {"", params}

  defp keyset(%Store.Filters{after: cursor}, params) do
    at = length(params) + 1

    {" AND (s.submitted_at, s.id) > ($#{at}, $#{at + 1})",
     params ++ [cursor.submitted_at, cursor.id]}
  end

  # An answer page's order spans two tables, so its cursor cannot be one row
  # comparison the submissions index can seek to: `(s.submitted_at, s.id,
  # a.question_key) > (…)` is a predicate over the join, and PostgreSQL answers
  # it by reading every answer and sorting.
  #
  # So the sargable half is stated as well. `(s.submitted_at, s.id) >= (…)` is
  # implied by the comparison beside it and adds no rows; what it adds is an
  # index range, which turns a scan of every answer into a scan of one page's
  # worth. Measured: a resumed answer page went from reading eight thousand
  # answer rows to reading a hundred.
  #
  # A cursor with no question key resumes at the start of that record's
  # answers, since every key begins with a lower-case letter and `''` sorts
  # below all of them.
  defp answer_keyset(%Store.Filters{after: nil}, params), do: {"", params}

  defp answer_keyset(%Store.Filters{after: cursor}, params) do
    at = length(params) + 1
    key = Map.get(cursor, :question_key, "")

    {" AND (s.submitted_at, s.id) >= ($#{at}, $#{at + 1})" <>
       " AND (s.submitted_at, s.id, a.question_key) > ($#{at + 2}, $#{at + 3}, $#{at + 4})",
     params ++ [cursor.submitted_at, cursor.id, cursor.submitted_at, cursor.id, key]}
  end

  # Bound rather than interpolated, and the difference is not paranoia about
  # this module: `list_submissions/2` is a public callback and
  # `EhSurveys.Store.Filters` is a public struct, so a host that assembles one
  # by hand — `%Filters{slug: slug, limit: params["limit"]}` — puts a request
  # value where the statement text goes. Every other value in these statements
  # is a parameter; this is the one that was not, and it costs nothing to be.
  defp limit(%Store.Filters{limit: limit}, params) do
    {"$#{length(params) + 1}", params ++ [limit]}
  end

  defp summary!(row) do
    [
      id,
      definition_slug,
      definition_version,
      assurance,
      state,
      channel,
      identity_method,
      signer_role,
      subject_ref,
      operator_ref,
      device_ref,
      scope,
      submitted_at,
      received_at,
      canon_version,
      flow_version,
      supersedes_id,
      superseded_reason,
      superseded_by
    ] = row

    rows = %{
      id: id,
      definition_slug: definition_slug,
      definition_version: definition_version,
      assurance: assurance,
      state: state,
      channel: channel,
      identity_method: identity_method,
      signer_role: signer_role,
      subject_ref: subject_ref,
      operator_ref: operator_ref,
      device_ref: device_ref,
      scope: scope,
      submitted_at: submitted_at,
      received_at: received_at,
      canon_version: canon_version,
      flow_version: flow_version,
      supersedes_id: supersedes_id,
      superseded_reason: superseded_reason,
      superseded_by: superseded_by
    }

    case Store.Submission.to_summary(rows) do
      {:ok, summary} -> summary
      {:error, errors} -> rollback({:validation, errors})
    end
  end

  defp answer!([id, slug, version, state, key, type, value, submitted_at, superseded_by]) do
    rows = %{
      submission_id: id,
      definition_slug: slug,
      definition_version: version,
      state: state,
      question_key: key,
      question_type: type,
      value: decode!(value, key),
      submitted_at: submitted_at,
      superseded_by: superseded_by
    }

    case Store.Submission.to_answer(rows) do
      {:ok, answer} -> answer
      {:error, errors} -> rollback({:validation, errors})
    end
  end

  # The column has a `CHECK` naming the four, so a value outside them is a row
  # somebody wrote by hand — a validation error, and not an exception out of a
  # count that was being displayed.
  defp outcome!(stored) do
    case Store.Normalize.member(stored, Outcome.outcomes(), :outcome) do
      {:ok, outcome} -> outcome
      {:error, errors} -> rollback({:validation, errors})
    end
  end

  # --- drafts ----------------------------------------------------------------

  @impl EhSurveys.DraftStore
  def insert_draft(%Draft{} = draft, opts) do
    with {:ok, ctx} <- context(opts),
         {:ok, row} <- rows(EhSurveys.Store.Draft.to_row(draft, opts)),
         :ok <- identified(row) do
      transaction(ctx, fn ->
        definition_id = draft_definition_id!(ctx, row)

        columns = Enum.join(@draft_columns, ", ")
        slots = Enum.map_join(1..length(@draft_columns), ", ", &draft_slot/1)

        query!(
          ctx,
          "INSERT INTO #{table(ctx, "drafts")} (#{columns}) VALUES (#{slots})
            ON CONFLICT (id) DO NOTHING",
          draft_values(row, definition_id, 1)
        )
        |> case do
          %{num_rows: 0} -> rollback({:conflict, :content_differs})
          _inserted -> read_draft!(ctx, row.id)
        end
      end)
    end
  end

  @impl EhSurveys.DraftStore
  def fetch_draft(id, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn -> read_draft!(ctx, id) end)
    end
  end

  @impl EhSurveys.DraftStore
  def update_draft(%Draft{} = draft, opts) do
    with {:ok, ctx} <- context(opts),
         {:ok, row} <- rows(EhSurveys.Store.Draft.to_row(draft, opts)),
         :ok <- identified(row),
         :ok <- versioned(row) do
      transaction(ctx, fn ->
        definition_id = draft_definition_id!(ctx, row)
        next = row.lock_version + 1

        sets =
          @draft_columns
          |> Enum.with_index(1)
          |> Enum.reject(fn {column, _slot} -> column == "id" end)
          |> Enum.map_join(", ", fn {column, slot} -> "#{column} = #{draft_slot(slot)}" end)

        # One statement, so the compare-and-set is atomic: the version token in
        # the WHERE clause is the whole of the optimistic concurrency.
        query!(
          ctx,
          "UPDATE #{table(ctx, "drafts")} SET #{sets}
            WHERE id = $1 AND lock_version = $#{length(@draft_columns) + 1}",
          draft_values(row, definition_id, next) ++ [row.lock_version]
        )
        |> case do
          %{num_rows: 1} -> read_draft!(ctx, row.id)
          %{num_rows: 0} -> rollback(stale_or_absent(ctx, row.id))
        end
      end)
    end
  end

  @impl EhSurveys.DraftStore
  def delete_draft(id, opts) do
    with {:ok, ctx} <- context(opts),
         {:ok, :deleted} <-
           transaction(ctx, fn ->
             case query!(ctx, "DELETE FROM #{table(ctx, "drafts")} WHERE id = $1", [id]) do
               %{num_rows: 0} -> rollback(:not_found)
               _deleted -> :deleted
             end
           end) do
      :ok
    end
  end

  @impl EhSurveys.DraftStore
  def delete_expired_drafts(%DateTime{} = at, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        query!(ctx, "DELETE FROM #{table(ctx, "drafts")} WHERE expires_at <= $1", [at]).num_rows
      end)
    end
  end

  # `::text::jsonb`, not `::jsonb`: with a bare cast PostgreSQL infers the
  # parameter's type as `jsonb`, and the driver then encodes the string this
  # module built as a JSON *string* rather than passing it through. Casting
  # from text says what is actually being sent.
  defp draft_slot(slot) do
    if Enum.at(@draft_columns, slot - 1) == "state",
      do: "$#{slot}::text::jsonb",
      else: "$#{slot}"
  end

  defp draft_values(row, definition_id, lock_version) do
    [
      row.id,
      definition_id,
      row.subject_ref,
      row.operator_ref,
      row.device_ref,
      row.scope,
      encode!(row.state, :state),
      lock_version,
      row.started_at,
      row.updated_at,
      row.expires_at
    ]
  end

  defp stale_or_absent(ctx, id) do
    case query!(ctx, "SELECT 1 FROM #{table(ctx, "drafts")} WHERE id = $1", [id]).rows do
      [] -> :not_found
      _present -> {:conflict, :stale}
    end
  end

  defp draft_definition_id!(ctx, row) do
    case query!(
           ctx,
           "SELECT id, status FROM #{table(ctx, "definitions")}
             WHERE slug = $1 AND version = $2 FOR SHARE",
           [row.definition_slug, row.definition_version]
         ).rows do
      [[id, "published"]] -> id
      [[_id, _draft]] -> rollback({:conflict, :unpublished_definition})
      [] -> rollback(:not_found)
    end
  end

  defp read_draft!(ctx, id) do
    columns = @draft_columns -- ["definition_id"]

    row =
      case query!(
             ctx,
             "SELECT d.slug, d.version, #{Enum.map_join(columns, ", ", &"f.#{state_cast(&1)}")}
               FROM #{table(ctx, "drafts")} f
               JOIN #{table(ctx, "definitions")} d ON d.id = f.definition_id
               WHERE f.id = $1",
             [id]
           ).rows do
        [row] -> row
        [] -> rollback(:not_found)
      end

    [
      slug,
      version,
      ^id,
      subject_ref,
      operator_ref,
      device_ref,
      scope,
      state,
      lock_version,
      started_at,
      updated_at,
      expires_at
    ] = row

    definition = read_definition!(ctx, slug, version)

    stored = %{
      id: id,
      definition_slug: slug,
      definition_version: version,
      subject_ref: subject_ref,
      operator_ref: operator_ref,
      device_ref: device_ref,
      scope: scope,
      state: decode!(state, :state),
      lock_version: lock_version,
      started_at: started_at,
      updated_at: updated_at,
      expires_at: expires_at
    }

    case EhSurveys.Store.Draft.from_row(stored, definition, ctx.opts) do
      {:ok, draft} -> draft
      {:error, errors} -> rollback({:validation, errors})
    end
  end

  defp state_cast("state"), do: "state::text"
  defp state_cast(column), do: column

  defp identified(%{id: id}) when is_binary(id) and id != "", do: :ok

  defp identified(_row) do
    validation(id: {"is absent, and a stored draft is identified by whatever stores it", []})
  end

  defp versioned(%{lock_version: version}) when is_integer(version) and version > 0, do: :ok

  defp versioned(_row) do
    validation(
      lock_version:
        {"is absent, so this draft has never been stored and cannot be an update of one", []}
    )
  end

  # --- invitations -----------------------------------------------------------

  @invitation_columns ~w(id definition_slug definition_version token_hash subject_ref
    operator_ref identity_method scope one_per one_per_key max_uses uses_remaining
    created_at expires_at revoked_at)

  @impl EhSurveys.InvitationStore
  def put_invitation(%Invitation{} = invitation, opts) do
    with {:ok, ctx} <- context(opts),
         {:ok, values} <- invitation_values(invitation) do
      transaction(ctx, fn ->
        columns = Enum.join(@invitation_columns, ", ")
        slots = Enum.map_join(1..length(@invitation_columns), ", ", &"$#{&1}")

        ctx
        |> query!(
          "INSERT INTO #{table(ctx, "invitations")} (#{columns}) VALUES (#{slots})
            ON CONFLICT DO NOTHING",
          values
        )
        |> case do
          %{num_rows: 0} -> rollback({:conflict, :content_differs})
          _inserted -> read_invitation!(ctx, invitation.id)
        end
      end)
    end
  end

  @impl EhSurveys.InvitationStore
  def fetch_invitation(id, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn -> read_invitation!(ctx, id) end)
    end
  end

  # One statement. The conditions that make an invitation good are in the
  # `WHERE` clause rather than in a check before it, because two holders
  # presenting the same one-use token at the same moment both pass a check and
  # only one can win an `UPDATE`.
  @impl EhSurveys.InvitationStore
  def redeem_invitation(token, %DateTime{} = now, opts) when is_binary(token) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        hash = Invitation.token_hash(token)

        ctx
        |> query!(
          "UPDATE #{table(ctx, "invitations")} SET uses_remaining = uses_remaining - 1
            WHERE token_hash = $1 AND uses_remaining > 0 AND expires_at > $2
              AND revoked_at IS NULL
            RETURNING id",
          [hash, now]
        )
        |> case do
          %{rows: [[id]]} -> spent!(ctx, id)
          %{num_rows: 0} -> rollback(unredeemable(ctx, hash, now))
        end
      end)
    end
  end

  @impl EhSurveys.InvitationStore
  def revoke_invitation(id, %DateTime{} = at, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        ctx
        |> query!(
          "UPDATE #{table(ctx, "invitations")} SET revoked_at = $2
            WHERE id = $1 AND revoked_at IS NULL",
          [id, at]
        )
        |> case do
          %{num_rows: 1} -> read_invitation!(ctx, id)
          # Either it is already revoked — in which case the first moment is
          # the fact and this call is somebody clicking twice — or there is no
          # such invitation, which the read distinguishes.
          %{num_rows: 0} -> read_invitation!(ctx, id)
        end
      end)
    end
  end

  @impl EhSurveys.InvitationStore
  def delete_expired_invitations(%DateTime{} = at, opts) do
    with {:ok, ctx} <- context(opts) do
      transaction(ctx, fn ->
        query!(ctx, "DELETE FROM #{table(ctx, "invitations")} WHERE expires_at <= $1", [at]).num_rows
      end)
    end
  end

  # The row is read again rather than reconstructed from what was updated, so
  # that a redemption returns what the next read returns like every other write.
  defp spent!(ctx, id) do
    invitation = read_invitation!(ctx, id)

    case Invitation.grant(invitation) do
      {:ok, grant} -> {:redeemed, grant, invitation}
      {:error, errors} -> rollback({:validation, errors})
    end
  end

  # The decrement said no; a second read says which of the three reasons it was.
  # It is a read rather than a guess because "expired" and "already used" are
  # different things to tell somebody holding a link.
  defp unredeemable(ctx, hash, now) do
    case query!(
           ctx,
           "SELECT revoked_at, expires_at, uses_remaining FROM #{table(ctx, "invitations")}
             WHERE token_hash = $1",
           [hash]
         ).rows do
      [] ->
        :not_found

      [[revoked_at, expires_at, uses_remaining]] ->
        cond do
          not is_nil(revoked_at) -> {:conflict, :revoked}
          DateTime.compare(now, expires_at) != :lt -> {:conflict, :expired}
          uses_remaining < 1 -> {:conflict, :exhausted}
          true -> unexplained()
        end
    end
  end

  # The decrement matched nothing and the row says it should have. Reporting
  # one of the three would be asserting something the row contradicts — a
  # holder told their link is used up while it has a use left goes to support
  # rather than back to the link — so this says what actually happened.
  defp unexplained do
    {:validation,
     [
       token: {"names an invitation whose stored state does not explain the refusal", []}
     ]}
  end

  defp invitation_values(%Invitation{} = invitation) do
    case Invitation.errors(invitation) do
      [] ->
        {one_per, one_per_key} = one_per(invitation.one_per)

        with {:ok, scope} <- rows(EhSurveys.Store.Scope.encode(invitation.scope)) do
          {:ok,
           [
             invitation.id,
             invitation.definition_slug,
             invitation.definition_version,
             invitation.token_hash,
             invitation.subject_ref,
             invitation.operator_ref,
             invitation.identity_method,
             scope,
             one_per,
             one_per_key,
             invitation.max_uses,
             invitation.uses_remaining,
             invitation.created_at,
             invitation.expires_at,
             invitation.revoked_at
           ]}
        end

      errors ->
        {:error, {:validation, errors}}
    end
  end

  defp one_per(:none), do: {"none", nil}
  defp one_per(:subject), do: {"subject", nil}
  defp one_per({:key, digest}), do: {"key", digest}

  defp read_invitation!(ctx, id) do
    row =
      case query!(
             ctx,
             "SELECT #{Enum.join(@invitation_columns, ", ")}
               FROM #{table(ctx, "invitations")} WHERE id = $1",
             [id]
           ).rows do
        [row] -> row
        [] -> rollback(:not_found)
      end

    [
      ^id,
      definition_slug,
      definition_version,
      token_hash,
      subject_ref,
      operator_ref,
      identity_method,
      scope,
      one_per,
      one_per_key,
      max_uses,
      uses_remaining,
      created_at,
      expires_at,
      revoked_at
    ] = row

    invitation = %Invitation{
      id: id,
      definition_slug: definition_slug,
      definition_version: definition_version,
      token_hash: token_hash,
      subject_ref: subject_ref,
      operator_ref: operator_ref,
      identity_method: identity_method,
      scope: decoded_scope!(scope),
      one_per: stored_one_per(one_per, one_per_key),
      max_uses: max_uses,
      uses_remaining: uses_remaining,
      created_at: created_at,
      expires_at: expires_at,
      revoked_at: revoked_at
    }

    case Invitation.errors(invitation) do
      [] -> invitation
      errors -> rollback({:validation, errors})
    end
  end

  defp stored_one_per("none", _key), do: :none
  defp stored_one_per("subject", _key), do: :subject
  defp stored_one_per("key", key), do: {:key, key}

  defp decoded_scope!(encoded) do
    case EhSurveys.Store.Scope.decode(encoded) do
      {:ok, scope} -> scope
      {:error, error} -> rollback({:validation, [{:scope, error}]})
    end
  end

  # --- the plumbing ----------------------------------------------------------

  defp context(opts) do
    repo = Keyword.get(opts, :repo)
    prefix = Keyword.get(opts, :prefix, "public")

    cond do
      not (is_atom(repo) and not is_nil(repo)) ->
        validation(repo: {"must be the host's Ecto repository module", []})

      not (is_binary(prefix) and byte_size(prefix) in 1..63 and
               Regex.match?(~r/\A[a-z_][a-z0-9_]*\z/, prefix)) ->
        validation(prefix: {"must be a PostgreSQL schema identifier", []})

      true ->
        {:ok, %{repo: repo, prefix: prefix, opts: opts}}
    end
  end

  # Every operation runs in one transaction, and a refusal is a rollback — so a
  # write that gets as far as inserting rows and then finds a reason to refuse
  # leaves nothing behind. `canon-v1` §10.3 asks for exactly that of a record
  # and its bytes; applying it to every operation costs nothing and means there
  # is no partial anything.
  defp transaction(ctx, fun) do
    wrapped = fn ->
      try do
        fun.()
      catch
        {:eh_surveys_refused, reason} -> ctx.repo.rollback(reason)
      end
    end

    case ctx.repo.transaction(wrapped) do
      {:ok, {:published, definition, warnings}} -> {:ok, definition, warnings}
      {:ok, {:redeemed, grant, invitation}} -> {:ok, grant, invitation}
      {:ok, value} -> {:ok, value}
      {:error, reason} -> {:error, reason}
    end
  end

  # A refusal is thrown rather than returned, so that a helper several calls
  # deep — a row that will not decode, a constraint that fired — does not have
  # to be threaded back through every caller as an error tuple. It is caught
  # at the transaction boundary and turned into the Repo's own rollback, so
  # nothing written before it survives.
  @spec rollback(term()) :: no_return()
  defp rollback(reason), do: throw({:eh_surveys_refused, reason})

  @spec lock_definition(map(), String.t(), pos_integer()) :: :ok
  defp lock_definition(ctx, slug, version) do
    advisory(ctx, "definition:#{slug}:#{version}")
  end

  # Sorted, so two writers taking two locks take them in the same order and
  # cannot each hold the one the other is waiting for.
  defp lock_submissions(ctx, ids) do
    ids
    |> Enum.reject(&is_nil/1)
    |> Enum.sort()
    |> Enum.each(&advisory(ctx, "submission:#{&1}"))
  end

  @spec advisory(map(), String.t()) :: :ok
  defp advisory(ctx, key) do
    _locked =
      query!(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
        "eh_surveys:#{ctx.prefix}:#{key}"
      ])

    :ok
  end

  @spec insert_many(map(), String.t(), [String.t()], [list()]) :: :ok
  defp insert_many(_ctx, _table, _columns, []), do: :ok

  defp insert_many(ctx, name, columns, rows) do
    {groups, params} = placeholders(rows)

    _inserted =
      query!(
        ctx,
        "INSERT INTO #{table(ctx, name)} (#{Enum.join(columns, ", ")}) VALUES #{groups}",
        params
      )

    :ok
  end

  # See `draft_slot/1` for why every jsonb parameter is cast from text.
  defp placeholders(rows) do
    {groups, params, _next} =
      Enum.reduce(rows, {[], [], 1}, fn row, {groups, params, next} ->
        {slots, params, next} =
          Enum.reduce(row, {[], params, next}, fn value, {slots, params, next} ->
            case value do
              {:jsonb, term} ->
                {["$#{next}::text::jsonb" | slots], [encode!(term, :jsonb) | params], next + 1}

              value ->
                {["$#{next}" | slots], [value | params], next + 1}
            end
          end)

        {["(#{Enum.join(Enum.reverse(slots), ", ")})" | groups], params, next}
      end)

    {Enum.join(Enum.reverse(groups), ", "), Enum.reverse(params)}
  end

  defp encode!(nil, _field), do: nil

  defp encode!(term, field) do
    case Json.encode(term) do
      {:ok, text} -> text
      {:error, error} -> rollback({:validation, [{field, error}]})
    end
  end

  defp decode!(text, field) do
    case Json.decode(text) do
      {:ok, term} -> term
      {:error, error} -> rollback({:validation, [{field, error}]})
    end
  end

  @spec table(map(), String.t()) :: String.t()
  defp table(ctx, name), do: ~s("#{ctx.prefix}".eh_surveys_#{name})

  @spec query!(map(), String.t(), list()) :: Postgrex.Result.t()
  defp query!(ctx, sql, params) do
    case Ecto.Adapters.SQL.query(ctx.repo, sql, params) do
      {:ok, result} -> result
      {:error, error} -> rollback(translate(error))
    end
  end

  # The constraints are the final authority, so their violations are translated
  # rather than hidden: a concurrent pair of corrections is refused by the
  # unique index on `supersedes_id` after both passed the explicit check.
  # Anything else is re-raised, because a check constraint this module tripped
  # is a defect in this module and not something a caller can act on.
  defp translate(%Postgrex.Error{postgres: %{code: :unique_violation} = detail} = error) do
    constraint = to_string(Map.get(detail, :constraint, ""))

    cond do
      String.contains?(constraint, "supersedes_id") -> {:conflict, :already_superseded}
      String.contains?(constraint, "submissions_pkey") -> {:conflict, :content_differs}
      String.contains?(constraint, "one_per") -> {:conflict, :already_answered}
      String.contains?(constraint, "definitions_slug_version") -> {:conflict, :content_differs}
      String.contains?(constraint, "invitations_pkey") -> {:conflict, :content_differs}
      String.contains?(constraint, "invitations_token_hash") -> {:conflict, :content_differs}
      true -> raise error
    end
  end

  # A text value carrying a byte PostgreSQL will not put in a `text` column —
  # a NUL, in practice — is data rather than a defect: the core accepts any
  # non-empty binary as a label, and the column does not. So it is a validation
  # error, and the transaction it happened in has already rolled back, so
  # nothing partial was written.
  defp translate(%Postgrex.Error{postgres: %{code: :character_not_in_repertoire}}) do
    {:validation,
     [
       text:
         {"carries a byte a PostgreSQL text column cannot hold; a NUL is the " <>
            "usual cause", []}
     ]}
  end

  defp translate(error), do: raise(error)

  defp rows({:ok, rows}), do: {:ok, rows}
  defp rows({:error, errors}), do: {:error, {:validation, errors}}

  defp rows!({:ok, rows}), do: rows
  defp rows!({:error, errors}), do: rollback({:validation, errors})

  defp validation(errors), do: {:error, {:validation, errors}}

  defp kind("choice"), do: :choice
  defp kind("row"), do: :row
end
