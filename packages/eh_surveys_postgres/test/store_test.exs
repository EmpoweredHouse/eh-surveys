defmodule EhSurveys.Postgres.StoreTest do
  @moduledoc """
  What the shared conformance suite cannot ask: the things that are true of
  this adapter because it is PostgreSQL.

  Malformed rows written with direct SQL, a transaction that fails part-way
  through, two writers racing for a publication lock, a schema prefix holding
  two independent copies of one slug, a value the `jsonb` column would
  normalise if nobody stopped it, and the non-owner role the application is
  meant to run as.
  """
  use ExUnit.Case, async: false

  alias EhSurveys.Definition
  alias EhSurveys.Postgres.Store
  alias EhSurveys.Postgres.TestRepo, as: Repo
  alias EhSurveys.Postgres.TestSchema
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Submission

  @moduletag :capture_log

  setup do
    prefix = TestSchema.setup(&on_exit/1)

    %{prefix: prefix, opts: [repo: Repo, prefix: prefix, loaders: Fixtures.loaders()]}
  end

  defp sql(query, params \\ []), do: Ecto.Adapters.SQL.query!(Repo, query, params)
  defp table(prefix, name), do: ~s("#{prefix}".eh_surveys_#{name})

  defp published!(context, opts) do
    definition = Fixtures.definition(opts)
    {:ok, _stored} = Store.put_definition(definition, context.opts)

    {:ok, published, _warnings} =
      Store.publish_definition(definition.slug, definition.version, context.opts)

    published
  end

  describe "the options" do
    test "must name a repository and a schema identifier" do
      assert {:error, {:validation, [repo: _]}} = Store.fetch_definition("a", 1, [])
      assert {:error, {:validation, [repo: _]}} = Store.fetch_definition("a", 1, repo: "MyRepo")

      for prefix <- ["", "Public", "public; drop table x", String.duplicate("a", 64), :public] do
        assert {:error, {:validation, [prefix: _]}} =
                 Store.fetch_definition("a", 1, repo: Repo, prefix: prefix)
      end
    end

    test "default to the public schema, which is where a host with one puts them" do
      # `public` in this test database has no library tables, so the failure is
      # the one that proves the default was used rather than a validation error.
      assert_raise Postgrex.Error, fn -> Store.fetch_definition("a", 1, repo: Repo) end
    end
  end

  describe "a number in the answers column" do
    test "comes back as the same number, exponent or not", context do
      definition = unbounded_number(context)

      # `1.0e10` is the case the codec exists for: written as `1.0e10`, a jsonb
      # number comes back as `10000000000` — an integer, which `canon-v1` §3.2
      # encodes differently from the §3.3 decimal the record was sealed with.
      for value <- [1.0e10, 1.5e10, 1.0e-5, 0.1, 37.5, 2.0, 100_000.0, 9.0e11, 120, -3] do
        record = number_record(definition, value, "number-#{:erlang.phash2(value)}")

        assert {:ok, stored} = Store.put_submission(record, context.opts),
               "#{inspect(value)} was refused"

        assert Submission.answers(stored)["amount"] === value,
               "#{inspect(value)} came back as #{inspect(Submission.answers(stored)["amount"])}"

        assert Submission.verify(stored) == :ok
      end
    end

    test "keeps the generated numeric projection queryable", context do
      definition = published!(context, slug: "projected")
      record = Fixtures.record(definition, id: "projected-1")
      {:ok, _stored} = Store.put_submission(record, context.opts)

      assert %{rows: [[value]]} =
               sql(
                 "SELECT value_number FROM #{table(context.prefix, "answers")}
                   WHERE submission_id = $1 AND question_key = 'age'",
                 ["projected-1"]
               )

      assert Decimal.eq?(value, Decimal.new("37.5"))
    end

    test "keeps the selection projection pointing at declared options", context do
      definition = published!(context, slug: "selections")

      {:ok, _stored} =
        Store.put_submission(Fixtures.record(definition, id: "sel-1"), context.opts)

      assert %{rows: rows} =
               sql(
                 "SELECT s.question_key, s.position, s.option_value, o.label
                   FROM #{table(context.prefix, "answer_selections")} s
                   JOIN #{table(context.prefix, "question_options")} o
                     ON o.definition_id = s.definition_id
                    AND o.question_key = s.question_key
                    AND o.kind = s.option_kind
                    AND o.value = s.option_value
                   WHERE s.submission_id = $1 AND s.question_key = 'symptoms'
                   ORDER BY s.position",
                 ["sel-1"]
               )

      assert rows == [["symptoms", 0, "cough", "Cough"], ["symptoms", 1, "fever", "Fever"]]
    end
  end

  describe "a row nobody should have written" do
    # A draft definition, because the tables refuse to let anybody edit a
    # published one — which is M16's guarantee and is asserted there. What is
    # being asked here is what the store does with a row it cannot read, not
    # whether such a row can be written to a frozen definition.
    test "an unknown field type is a validation error, not an exception", context do
      definition = Fixtures.definition(slug: "unknown_type")
      {:ok, _stored} = Store.put_definition(definition, context.opts)

      sql(
        "UPDATE #{table(context.prefix, "questions")} SET type = 'carrier_pigeon'
          WHERE key = 'agree' AND definition_id =
            (SELECT id FROM #{table(context.prefix, "definitions")} WHERE slug = $1)",
        [definition.slug]
      )

      assert {:error, {:validation, [{"agree", {message, _options}}]}} =
               Store.fetch_definition(definition.slug, 1, context.opts)

      assert message =~ "unknown field type"
    end

    test "subject_required survives the round trip, all three of it", context do
      for rule <- [:required, :forbidden, :either] do
        definition = Fixtures.definition(slug: "declares_#{rule}", subject_required: rule)
        {:ok, _stored} = Store.put_definition(definition, context.opts)

        assert {:ok, read} = Store.fetch_definition(definition.slug, 1, context.opts)
        assert read.subject_required == rule
      end
    end

    # The column is nullable and `NULL` means `:either` — the declaration a
    # definition written before version 6 carries. A store that has not
    # migrated reads the same as one whose author said nothing.
    test "a row written before the column reads back as :either", context do
      definition = Fixtures.definition(slug: "before_the_column")
      {:ok, _stored} = Store.put_definition(definition, context.opts)

      sql(
        "UPDATE #{table(context.prefix, "definitions")} SET subject_required = NULL
          WHERE slug = $1",
        [definition.slug]
      )

      assert {:ok, read} = Store.fetch_definition(definition.slug, 1, context.opts)
      assert read.subject_required == :either
    end

    # `EhSurveys.Store.Definition.t()` permits `nil` here, because the column is
    # nullable and absent means `:either`. Writing it with `Atom.to_string/1`
    # would put the string "nil" in the column and trip its own CHECK, so the
    # write would fail with a raw Postgrex error rather than storing an
    # absence.
    test "a definition carrying no rule at all is stored as an absence", context do
      definition = %{Fixtures.definition(slug: "carries_nil") | subject_required: nil}

      assert {:ok, _stored} = Store.put_definition(definition, context.opts)

      assert [[nil]] =
               sql(
                 "SELECT subject_required FROM #{table(context.prefix, "definitions")}
                   WHERE slug = $1",
                 ["carries_nil"]
               ).rows

      assert {:ok, read} = Store.fetch_definition("carries_nil", 1, context.opts)
      assert read.subject_required == :either
    end

    test "a classification this node does not know is a validation error", context do
      definition = Fixtures.definition(slug: "unknown_kind")
      {:ok, _stored} = Store.put_definition(definition, context.opts)

      sql(
        "UPDATE #{table(context.prefix, "definitions")} SET kind = 'a_kind_nothing_declares'
          WHERE slug = $1",
        [definition.slug]
      )

      assert {:error, {:validation, [kind: {message, _options}]}} =
               Store.fetch_definition(definition.slug, 1, context.opts)

      assert message =~ "does not know"
    end

    test "an answer missing from a plain record breaks the biconditional", context do
      definition = published!(context, slug: "incomplete", assurance: :plain)
      {:ok, _stored} = Store.put_submission(Fixtures.record(definition, id: "p-1"), context.opts)

      # A `:plain` record's rows are ordinary data, so the schema permits this;
      # `canon-v1` §6.4.2 does not, and the store is what says so.
      sql(
        "DELETE FROM #{table(context.prefix, "answers")}
          WHERE submission_id = $1 AND question_key = 'age'",
        ["p-1"]
      )

      assert {:error, {:validation, [{"age", {message, [member: :answers]}}]}} =
               Store.fetch_submission("p-1", context.opts)

      assert message =~ "absent from"
    end

    test "an answer edited behind the store's back no longer encodes to the bytes", context do
      definition = published!(context, slug: "tampered")
      {:ok, _stored} = Store.put_submission(Fixtures.record(definition, id: "t-1"), context.opts)

      # The triggers refuse this to every ordinary role; only the table's owner
      # can turn them off, which is exactly the trusted deployment capability
      # ADR 0012 says cannot be constrained by triggers. Turning them off here
      # is what makes the question askable: given a projection that has drifted
      # from the bytes — however it got that way, a restore from an inconsistent
      # backup being the realistic case — what does a read do?
      without_triggers(context.prefix, fn ->
        sql(
          "UPDATE #{table(context.prefix, "answers")} SET value = '38.5'::jsonb
            WHERE submission_id = $1 AND question_key = 'age'",
          ["t-1"]
        )
      end)

      assert {:error, {:validation, [signed_payload: {message, []}]}} =
               Store.fetch_submission("t-1", context.opts)

      assert message =~ "the projection"
    end

    test "a scope this version cannot read is a validation error", context do
      definition = published!(context, slug: "bad_scope")
      draft = Fixtures.draft(definition, id: "scope-1")
      {:ok, _stored} = Store.insert_draft(draft, context.opts)

      sql("UPDATE #{table(context.prefix, "drafts")} SET scope = $2 WHERE id = $1", [
        "scope-1",
        "ehs9-from-elsewhere"
      ])

      assert {:error, {:validation, [scope: {message, _options}]}} =
               Store.fetch_draft("scope-1", context.opts)

      assert message =~ "known tag"
    end

    test "a draft state shape this version does not read is a validation error", context do
      definition = published!(context, slug: "old_state")
      {:ok, _stored} = Store.insert_draft(Fixtures.draft(definition, id: "state-1"), context.opts)

      sql(
        "UPDATE #{table(context.prefix, "drafts")} SET state = '{\"v\": 99}'::jsonb WHERE id = $1",
        ["state-1"]
      )

      assert {:error, {:validation, [state: {message, _options}]}} =
               Store.fetch_draft("state-1", context.opts)

      assert message =~ "was written in shape"
    end
  end

  describe "a write that cannot finish" do
    test "leaves nothing behind, and says why", context do
      definition = Fixtures.definition(slug: "with_a_nul")

      broken = %{
        definition
        | questions:
            Enum.map(definition.questions, fn question ->
              if question.key == "agree",
                do: %{question | label: "Do you agree?\0"},
                else: question
            end)
      }

      assert {:error, {:validation, [text: {message, []}]}} =
               Store.put_definition(broken, context.opts)

      assert message =~ "NUL"

      # The definitions row was written before the questions insert failed.
      assert {:error, :not_found} = Store.fetch_definition("with_a_nul", 1, context.opts)
      assert %{rows: []} = sql("SELECT 1 FROM #{table(context.prefix, "definitions")}")
    end

    test "leaves no half-written record when a correction is refused", context do
      definition = published!(context, slug: "refused_chain")
      original = Fixtures.record(definition, id: "first")
      {:ok, _stored} = Store.put_submission(original, context.opts)

      {:ok, one} = correction(definition, original, "second", "the first correction")
      {:ok, _stored} = Store.put_submission(one, context.opts)

      {:ok, two} = correction(definition, original, "third", "a competing correction")

      assert {:error, {:conflict, :already_superseded}} =
               Store.put_submission(two, context.opts)

      assert %{rows: [[2]]} = sql("SELECT count(*) FROM #{table(context.prefix, "submissions")}")
      assert %{rows: []} = sql("SELECT 1 FROM #{table(context.prefix, "submission_path")}
        WHERE submission_id = 'third'")
    end

    test "a submission is finalized in the transaction that created it", context do
      definition = published!(context, slug: "finalized")
      {:ok, _stored} = Store.put_submission(Fixtures.record(definition, id: "f-1"), context.opts)

      assert %{rows: [["finalized"]]} =
               sql("SELECT storage_state FROM #{table(context.prefix, "submissions")}
                 WHERE id = 'f-1'")
    end
  end

  describe "two writers" do
    test "cannot both publish the same version", context do
      definition = Fixtures.definition(slug: "raced")
      {:ok, _stored} = Store.put_definition(definition, context.opts)

      results =
        [1, 2]
        |> Enum.map(fn _ ->
          Task.async(fn -> Store.publish_definition("raced", 1, context.opts) end)
        end)
        |> Task.await_many(20_000)

      assert Enum.count(results, &match?({:ok, _definition, _warnings}, &1)) == 1
      assert Enum.count(results, &(&1 == {:error, {:conflict, :published_definition}})) == 1
    end

    test "cannot both correct the same record", context do
      definition = published!(context, slug: "raced_chain")
      original = Fixtures.record(definition, id: "original")
      {:ok, _stored} = Store.put_submission(original, context.opts)

      {:ok, one} = correction(definition, original, "one", "the first")
      {:ok, two} = correction(definition, original, "two", "the second")

      results =
        [one, two]
        |> Enum.map(fn correction ->
          Task.async(fn -> Store.put_submission(correction, context.opts) end)
        end)
        |> Task.await_many(20_000)

      assert Enum.count(results, &match?({:ok, _record}, &1)) == 1
      assert Enum.count(results, &(&1 == {:error, {:conflict, :already_superseded}})) == 1
    end

    test "cannot both store a record under one id with different content", context do
      definition = published!(context, slug: "raced_id")

      records =
        for rating <- [1, 5] do
          draft = Fixtures.draft(definition, answers: %{"rating" => rating})
          Fixtures.record(definition, id: "one", draft: draft)
        end

      results =
        records
        |> Enum.map(fn record ->
          Task.async(fn -> Store.put_submission(record, context.opts) end)
        end)
        |> Task.await_many(20_000)

      assert Enum.count(results, &match?({:ok, _record}, &1)) == 1
      assert Enum.count(results, &(&1 == {:error, {:conflict, :content_differs}})) == 1
    end
  end

  describe "one response per person" do
    test "is a constraint, so two concurrent writers cannot both take the slot", context do
      definition = published!(context, slug: "raced_slot", assurance: :plain)
      grant = grant!(subject_ref: "u_1", one_per: :subject)

      records =
        for id <- ["first", "second"] do
          draft = Fixtures.draft(definition, id: "draft_#{id}", grant: grant)
          Fixtures.record(definition, id: id, draft: draft, grant: grant)
        end

      results =
        records
        |> Enum.map(fn record ->
          Task.async(fn -> Store.put_submission(record, context.opts) end)
        end)
        |> Task.await_many(20_000)

      assert Enum.count(results, &match?({:ok, _record}, &1)) == 1
      assert Enum.count(results, &(&1 == {:error, {:conflict, :already_answered}})) == 1
      assert %{rows: [[1]]} = sql("SELECT count(*) FROM #{table(context.prefix, "submissions")}")
    end

    test "is enforced by an index, not only by the store", context do
      definition = published!(context, slug: "indexed_slot", assurance: :plain)
      grant = grant!(subject_ref: "u_1", one_per: :subject)
      {:ok, _stored} = Store.put_submission(answered(definition, grant, "first"), context.opts)

      # Direct SQL, with no store in the way: the same slot on the same slug is
      # refused by the database whoever is writing.
      assert_raise Postgrex.Error, ~r/one_per/, fn ->
        sql("INSERT INTO #{table(context.prefix, "submissions")}
            (id, definition_id, definition_slug, definition_version, assurance, channel,
             identity_method, submitted_at, canon_version, flow_version, dedup_key)
           SELECT 'direct', id, slug, version, assurance, 'browser', 'session', now(),
             'canon-v1', 'flow-v1', 'u_1'
           FROM #{table(context.prefix, "definitions")} WHERE slug = 'indexed_slot'")
      end
    end

    test "leaves a record with no slot unconstrained, however many arrive", context do
      definition = published!(context, slug: "no_slot", assurance: :plain)
      grant = grant!(subject_ref: "u_1")

      for id <- ["a", "b", "c"] do
        assert {:ok, _record} =
                 Store.put_submission(answered(definition, grant, id), context.opts)
      end
    end
  end

  describe "invitations" do
    test "a redemption is one statement, so two holders cannot both spend it", context do
      {invitation, token} = minted!("inv_race")
      {:ok, _stored} = Store.put_invitation(invitation, context.opts)

      results =
        [1, 2, 3]
        |> Enum.map(fn _attempt ->
          Task.async(fn ->
            Store.redeem_invitation(token, DateTime.utc_now(), context.opts)
          end)
        end)
        |> Task.await_many(20_000)

      assert Enum.count(results, &match?({:ok, _grant, _invitation}, &1)) == 1
      assert Enum.count(results, &(&1 == {:error, {:conflict, :exhausted}})) == 2

      assert %{rows: [[0]]} =
               sql("SELECT uses_remaining FROM #{table(context.prefix, "invitations")}
                 WHERE id = 'inv_race'")
    end

    test "no raw token is stored, only its digest", context do
      {invitation, token} = minted!("inv_secret")
      {:ok, _stored} = Store.put_invitation(invitation, context.opts)

      assert %{rows: [[stored]]} =
               sql("SELECT token_hash FROM #{table(context.prefix, "invitations")}
                 WHERE id = 'inv_secret'")

      assert stored == EhSurveys.Invitation.token_hash(token)
      refute stored =~ token

      # And nothing anywhere in the row holds it.
      assert %{rows: [[row]]} =
               sql("SELECT row_to_json(i)::text FROM #{table(context.prefix, "invitations")} i
                 WHERE id = 'inv_secret'")

      refute row =~ token
    end

    test "a token whose invitation is not stored is not found", context do
      assert {:error, :not_found} =
               Store.redeem_invitation("not-a-real-token", DateTime.utc_now(), context.opts)
    end

    test "a row nobody should have written is a validation error", context do
      {invitation, _token} = minted!("inv_broken")
      {:ok, _stored} = Store.put_invitation(invitation, context.opts)

      sql(
        "UPDATE #{table(context.prefix, "invitations")} SET identity_method = 'x',
          subject_ref = NULL, one_per = 'none' WHERE id = $1",
        ["inv_broken"]
      )

      # The row is legal to the schema and the store reads it back happily; what
      # it must not do is raise on one that is not.
      assert {:ok, _invitation} = Store.fetch_invitation("inv_broken", context.opts)

      sql(
        "UPDATE #{table(context.prefix, "invitations")} SET token_hash = 'md5:00' WHERE id = $1",
        ["inv_broken"]
      )

      assert {:error, {:validation, [token_hash: _]}} =
               Store.fetch_invitation("inv_broken", context.opts)
    end

    test "the scope round-trips through the same envelope a fill uses", context do
      {invitation, _token} =
        minted!("inv_scoped", subject_ref: "u_1", scope: %{"tenant" => "acme", "site" => 3})

      {:ok, _stored} = Store.put_invitation(invitation, context.opts)
      assert {:ok, fetched} = Store.fetch_invitation("inv_scoped", context.opts)

      assert fetched.scope == %{"tenant" => "acme", "site" => 3}
      assert fetched.one_per == :none
    end

    test "one_per survives the two columns it is stored in", context do
      for {id, one_per, attrs} <- [
            {"inv_none", :none, []},
            {"inv_subject", :subject, [subject_ref: "u_1"]},
            {"inv_key", {:key, "sha256:household"}, []}
          ] do
        {invitation, _token} = minted!(id, [one_per: one_per] ++ attrs)
        {:ok, _stored} = Store.put_invitation(invitation, context.opts)

        assert {:ok, fetched} = Store.fetch_invitation(id, context.opts)
        assert fetched.one_per == one_per
      end
    end
  end

  describe "a stored timestamp" do
    # What the conformance suite cannot ask: what this adapter does with a row
    # only direct SQL could have written, and what the triggers refuse when the
    # store is not the writer.
    setup context do
      # `:timestamped` needs a client configured to publish at all
      # (`docs/design.md` §1.2), and `EhSurveys.Store.Conformance.Client` is
      # one. It is never called: what is under test is storing a token, and
      # obtaining one is `EhSurveys.Tsa`'s.
      opts =
        Keyword.put(
          context.opts,
          :config,
          EhSurveys.Config.resolve(timestamp_client: EhSurveys.Store.Conformance.Client)
        )

      published = published!(%{context | opts: opts}, slug: "stamped", assurance: :timestamped)
      record = Fixtures.record(published, id: "stamp-1")
      {:ok, stored} = Store.put_submission(record, context.opts)

      %{record: stored, timestamp: Fixtures.timestamp(stored)}
    end

    # A row the store would never write. The trigger still checks the level and
    # the digest, so those are supplied correctly and the defect is in a column
    # only a reader can catch.
    defp insert_timestamp(context, overrides) do
      timestamp = context.timestamp
      {:ok, anchors} = EhSurveys.Store.Chain.encode(timestamp.anchors)
      {:ok, certificates} = EhSurveys.Store.Chain.encode(timestamp.certificates)

      values = [
        timestamp.submission_id,
        Keyword.get(overrides, :token_digest, EhSurveys.Timestamp.token_digest(timestamp)),
        timestamp.digest,
        timestamp.token,
        Keyword.get(overrides, :anchors, anchors),
        Keyword.get(overrides, :certificates, certificates),
        timestamp.gen_time,
        timestamp.stamped_at
      ]

      sql(
        "INSERT INTO #{table(context.prefix, "submission_timestamps")}
           VALUES ($1, $2, $3, $4, $5, $6, $7, $8)",
        values
      )
    end

    test "round-trips its two chains through one bytea column each", context do
      chain = [<<0x30, 0x01, 0x01>>, :crypto.strong_rand_bytes(1200)]

      timestamp =
        Fixtures.timestamp(context.record, anchors: [<<0x30, 0x01, 0x00>>], certificates: chain)

      assert {:ok, written} = Store.put_timestamp(timestamp, context.opts)
      assert {:ok, [read]} = Store.list_timestamps("stamp-1", context.opts)

      assert written == read
      assert read.certificates == chain
      assert read.anchors == [<<0x30, 0x01, 0x00>>]

      # One column each, and neither of them jsonb: `EhSurveys.Store.Chain` is
      # the framing, and the column holds exactly what it wrote.
      assert [[anchors, certificates]] =
               sql(
                 "SELECT anchors, certificates FROM
                    #{table(context.prefix, "submission_timestamps")} WHERE submission_id = $1",
                 ["stamp-1"]
               ).rows

      assert {:ok, [<<0x30, 0x01, 0x00>>]} = EhSurveys.Store.Chain.decode(anchors)
      assert {:ok, ^chain} = EhSurveys.Store.Chain.decode(certificates)
    end

    test "keeps the moment to the microsecond, both of them", context do
      timestamp =
        Fixtures.timestamp(context.record,
          gen_time: ~U[2026-09-11 09:14:07.123456Z],
          stamped_at: ~U[2026-09-11 09:14:09.654321Z]
        )

      {:ok, _written} = Store.put_timestamp(timestamp, context.opts)
      assert {:ok, [read]} = Store.list_timestamps("stamp-1", context.opts)

      assert DateTime.compare(read.gen_time, timestamp.gen_time) == :eq
      assert DateTime.compare(read.stamped_at, timestamp.stamped_at) == :eq
    end

    test "a chain column nobody should have written is a validation error", context do
      # Written by `INSERT` rather than by `UPDATE`, because the trigger
      # refuses an update of a stored timestamp even to the schema's owner —
      # which is itself the point, and is asserted below. An insert is the only
      # way a bad row can exist at all.
      insert_timestamp(context, certificates: "not a chain")

      assert {:error, {:validation, [certificates: {message, _options}]}} =
               Store.list_timestamps("stamp-1", context.opts)

      assert message =~ "known tag"
    end

    test "a token that does not digest to its own key is a validation error", context do
      # The primary key and the bytes are two answers to "which token is
      # this", and a row where they disagree is a row whose key does not name
      # its own contents. Only direct SQL can make one, and the store says so
      # rather than handing back a struct whose identity is wrong.
      insert_timestamp(context, token_digest: EhSurveys.Integrity.digest("a different token"))

      assert {:error, {:validation, [token: {message, _options}]}} =
               Store.list_timestamps("stamp-1", context.opts)

      assert message =~ "does not digest to"
    end

    test "the append the store makes is one the triggers permit, and no more", context do
      {:ok, _written} = Store.put_timestamp(context.timestamp, context.opts)

      for statement <- [
            "UPDATE #{table(context.prefix, "submission_timestamps")} SET gen_time = now()",
            "DELETE FROM #{table(context.prefix, "submission_timestamps")}"
          ] do
        error = assert_raise Postgrex.Error, fn -> sql(statement) end
        assert error.postgres.message =~ "immutable"
      end
    end

    test "a record with no timestamp is owed one, and stops being once it has one", context do
      assert {:ok, [candidate]} = Store.list_unstamped(nil, 10, context.opts)
      assert candidate.id == "stamp-1"
      assert candidate.digest == Submission.digest(context.record)

      assert DateTime.compare(candidate.submitted_at, Submission.submitted_at(context.record)) ==
               :eq

      {:ok, _written} = Store.put_timestamp(context.timestamp, context.opts)

      assert {:ok, []} = Store.list_unstamped(nil, 10, context.opts)
    end

    test "a candidate always has a digest, because the database will not let it lose one",
         context do
      # `EhSurveys.Store.Submission.to_candidate/1` answers an error for a
      # record with no hash row, and in this adapter that branch is
      # unreachable — which is the better fact and is asserted here rather than
      # assumed. The core's own suite exercises the branch.
      error =
        assert_raise Postgrex.Error, fn ->
          sql(
            "DELETE FROM #{table(context.prefix, "submission_hashes")} WHERE submission_id = $1",
            ["stamp-1"]
          )
        end

      assert error.postgres.message =~ "immutable"

      assert {:ok, [candidate]} = Store.list_unstamped(nil, 10, context.opts)
      assert candidate.digest == Submission.digest(context.record)
    end
  end

  describe "the schema prefix" do
    test "holds two independent copies of one slug", context do
      other = TestSchema.setup(&on_exit/1)
      elsewhere = [repo: Repo, prefix: other, loaders: Fixtures.loaders()]

      here = published!(context, slug: "shared_slug")
      {:ok, _stored} = Store.put_definition(Fixtures.definition(slug: "shared_slug"), elsewhere)

      assert {:ok, published} = Store.fetch_published_definition("shared_slug", context.opts)
      assert published == here
      assert {:error, :not_found} = Store.fetch_published_definition("shared_slug", elsewhere)

      assert {:ok, draft} = Store.fetch_definition("shared_slug", 1, elsewhere)
      assert Definition.draft?(draft)
    end
  end

  describe "the application role" do
    @tag :role
    test "needs no ownership, no DDL and no trigger privileges", context do
      role = "eh_surveys_m17_#{System.unique_integer([:positive])}"

      sql(~s(CREATE ROLE "#{role}" LOGIN PASSWORD 'role_only'))
      on_exit(fn -> drop_role(role, context.prefix) end)

      sql(~s(GRANT USAGE ON SCHEMA "#{context.prefix}" TO "#{role}"))

      sql(~s(GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES
        IN SCHEMA "#{context.prefix}" TO "#{role}"))

      {:ok, application} = start_repo(role)
      opts = [repo: application, prefix: context.prefix, loaders: Fixtures.loaders()]

      definition = Fixtures.definition(slug: "as_the_role")
      assert {:ok, _stored} = Store.put_definition(definition, opts)
      assert {:ok, published, _warnings} = Store.publish_definition("as_the_role", 1, opts)

      record = Fixtures.record(published, id: "role-1")
      assert {:ok, stored} = Store.put_submission(record, opts)
      assert Submission.verify(stored) == :ok
      assert {:ok, ^stored} = Store.fetch_submission("role-1", opts)

      # And the immutability the schema enforces still applies to it.
      assert {:error, {:conflict, :published_definition}} =
               Store.put_definition(Fixtures.definition(slug: "as_the_role"), opts)

      assert {:error, {:conflict, :sealed_record}} = Store.withdraw_submission("role-1", opts)
    end
  end

  # The repository is linked to the test process, so it goes away with the
  # test; nothing has to stop it, and the role is dropped afterwards.
  defp start_repo(role) do
    Application.put_env(:eh_surveys_postgres, EhSurveys.Postgres.RoleRepo,
      url: role_url(role),
      pool_size: 2,
      log: false
    )

    {:ok, _pid} = EhSurveys.Postgres.RoleRepo.start_link()

    {:ok, EhSurveys.Postgres.RoleRepo}
  end

  defp role_url(role) do
    uri = URI.parse(Application.get_env(:eh_surveys_postgres, Repo)[:url])

    %{uri | userinfo: "#{role}:role_only"} |> URI.to_string()
  end

  defp drop_role(role, prefix) do
    sql(~s(REVOKE ALL ON ALL TABLES IN SCHEMA "#{prefix}" FROM "#{role}"))
    sql(~s(REVOKE ALL ON SCHEMA "#{prefix}" FROM "#{role}"))
    sql(~s(DROP ROLE "#{role}"))
  end

  # Only the owner of a table can turn its triggers off, which is the point:
  # the immutability M16 installed cannot be lifted by the role an application
  # runs as. A test that needs a row the triggers forbid has to be the owner
  # and has to say so.
  defp without_triggers(prefix, fun) do
    tables = ~w(answers answer_selections submission_path submission_ink submission_hashes)

    for name <- tables do
      sql("ALTER TABLE #{table(prefix, name)} DISABLE TRIGGER USER")
    end

    fun.()
  after
    for name <- ~w(answers answer_selections submission_path submission_ink submission_hashes) do
      sql("ALTER TABLE #{table(prefix, name)} ENABLE TRIGGER USER")
    end
  end

  defp unbounded_number(context) do
    {:ok, question} =
      EhSurveys.Question.new(%{
        key: "amount",
        label: "How much?",
        gate: :optional,
        type: %EhSurveys.FieldType.Number{}
      })

    {:ok, definition} =
      Definition.new(
        slug: "numbers",
        kind: :survey,
        assurance: :sealed,
        signature_required: :none,
        questions: [question],
        entry: "amount",
        edges: %{"amount" => [%{target: {:terminal, "done"}}]}
      )

    {:ok, _stored} = Store.put_definition(definition, context.opts)
    {:ok, published, _warnings} = Store.publish_definition("numbers", 1, context.opts)

    published
  end

  defp number_record(definition, value, id) do
    {:ok, draft} =
      EhSurveys.Draft.new(%{
        definition: definition,
        questions: definition.questions,
        ttl: {:hours, 1},
        started_at: ~U[2026-09-07 08:00:00.000000Z]
      })

    {:ok, draft} =
      EhSurveys.Draft.put_answer(draft, "amount", value, now: ~U[2026-09-07 08:00:00.000000Z])

    analysis = EhSurveys.Flow.Analysis.run(definition)
    {:ok, traversal} = EhSurveys.Flow.traverse(analysis.graph, draft.answers, draft.outcomes)

    {:ok, record} =
      Submission.complete(draft,
        id: id,
        definition: definition,
        path: traversal.path,
        channel: "browser",
        identity_method: "session",
        flow_version: "flow-v1",
        submitted_at: ~U[2026-09-07 08:30:00.123456Z],
        received_at: ~U[2026-09-07 08:30:01.000000Z]
      )

    record
  end

  defp grant!(attrs) do
    {:ok, grant} = EhSurveys.Grant.new(Keyword.put_new(attrs, :identity_method, "badge"))
    grant
  end

  defp answered(definition, grant, id) do
    draft = Fixtures.draft(definition, id: "draft_#{id}", grant: grant)

    Fixtures.record(definition, id: id, draft: draft, grant: grant)
  end

  defp minted!(id, attrs \\ []) do
    {:ok, invitation, token} =
      EhSurveys.Invitation.mint(
        Keyword.merge(
          [
            id: id,
            definition_slug: "conformance",
            identity_method: "invitation",
            expires_at: DateTime.add(DateTime.utc_now(), 3600, :second)
          ],
          attrs
        )
      )

    {invitation, token}
  end

  defp correction(definition, original, id, reason) do
    draft = Fixtures.draft(definition, id: "correcting", answers: %{"rating" => 5})
    {:ok, traversal} = Fixtures.traverse(definition, draft)

    Submission.correct(original, draft,
      id: id,
      reason: reason,
      definition: definition,
      path: traversal.path,
      channel: "kiosk",
      identity_method: "operator_witnessed",
      signer_role: "subject",
      ink: %{"sign" => Fixtures.ink()},
      submitted_at: ~U[2026-09-08 09:00:00.000000Z],
      received_at: ~U[2026-09-08 09:00:01.000000Z],
      flow_version: "flow-v1"
    )
  end
end
