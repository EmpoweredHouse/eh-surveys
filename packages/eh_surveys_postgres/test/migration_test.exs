defmodule EhSurveys.Postgres.MigrationTest do
  use ExUnit.Case, async: false

  alias EhSurveys.Postgres.Schema
  alias EhSurveys.Postgres.TestRepo, as: Repo

  @moduletag :capture_log

  defmodule Initial do
    use Ecto.Migration
    def up, do: EhSurveys.Migration.up(prefix: prefix() || "public")
    def down, do: EhSurveys.Migration.down(prefix: prefix() || "public")
  end

  defmodule Unpinned do
    use Ecto.Migration
    def up, do: EhSurveys.Migration.up(prefix: prefix() || "public")
    def down, do: EhSurveys.Migration.down(version: 0, prefix: prefix() || "public")
  end

  defmodule Repeated do
    use Ecto.Migration
    def up, do: EhSurveys.Migration.up(version: 1, prefix: prefix() || "public")
    def down, do: :ok
  end

  defp sql(query, params \\ []), do: Ecto.Adapters.SQL.query!(Repo, query, params)
  defp table(p, name), do: ~s("#{p}".eh_surveys_#{name})

  setup do
    p = "m16_#{System.unique_integer([:positive])}"
    sql(~s(CREATE SCHEMA "#{p}"))
    on_exit(fn -> sql(~s(DROP SCHEMA "#{p}" CASCADE)) end)
    assert :ok = Ecto.Migrator.up(Repo, 1, Initial, prefix: p, log: false)
    %{p: p}
  end

  defp definition(p, assurance \\ "sealed", slug \\ "survey") do
    [[id]] =
      sql(
        "INSERT INTO #{table(p, "definitions")}
      (slug,version,kind,assurance,signature_required) VALUES ($1,1,'survey',$2,'none') RETURNING id",
        [slug, assurance]
      ).rows

    sql(
      "INSERT INTO #{table(p, "questions")} (definition_id,key,position,type,label,gate)
      VALUES ($1,'a',0,'number','A','optional'),($1,'b',1,'signature','B','optional'),($1,'c',2,'select_many','C','optional')",
      [id]
    )

    sql(
      "INSERT INTO #{table(p, "flow_edges")} (definition_id,from_key,position,to_key,terminal)
      VALUES ($1,'a',0,'b',NULL),($1,'b',0,'c',NULL),($1,'c',0,NULL,'done')",
      [id]
    )

    sql(
      "INSERT INTO #{table(p, "question_options")} (definition_id,question_key,kind,position,value,label)
      VALUES ($1,'c','choice',0,'x','X')",
      [id]
    )

    id
  end

  defp publish(p, id) do
    sql(
      "UPDATE #{table(p, "definitions")} SET status='published',entry_key='a',
      published_at=now(),checksum='d2-sha256:test' WHERE id=$1",
      [id]
    )
  end

  defp begin_submission(p, def_id, id) do
    sql(
      "INSERT INTO #{table(p, "submissions")} (id,definition_id,definition_slug,
      definition_version,assurance,channel,identity_method,submitted_at,canon_version,flow_version)
      SELECT $2,id,slug,version,assurance,'browser','session',now(),'canon-v1','flow-v1'
      FROM #{table(p, "definitions")} WHERE id=$1",
      [def_id, id]
    )
  end

  defp contents(p, def_id, id) do
    sql(
      "INSERT INTO #{table(p, "submission_path")} (submission_id,definition_id,position,question_key,edge_position,outcome)
      VALUES ($1,$2,0,'a',0,'answered'),($1,$2,1,'b',0,'answered'),($1,$2,2,'c',0,'answered')",
      [id, def_id]
    )

    sql(
      "INSERT INTO #{table(p, "answers")} (submission_id,definition_id,question_key,question_type,value)
      VALUES ($1,$2,'a','number','12.5'),($1,$2,'c','select_many','[\"x\"]')",
      [id, def_id]
    )

    sql(
      "INSERT INTO #{table(p, "answer_selections")} (submission_id,definition_id,question_key,position,option_value)
      VALUES ($1,$2,'c',0,'x')",
      [id, def_id]
    )

    sql(
      "INSERT INTO #{table(p, "submission_ink")} (submission_id,definition_id,question_key,strokes,w,h)
      VALUES ($1,$2,'b','[[[0,0],[1,1]]]',200,100)",
      [id, def_id]
    )
  end

  defp finalize(p, id, sealed) do
    if sealed do
      sql("INSERT INTO #{table(p, "submission_hashes")} VALUES ($1,'sha256',$2,now())", [
        id,
        <<1, 2, 3>>
      ])
    end

    sql(
      "UPDATE #{table(p, "submissions")} SET signed_payload=$2,storage_state='finalized' WHERE id=$1",
      [id, if(sealed, do: <<0, 255, 10>>, else: nil)]
    )
  end

  defp record(p, def_id, id, sealed \\ true) do
    {:ok, _} =
      Repo.transaction(fn ->
        begin_submission(p, def_id, id)
        contents(p, def_id, id)
        finalize(p, id, sealed)
      end)
  end

  defp refused(query, params \\ [], code \\ :check_violation) do
    error = assert_raise Postgrex.Error, fn -> sql(query, params) end
    assert error.postgres.code == code
  end

  test "fresh, repeated up and empty down preserve the host schema", %{p: p} do
    # Asking to go up to a version already passed is a no-op, not a downgrade.
    assert :ok = Ecto.Migrator.up(Repo, 2, Repeated, prefix: p, log: false)
    assert [[latest]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
    assert latest == Schema.latest()
    assert :ok = Ecto.Migrator.down(Repo, 2, Repeated, prefix: p, log: false)
    assert :ok = Ecto.Migrator.down(Repo, 1, Initial, prefix: p, log: false)
    assert [[nil]] = sql("SELECT to_regclass($1)", [table(p, "definitions")]).rows
    assert [[true]] = sql("SELECT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname=$1)", [p]).rows
    assert :ok = Ecto.Migrator.up(Repo, 1, Initial, prefix: p, log: false)
  end

  test "exactly five JSONB locations and bytea for canonical bytes", %{p: p} do
    columns =
      sql(
        "SELECT table_name,column_name FROM information_schema.columns
      WHERE table_schema=$1 AND data_type='jsonb' ORDER BY table_name",
        [p]
      ).rows

    assert columns == [
             ["eh_surveys_answers", "value"],
             ["eh_surveys_drafts", "state"],
             ["eh_surveys_flow_edges", "guard"],
             ["eh_surveys_questions", "config"],
             ["eh_surveys_submission_ink", "strokes"]
           ]

    assert [["bytea"]] =
             sql(
               "SELECT data_type FROM information_schema.columns
      WHERE table_schema=$1 AND table_name='eh_surveys_submissions' AND column_name='signed_payload'",
               [p]
             ).rows
  end

  test "keys, edge targets, entry and dependencies stay in the same definition", %{p: p} do
    id = definition(p)
    other = definition(p, "plain", "other")

    refused(
      "UPDATE #{table(p, "flow_edges")} SET terminal='done' WHERE definition_id=$1 AND from_key='a'",
      [id]
    )

    refused(
      "UPDATE #{table(p, "flow_edges")} SET to_key=NULL,terminal=NULL WHERE definition_id=$1",
      [id]
    )

    refused(
      "UPDATE #{table(p, "flow_edges")} SET to_key='missing' WHERE definition_id=$1 AND from_key='a'",
      [id],
      :foreign_key_violation
    )

    refused(
      "UPDATE #{table(p, "questions")} SET position=0 WHERE definition_id=$1 AND key='b'",
      [id],
      :unique_violation
    )

    refused(
      "UPDATE #{table(p, "questions")} SET key='Bad Key' WHERE definition_id=$1 AND key='b'",
      [id]
    )

    refused(
      "UPDATE #{table(p, "definitions")} SET entry_key='missing' WHERE id=$1",
      [id],
      :foreign_key_violation
    )

    sql(
      "INSERT INTO #{table(p, "questions")} VALUES ($1,'only_other',3,NULL,'text','Other',NULL,'optional','{}',false)",
      [other]
    )

    refused(
      "INSERT INTO #{table(p, "flow_edge_deps")} VALUES ($1,'a',0,'only_other')",
      [id],
      :foreign_key_violation
    )

    refused(
      "UPDATE #{table(p, "flow_edges")} SET to_key='only_other' WHERE definition_id=$1 AND from_key='a'",
      [id],
      :foreign_key_violation
    )
  end

  test "published definition children cannot mutate, append, delete or move parents", %{p: p} do
    id = definition(p)
    other = definition(p, "plain", "other")
    sql("INSERT INTO #{table(p, "sections")} VALUES ($1,0,'Section',NULL)", [id])
    sql("INSERT INTO #{table(p, "question_options")} VALUES ($1,'a','choice',0,'x','X')", [id])
    sql("INSERT INTO #{table(p, "flow_edge_deps")} VALUES ($1,'a',0,'a')", [id])
    publish(p, id)
    refused("UPDATE #{table(p, "definitions")} SET status='draft' WHERE id=$1", [id])
    refused("DELETE FROM #{table(p, "definitions")} WHERE id=$1", [id])

    for t <- ~w(sections questions question_options flow_edges flow_edge_deps) do
      refused("UPDATE #{table(p, t)} SET definition_id=$2 WHERE definition_id=$1", [id, other])
      refused("DELETE FROM #{table(p, t)} WHERE definition_id=$1", [id])
    end

    refused(
      "INSERT INTO #{table(p, "questions")} (definition_id,key,position,type,label,gate)
      VALUES ($1,'late',3,'text','Late','optional')",
      [id]
    )

    refused("UPDATE #{table(p, "questions")} SET definition_id=$2 WHERE definition_id=$1", [
      other,
      id
    ])
  end

  test "sealed children and bytes are immutable; new algorithm hashes are append-only", %{p: p} do
    id = definition(p)
    plain = definition(p, "plain", "plain")
    publish(p, id)
    publish(p, plain)
    record(p, id, "sealed")
    record(p, plain, "plain", false)

    assert_raise Ecto.MigrationError, ~r/containing data/, fn ->
      Ecto.Migrator.down(Repo, 1, Initial, prefix: p, log: false)
    end

    assert [[<<0, 255, 10>>]] =
             sql("SELECT signed_payload FROM #{table(p, "submissions")} WHERE id='sealed'").rows

    for t <- ~w(answers answer_selections submission_path submission_ink submission_hashes) do
      refused("UPDATE #{table(p, t)} SET submission_id='plain' WHERE submission_id='sealed'")
      refused("DELETE FROM #{table(p, t)} WHERE submission_id='sealed'")
    end

    refused(
      "UPDATE #{table(p, "answers")} SET submission_id='sealed' WHERE submission_id='plain'"
    )

    refused("UPDATE #{table(p, "submissions")} SET assurance='plain' WHERE id='sealed'")
    refused("DELETE FROM #{table(p, "submissions")} WHERE id='sealed'")

    refused("INSERT INTO #{table(p, "submission_ink")} VALUES ('sealed',$1,'a','[]',1,1,NULL)", [
      id
    ])

    sql("INSERT INTO #{table(p, "submission_hashes")} VALUES ('sealed','sha512',$1,now())", [
      <<4>>
    ])

    refused(
      "INSERT INTO #{table(p, "submission_hashes")} VALUES ('sealed','sha512',$1,now())",
      [<<5>>],
      :unique_violation
    )

    sql(
      "UPDATE #{table(p, "answers")} SET value='4' WHERE submission_id='plain' AND question_key='a'"
    )

    assert [[Decimal.new("4")]] ==
             sql(
               "SELECT value_number FROM #{table(p, "answers")} WHERE submission_id='plain' AND question_key='a'"
             ).rows
  end

  test "incomplete assembly and missing digests roll back the entire transaction", %{p: p} do
    id = definition(p)
    publish(p, id)

    assert_raise Postgrex.Error, fn ->
      Repo.transaction(fn -> begin_submission(p, id, "incomplete") end)
    end

    assert [[0]] = sql("SELECT count(*) FROM #{table(p, "submissions")}").rows

    assert_raise Postgrex.Error, fn ->
      Repo.transaction(fn ->
        begin_submission(p, id, "no_digest")
        contents(p, id, "no_digest")

        sql("UPDATE #{table(p, "submissions")} SET storage_state='finalized',signed_payload=$1", [
          <<1>>
        ])
      end)
    end

    assert [[0]] = sql("SELECT count(*) FROM #{table(p, "answers")}").rows
  end

  test "down refuses any populated library schema", %{p: p} do
    definition(p)

    assert_raise Ecto.MigrationError, ~r/containing data/, fn ->
      Ecto.Migrator.down(Repo, 1, Initial, prefix: p, log: false)
    end

    assert [[1]] = sql("SELECT count(*) FROM #{table(p, "definitions")}").rows
  end

  test "malformed migration options fail before accessing the migration runner" do
    for opts <- [
          nil,
          false,
          %{},
          [1],
          [prefix: nil],
          [prefix: "a\";DROP SCHEMA public;--"],
          [prefix: String.duplicate("a", 64)],
          [version: Schema.latest() + 1],
          [version: "1"],
          [unknown: true],
          [prefix: "a", prefix: "b"],
          [:bad | :tail]
        ] do
      assert_raise ArgumentError, fn -> EhSurveys.Migration.up(opts) end
    end

    # Down never targets the newest version this release knows: that is not a
    # downgrade, and asking for it is a caller that meant `up/1`.
    assert_raise ArgumentError, fn -> EhSurveys.Migration.down(version: Schema.latest()) end
  end

  test "non-owner role cannot update, delete, reparent, append or truncate protected content", %{
    p: p
  } do
    role = "m16_app_#{System.unique_integer([:positive])}"
    sql("CREATE ROLE #{role} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE")
    sql(~s(GRANT USAGE ON SCHEMA "#{p}" TO #{role}))

    for t <- EhSurveys.Postgres.Schema.tables(),
        do: sql(~s(GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE ON "#{p}".#{t} TO #{role}))

    sql(~s(GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA "#{p}" TO #{role}))

    on_exit(fn ->
      sql("DROP OWNED BY #{role}")
      sql("DROP ROLE #{role}")
    end)

    id = definition(p)
    plain = definition(p, "plain", "other")
    publish(p, id)
    publish(p, plain)
    # The actual write path works with application privileges too.
    assert {:ok, _} =
             Repo.transaction(fn ->
               sql("SET LOCAL ROLE #{role}")
               begin_submission(p, id, "sealed")
               contents(p, id, "sealed")
               finalize(p, "sealed", true)
             end)

    record(p, plain, "plain", false)

    for command <- [
          "UPDATE #{table(p, "submissions")} SET state='withdrawn' WHERE id='sealed'",
          "DELETE FROM #{table(p, "submissions")} WHERE id='sealed'",
          "UPDATE #{table(p, "answers")} SET submission_id='plain' WHERE submission_id='sealed'",
          "UPDATE #{table(p, "answer_selections")} SET submission_id='plain' WHERE submission_id='sealed'",
          "UPDATE #{table(p, "submission_path")} SET submission_id='plain' WHERE submission_id='sealed'",
          "UPDATE #{table(p, "submission_ink")} SET submission_id='plain' WHERE submission_id='sealed'",
          "UPDATE #{table(p, "submission_hashes")} SET submission_id='plain' WHERE submission_id='sealed'",
          "DELETE FROM #{table(p, "answers")} WHERE submission_id='sealed'",
          "UPDATE #{table(p, "questions")} SET label='Changed' WHERE definition_id=#{id}",
          "INSERT INTO #{table(p, "questions")} (definition_id,key,position,type,label,gate) VALUES (#{id},'late',9,'text','Late','optional')",
          "TRUNCATE #{table(p, "submissions")} CASCADE",
          "TRUNCATE #{table(p, "questions")} CASCADE"
        ] do
      error =
        assert_raise Postgrex.Error, fn ->
          Repo.transaction(fn ->
            sql("SET LOCAL ROLE #{role}")
            sql(command)
          end)
        end

      assert error.postgres.code == :check_violation
    end

    assert_raise Postgrex.Error, fn ->
      Repo.transaction(fn ->
        sql("SET LOCAL ROLE #{role}")
        sql("ALTER TABLE #{table(p, "submissions")} DISABLE TRIGGER ALL")
      end)
    end

    # And the other half, which is what makes an erasure possible without any
    # role exemption at all (ADR 0022): the application role may delete a
    # `:plain` record and its children, because the triggers permit exactly
    # that and nothing above it.
    assert {:ok, _erased} =
             Repo.transaction(fn ->
               sql("SET LOCAL ROLE #{role}")

               for child <- ~w(answer_selections answers submission_ink submission_path) do
                 sql("DELETE FROM #{table(p, child)} WHERE submission_id='plain'")
               end

               sql("DELETE FROM #{table(p, "submissions")} WHERE id='plain'")
             end)

    assert [[0]] =
             sql("SELECT count(*) FROM #{table(p, "submissions")} WHERE id='plain'").rows
  end

  test "publication serializes with edits and a waiting edit observes immutable status", %{p: p} do
    id = definition(p)
    parent = self()

    holder =
      Task.async(fn ->
        Repo.transaction(fn ->
          publish(p, id)
          send(parent, :published_uncommitted)

          receive do
            :release -> :ok
          after
            5000 -> raise "lock timeout"
          end
        end)
      end)

    assert_receive :published_uncommitted, 2_000

    writer =
      Task.async(fn ->
        Repo.checkout(fn ->
          [[pid]] = sql("SELECT pg_backend_pid()").rows
          send(parent, {:writer_pid, pid})

          Ecto.Adapters.SQL.query(
            Repo,
            "UPDATE #{table(p, "questions")} SET label='Too late' WHERE definition_id=$1",
            [id]
          )
        end)
      end)

    assert_receive {:writer_pid, pid}, 2_000
    await_blocked(pid)
    send(holder.pid, :release)
    assert {:ok, :ok} = Task.await(holder)
    assert {:error, %Postgrex.Error{postgres: %{code: :check_violation}}} = Task.await(writer)

    assert [["A"]] =
             sql(
               "SELECT label FROM #{table(p, "questions")} WHERE definition_id=$1 AND key='a'",
               [id]
             ).rows
  end

  test "a parent invisible to another transaction cannot acquire late sealed children", %{p: p} do
    id = definition(p)
    publish(p, id)
    parent = self()

    holder =
      Task.async(fn ->
        Repo.transaction(fn ->
          begin_submission(p, id, "not_visible")
          contents(p, id, "not_visible")
          finalize(p, "not_visible", true)
          send(parent, :assembled_uncommitted)

          receive do
            :release -> :ok
          after
            5000 -> raise "lock timeout"
          end
        end)
      end)

    assert_receive :assembled_uncommitted, 2_000
    # A plain FK would wait for commit and then accept this late child. The
    # immutability trigger must reject a parent it cannot inspect and lock.
    refused(
      "INSERT INTO #{table(p, "submission_ink")} VALUES ('not_visible',$1,'a','[]',1,1,NULL)",
      [id],
      :foreign_key_violation
    )

    send(holder.pid, :release)
    assert {:ok, :ok} = Task.await(holder)
  end

  defp await_blocked(pid) do
    deadline = System.monotonic_time(:millisecond) + 3000
    await_blocked(pid, deadline)
  end

  defp await_blocked(pid, deadline) do
    if sql("SELECT cardinality(pg_blocking_pids($1)) > 0", [pid]).rows == [[true]] do
      :ok
    else
      assert System.monotonic_time(:millisecond) < deadline, "writer did not wait on parent lock"
      Process.sleep(10)
      await_blocked(pid, deadline)
    end
  end

  test "schema prefixes isolate identical identifiers", %{p: p} do
    other = "m16_other_#{System.unique_integer([:positive])}"
    sql(~s(CREATE SCHEMA "#{other}"))
    on_exit(fn -> sql(~s(DROP SCHEMA "#{other}" CASCADE)) end)
    Ecto.Migrator.up(Repo, 1, Initial, prefix: other, log: false)
    id = definition(p)
    other_id = definition(other)
    publish(p, id)

    sql("UPDATE #{table(other, "questions")} SET label='Different' WHERE definition_id=$1", [
      other_id
    ])

    assert [["A"]] =
             sql(
               "SELECT label FROM #{table(p, "questions")} WHERE definition_id=$1 AND key='a'",
               [id]
             ).rows

    assert [["Different"]] =
             sql(
               "SELECT label FROM #{table(other, "questions")} WHERE definition_id=$1 AND key='a'",
               [other_id]
             ).rows
  end

  defmodule DefaultPrefix do
    use Ecto.Migration
    def up, do: EhSurveys.Migration.up()
    def down, do: EhSurveys.Migration.down()
  end

  defmodule NoTransaction do
    use Ecto.Migration
    @disable_ddl_transaction true
    def up, do: EhSurveys.Migration.up(prefix: prefix())
  end

  test "default public prefix coexists with host tables and rolls back only library objects" do
    assert [[nil]] = sql("SELECT to_regclass('public.eh_surveys_schema_version')").rows
    host = "m16_host_#{System.unique_integer([:positive])}"
    sql("CREATE TABLE public.#{host} (id integer)")
    on_exit(fn -> sql("DROP TABLE public.#{host}") end)
    assert :ok = Ecto.Migrator.up(Repo, 9_010_001, DefaultPrefix, log: false)

    # An unpinned `up/1` installs the newest version this release knows, which
    # is what asking for no particular one means.
    assert [[latest]] = sql("SELECT version FROM public.eh_surveys_schema_version").rows
    assert latest == Schema.latest()
    assert :ok = Ecto.Migrator.down(Repo, 9_010_001, DefaultPrefix, log: false)
    assert [[true]] = sql("SELECT to_regclass($1) IS NOT NULL", ["public." <> host]).rows
  end

  defmodule ToV1 do
    use Ecto.Migration
    def up, do: EhSurveys.Migration.up(version: 1, prefix: prefix() || "public")
    def down, do: EhSurveys.Migration.down(version: 0, prefix: prefix() || "public")
  end

  defmodule ToV3 do
    use Ecto.Migration
    def up, do: EhSurveys.Migration.up(version: 3, prefix: prefix() || "public")
    def down, do: EhSurveys.Migration.down(version: 2, prefix: prefix() || "public")
  end

  defmodule ToV4 do
    use Ecto.Migration
    def up, do: EhSurveys.Migration.up(version: 4, prefix: prefix() || "public")
    def down, do: EhSurveys.Migration.down(version: 3, prefix: prefix() || "public")
  end

  defmodule ToV5 do
    use Ecto.Migration
    def up, do: EhSurveys.Migration.up(version: 5, prefix: prefix() || "public")
    def down, do: EhSurveys.Migration.down(version: 4, prefix: prefix() || "public")
  end

  defmodule ToV6 do
    use Ecto.Migration
    def up, do: EhSurveys.Migration.up(version: 6, prefix: prefix() || "public")
    def down, do: EhSurveys.Migration.down(version: 5, prefix: prefix() || "public")
  end

  defmodule ToV2 do
    use Ecto.Migration
    def up, do: EhSurveys.Migration.up(version: 2, prefix: prefix() || "public")
    def down, do: EhSurveys.Migration.down(version: 1, prefix: prefix() || "public")
  end

  describe "version 2" do
    setup %{p: p} do
      # The shared setup installs the newest version; these want the step.
      sql("DROP SCHEMA \"#{p}\" CASCADE")
      sql("CREATE SCHEMA \"#{p}\"")
      assert :ok = Ecto.Migrator.up(Repo, 1, ToV1, prefix: p, log: false)
      :ok
    end

    test "is reached from version 1 by adding, not by reinstalling", %{p: p} do
      assert [[1]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
      assert [[nil]] = sql("SELECT to_regclass($1)", ["#{p}.eh_surveys_invitations"]).rows

      definition = definition(p, "plain")
      publish(p, definition)
      record(p, definition, "kept", false)

      assert :ok = Ecto.Migrator.up(Repo, 2, ToV2, prefix: p, log: false)

      assert [[2]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows

      assert [[true]] =
               sql("SELECT to_regclass($1) IS NOT NULL", ["#{p}.eh_surveys_invitations"]).rows

      # The record written before the step is still there, and its new column
      # is null — which is what "no backfill of a row we may not touch" means.
      assert [["kept", nil]] =
               sql("SELECT id, dedup_key FROM #{table(p, "submissions")}").rows
    end

    test "widens the marker's own constraint, which version 1 pinned to itself", %{p: p} do
      assert [["CHECK ((version = 1))"]] = marker_checks(p)

      assert :ok = Ecto.Migrator.up(Repo, 2, ToV2, prefix: p, log: false)

      assert [["CHECK ((version = ANY (ARRAY[1, 2])))"]] = marker_checks(p)
    end

    test "comes back off, and puts the marker back the way it was", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 2, ToV2, prefix: p, log: false)
      assert :ok = Ecto.Migrator.down(Repo, 2, ToV2, prefix: p, log: false)

      assert [[1]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
      assert [[nil]] = sql("SELECT to_regclass($1)", ["#{p}.eh_surveys_invitations"]).rows
      assert [["CHECK ((version = 1))"]] = marker_checks(p)

      # And it goes back on afterwards, which is what makes the step reversible
      # rather than merely undoable once.
      assert :ok = Ecto.Migrator.up(Repo, 2, ToV2, prefix: p, log: false)
      assert [[2]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
    end

    test "refuses to come off while an invitation is stored", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 2, ToV2, prefix: p, log: false)

      sql("INSERT INTO #{table(p, "invitations")} (id, definition_slug, token_hash,
          identity_method, one_per, max_uses, uses_remaining, created_at, expires_at)
         VALUES ('inv', 'survey', 'sha256:00', 'invitation', 'none', 1, 1, now(),
           now() + interval '1 day')")

      assert_raise Ecto.MigrationError, ~r/containing data/, fn ->
        Ecto.Migrator.down(Repo, 2, ToV2, prefix: p, log: false)
      end
    end

    test "refuses to come off while a record occupies a slot", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 2, ToV2, prefix: p, log: false)

      definition = definition(p, "plain")
      publish(p, definition)
      record(p, definition, "answered", false)
      sql("UPDATE #{table(p, "submissions")} SET dedup_key = 'u_1' WHERE id = 'answered'")

      assert_raise Ecto.MigrationError, ~r/occupy one/, fn ->
        Ecto.Migrator.down(Repo, 2, ToV2, prefix: p, log: false)
      end
    end

    # The refusal is only worth its message if a record cannot claim a slot
    # between the check and the drop. `ALTER TABLE ... DROP COLUMN` takes the
    # lock anyway, so without taking it first the drop would wait for the
    # writer and then erase what it had written.
    test "takes the submissions lock before deciding whether a slot is occupied", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 2, ToV2, prefix: p, log: false)
      definition = definition(p, "plain")
      publish(p, definition)
      parent = self()

      holder =
        Task.async(fn ->
          Repo.transaction(fn ->
            _locked = sql("LOCK TABLE #{table(p, "submissions")} IN ROW EXCLUSIVE MODE")
            send(parent, :holding)

            receive do
              :release -> :ok
            after
              5_000 -> raise "lock timeout"
            end
          end)
        end)

      assert_receive :holding, 2_000

      downgrade =
        Task.async(fn ->
          Ecto.Migrator.down(Repo, 2, ToV2, prefix: p, log: false)
        end)

      # It must be waiting on the lock rather than reading past it.
      assert is_nil(Task.yield(downgrade, 700))

      send(holder.pid, :release)
      assert {:ok, _} = Task.await(holder, 5_000)
      assert :ok = Task.await(downgrade, 5_000)

      assert [[1]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
    end

    test "a fresh database reaches it in one call, running both files", %{p: p} do
      sql("DROP SCHEMA \"#{p}\" CASCADE")
      sql("CREATE SCHEMA \"#{p}\"")

      assert :ok = Ecto.Migrator.up(Repo, 3, ToV2, prefix: p, log: false)

      assert [[2]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows

      assert [[true]] =
               sql("SELECT to_regclass($1) IS NOT NULL", ["#{p}.eh_surveys_definitions"]).rows

      assert [[true]] =
               sql("SELECT to_regclass($1) IS NOT NULL", ["#{p}.eh_surveys_invitations"]).rows
    end

    test "truncating invitations is refused, like every other library table", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 2, ToV2, prefix: p, log: false)

      assert_raise Postgrex.Error, ~r/truncate is not supported/, fn ->
        sql("TRUNCATE #{table(p, "invitations")}")
      end
    end
  end

  describe "version 3" do
    setup %{p: p} do
      sql("DROP SCHEMA \"#{p}\" CASCADE")
      sql("CREATE SCHEMA \"#{p}\"")
      assert :ok = Ecto.Migrator.up(Repo, 2, ToV2, prefix: p, log: false)
      :ok
    end

    test "is reached from version 2 by adding a table, and touches no record", %{p: p} do
      assert [[2]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows

      definition = definition(p, "plain")
      publish(p, definition)
      record(p, definition, "kept", false)

      assert :ok = Ecto.Migrator.up(Repo, 3, ToV3, prefix: p, log: false)

      assert [[3]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows

      assert [[true]] =
               sql("SELECT to_regclass($1) IS NOT NULL", ["#{p}.eh_surveys_tombstones"]).rows

      assert [["kept"]] = sql("SELECT id FROM #{table(p, "submissions")}").rows
      assert [["CHECK ((version = ANY (ARRAY[1, 2, 3])))"]] = marker_checks(p)
    end

    test "comes back off, and puts the marker back the way it was", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 3, ToV3, prefix: p, log: false)
      assert :ok = Ecto.Migrator.down(Repo, 3, ToV3, prefix: p, log: false)

      assert [[2]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
      assert [[nil]] = sql("SELECT to_regclass($1)", ["#{p}.eh_surveys_tombstones"]).rows
      assert [["CHECK ((version = ANY (ARRAY[1, 2])))"]] = marker_checks(p)

      assert :ok = Ecto.Migrator.up(Repo, 3, ToV3, prefix: p, log: false)
      assert [[3]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
    end

    test "refuses to come off while a tombstone is stored", %{p: p} do
      # Removing the table would destroy the only remaining evidence that the
      # records it names ever existed.
      assert :ok = Ecto.Migrator.up(Repo, 3, ToV3, prefix: p, log: false)
      tombstone(p, "erased")

      assert_raise Ecto.MigrationError, ~r/containing data/, fn ->
        Ecto.Migrator.down(Repo, 3, ToV3, prefix: p, log: false)
      end
    end

    test "a tombstone is written once: no update, no delete, no truncate", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 3, ToV3, prefix: p, log: false)
      tombstone(p, "erased")

      assert_raise Postgrex.Error, ~r/written once/, fn ->
        sql("UPDATE #{table(p, "tombstones")} SET ground = 'something else'")
      end

      assert_raise Postgrex.Error, ~r/written once/, fn ->
        sql("DELETE FROM #{table(p, "tombstones")}")
      end

      assert_raise Postgrex.Error, ~r/truncate is not supported/, fn ->
        sql("TRUNCATE #{table(p, "tombstones")}")
      end
    end

    test "and it holds no answers: nine columns, none of them jsonb", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 3, ToV3, prefix: p, log: false)

      columns =
        sql(
          "SELECT column_name, data_type FROM information_schema.columns
            WHERE table_schema = $1 AND table_name = 'eh_surveys_tombstones'
            ORDER BY column_name",
          [p]
        ).rows

      assert length(columns) == 9
      refute Enum.any?(columns, fn [_name, type] -> type == "jsonb" end)

      assert Enum.map(columns, &hd/1) == [
               "assurance",
               "definition_slug",
               "definition_version",
               "digest",
               "erased_at",
               "ground",
               "received_at",
               "submission_id",
               "submitted_at"
             ]
    end

    test "a fresh database reaches it in one call, running all three files", %{p: p} do
      sql("DROP SCHEMA \"#{p}\" CASCADE")
      sql("CREATE SCHEMA \"#{p}\"")

      assert :ok = Ecto.Migrator.up(Repo, 4, ToV3, prefix: p, log: false)

      assert [[3]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows

      for name <- ["definitions", "invitations", "tombstones"] do
        assert [[true]] =
                 sql("SELECT to_regclass($1) IS NOT NULL", ["#{p}.eh_surveys_#{name}"]).rows
      end
    end
  end

  describe "schema version 4" do
    setup %{p: p} do
      sql("DROP SCHEMA \"#{p}\" CASCADE")
      sql("CREATE SCHEMA \"#{p}\"")
      assert :ok = Ecto.Migrator.up(Repo, 3, ToV3, prefix: p, log: false)
      :ok
    end

    test "is reached from version 3 by adding an index, and touches no record", %{p: p} do
      definition = definition(p, "plain")
      publish(p, definition)
      record(p, definition, "kept", false)

      assert :ok = Ecto.Migrator.up(Repo, 4, ToV4, prefix: p, log: false)

      assert [[4]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
      assert [["kept"]] = sql("SELECT id FROM #{table(p, "submissions")}").rows
      assert [["CHECK ((version = ANY (ARRAY[1, 2, 3, 4])))"]] = marker_checks(p)

      assert [["definition_slug, submitted_at, id"]] = results_index(p)
    end

    test "comes off while records are stored, because an index holds no fact", %{p: p} do
      # Every version before this one refuses to come off while its addition
      # holds anything. An index is derived: dropping it loses a query plan and
      # nothing about a row, which is why `removable/3` has a clause for it
      # rather than an emptiness check.
      definition = definition(p, "plain")
      publish(p, definition)
      record(p, definition, "kept", false)

      assert :ok = Ecto.Migrator.up(Repo, 4, ToV4, prefix: p, log: false)
      assert :ok = Ecto.Migrator.down(Repo, 4, ToV4, prefix: p, log: false)

      assert [[3]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
      assert results_index(p) == []
      assert [["kept"]] = sql("SELECT id FROM #{table(p, "submissions")}").rows
      assert [["CHECK ((version = ANY (ARRAY[1, 2, 3])))"]] = marker_checks(p)

      assert :ok = Ecto.Migrator.up(Repo, 4, ToV4, prefix: p, log: false)
      assert [[4]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
    end

    test "a fresh database reaches it in one unpinned call", %{p: p} do
      # The version asserted is `Schema.latest/0` rather than a literal: what
      # this checks is that an unpinned call installs the newest this release
      # knows and that version 4's own addition is among what it installed, and
      # neither of those is a claim about a particular number.
      sql("DROP SCHEMA \"#{p}\" CASCADE")
      sql("CREATE SCHEMA \"#{p}\"")

      assert :ok = Ecto.Migrator.up(Repo, 5, Unpinned, prefix: p, log: false)

      assert [[latest]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
      assert latest == Schema.latest()
      assert [["definition_slug, submitted_at, id"]] = results_index(p)
    end
  end

  describe "schema version 5" do
    setup %{p: p} do
      sql("DROP SCHEMA \"#{p}\" CASCADE")
      sql("CREATE SCHEMA \"#{p}\"")
      assert :ok = Ecto.Migrator.up(Repo, 4, ToV4, prefix: p, log: false)
      :ok
    end

    test "is reached from version 4 by adding a table, and touches no record", %{p: p} do
      definition = definition(p, "timestamped")
      publish(p, definition)
      record(p, definition, "kept")

      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)

      assert [[5]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows

      assert [[true]] =
               sql("SELECT to_regclass($1) IS NOT NULL", [
                 "#{p}.eh_surveys_submission_timestamps"
               ]).rows

      assert [["kept"]] = sql("SELECT id FROM #{table(p, "submissions")}").rows
      assert [["CHECK ((version = ANY (ARRAY[1, 2, 3, 4, 5])))"]] = marker_checks(p)
    end

    test "comes back off while it is empty, and puts the marker back", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      assert :ok = Ecto.Migrator.down(Repo, 5, ToV5, prefix: p, log: false)

      assert [[4]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows

      assert [[nil]] =
               sql("SELECT to_regclass($1)", ["#{p}.eh_surveys_submission_timestamps"]).rows

      assert [["CHECK ((version = ANY (ARRAY[1, 2, 3, 4])))"]] = marker_checks(p)

      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      assert [[5]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
    end

    test "refuses to come off while a timestamp is stored", %{p: p} do
      # Removing the table would destroy the only evidence that a record
      # existed no later than a stated moment — and unlike an index, that is a
      # fact nobody can obtain again for the moment it names.
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      stamped(p)

      assert_raise Ecto.MigrationError, ~r/containing data/, fn ->
        Ecto.Migrator.down(Repo, 5, ToV5, prefix: p, log: false)
      end
    end

    test "a stored timestamp is append-only: no update, no delete, no truncate", %{p: p} do
      # This is the criterion the whole level rests on, against the triggers
      # rather than against a struct. A second token over the same record is an
      # ordinary insert; touching either row is not.
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      stamped(p)

      assert_raise Postgrex.Error, ~r/immutable/, fn ->
        sql("UPDATE #{table(p, "submission_timestamps")} SET gen_time = now()")
      end

      assert_raise Postgrex.Error, ~r/immutable/, fn ->
        sql("DELETE FROM #{table(p, "submission_timestamps")}")
      end

      assert_raise Postgrex.Error, ~r/truncate is not supported/, fn ->
        sql("TRUNCATE #{table(p, "submission_timestamps")}")
      end

      assert [[1]] =
               sql("SELECT count(*)::integer FROM #{table(p, "submission_timestamps")}").rows
    end

    test "a re-stamp is an append, and the record does not move", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      stamped(p, token_digest: "sha256:" <> String.duplicate("a", 64))

      before = sql("SELECT signed_payload FROM #{table(p, "submissions")} WHERE id='stamp'").rows

      stamped(p, token_digest: "sha256:" <> String.duplicate("b", 64))

      assert [[2]] =
               sql("SELECT count(*)::integer FROM #{table(p, "submission_timestamps")}").rows

      assert before ==
               sql("SELECT signed_payload FROM #{table(p, "submissions")} WHERE id='stamp'").rows

      assert [[<<1, 2, 3>>]] =
               sql(
                 "SELECT digest FROM #{table(p, "submission_hashes")} WHERE submission_id='stamp'"
               ).rows
    end

    test "the same token twice is one row, by the primary key", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      stamped(p)

      refused(
        "INSERT INTO #{table(p, "submission_timestamps")}
           VALUES ('stamp', 'sha256:" <>
          String.duplicate("0", 64) <>
          "', 'sha256:010203', '\\x3000', 'ehc1', 'ehc1', now(), now())",
        [],
        :unique_violation
      )
    end

    test "a timestamp against a record below the level is refused by the database", %{p: p} do
      # The store refuses this first and with a reason a caller can read. The
      # trigger refuses it too, because it holds against a writer that is not
      # the store — and a token filed against a `:sealed` record would assert
      # evidence that record's own payload does not claim.
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      sealed = definition(p, "sealed", "sealed_survey")
      publish(p, sealed)
      record(p, sealed, "sealed-record")

      refused(
        "INSERT INTO #{table(p, "submission_timestamps")}
           VALUES ('sealed-record', 'sha256:" <>
          String.duplicate("0", 64) <>
          "', 'sha256:010203', '\\x3000', 'ehc1', 'ehc1', now(), now())"
      )
    end

    test "a timestamp over a digest the record does not have is refused", %{p: p} do
      # The row says which digest the token binds to, and the database is the
      # last party able to check that against the record it names.
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      stamped(p)

      refused(
        "INSERT INTO #{table(p, "submission_timestamps")}
           VALUES ('stamp', 'sha256:" <>
          String.duplicate("1", 64) <>
          "', 'sha256:ffffff', '\\x3000', 'ehc1', 'ehc1', now(), now())"
      )
    end

    test "a timestamp naming a record nobody has, or an unfinished one, is refused", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)

      # The foreign key answers the first, and the trigger the second.
      refused(
        "INSERT INTO #{table(p, "submission_timestamps")}
           VALUES ('nobody', 'sha256:" <>
          String.duplicate("0", 64) <>
          "', 'sha256:010203', '\\x3000', 'ehc1', 'ehc1', now(), now())",
        [],
        :foreign_key_violation
      )

      definition = definition(p, "timestamped", "building_survey")
      publish(p, definition)

      {:ok, _} =
        Repo.transaction(fn ->
          begin_submission(p, definition, "unfinished")
          contents(p, definition, "unfinished")

          sql("INSERT INTO #{table(p, "submission_hashes")} VALUES ($1,'sha256',$2,now())", [
            "unfinished",
            <<1, 2, 3>>
          ])

          refused(
            "INSERT INTO #{table(p, "submission_timestamps")}
               VALUES ('unfinished', 'sha256:" <>
              String.duplicate("0", 64) <>
              "', 'sha256:010203', '\\x3000', 'ehc1', 'ehc1', now(), now())"
          )

          Repo.rollback(:done)
        end)
        |> then(fn {:error, :done} -> {:ok, :done} end)
    end

    test "an empty archive is refused by the column checks", %{p: p} do
      # ADR 0030's archival list was minimal item by item, so a row that could
      # be stored with no anchor or no chain is a row that can stop verifying
      # without anything having gone wrong.
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      stamped(p)

      for {column, position} <- [{"token", 4}, {"anchors", 5}, {"certificates", 6}] do
        values =
          ["'stamp'", "'sha256:#{String.duplicate("2", 64)}'", "'sha256:010203'"] ++
            ["'\\x3000'", "'ehc1'", "'ehc1'"] ++ ["now()", "now()"]

        empty = List.replace_at(values, position - 1, "''::bytea")

        refused(
          "INSERT INTO #{table(p, "submission_timestamps")} VALUES (#{Enum.join(empty, ", ")})"
        )

        _named = column
      end
    end

    test "and it holds no answers: eight columns, none of them jsonb", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)

      columns =
        sql(
          "SELECT column_name, data_type FROM information_schema.columns
            WHERE table_schema = $1 AND table_name = 'eh_surveys_submission_timestamps'
            ORDER BY column_name",
          [p]
        ).rows

      assert length(columns) == 8
      refute Enum.any?(columns, fn [_name, type] -> type == "jsonb" end)

      assert Enum.map(columns, &hd/1) == [
               "anchors",
               "certificates",
               "digest",
               "gen_time",
               "stamped_at",
               "submission_id",
               "token",
               "token_digest"
             ]

      # The token and the chain are `bytea`, which is what keeps §2.4's five
      # `jsonb` locations at five.
      assert Enum.sort(for [name, type] <- columns, type == "bytea", do: name) ==
               ["anchors", "certificates", "token"]
    end

    test "a fresh database reaches it in one call, running all five files", %{p: p} do
      sql("DROP SCHEMA \"#{p}\" CASCADE")
      sql("CREATE SCHEMA \"#{p}\"")

      assert :ok = Ecto.Migrator.up(Repo, 6, ToV5, prefix: p, log: false)

      assert [[5]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows

      for name <- ["definitions", "invitations", "tombstones", "submission_timestamps"] do
        assert [[true]] =
                 sql("SELECT to_regclass($1) IS NOT NULL", ["#{p}.eh_surveys_#{name}"]).rows
      end
    end

    test "the non-owner application role may insert a timestamp and nothing more", %{p: p} do
      # The role that handles requests appends; it does not update, delete or
      # truncate. That is the property the level is bought for, and it holds
      # against the application rather than against the store's own good
      # behaviour.
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      definition = definition(p, "timestamped")
      publish(p, definition)
      record(p, definition, "stamp")

      role = "m30_app_#{System.unique_integer([:positive])}"
      sql("CREATE ROLE #{role} NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE")
      sql(~s(GRANT USAGE ON SCHEMA "#{p}" TO #{role}))

      for name <- Schema.tables(),
          do: sql(~s(GRANT SELECT, INSERT, UPDATE, DELETE, TRUNCATE ON "#{p}".#{name} TO #{role}))

      # `DROP OWNED BY` before `DROP ROLE`: a granted privilege is an object
      # that depends on the role.
      on_exit(fn ->
        sql("DROP OWNED BY #{role}")
        sql("DROP ROLE #{role}")
      end)

      {:ok, _} =
        Repo.transaction(fn ->
          sql("SET LOCAL ROLE #{role}")

          sql("INSERT INTO #{table(p, "submission_timestamps")}
               VALUES ('stamp', 'sha256:#{String.duplicate("0", 64)}', 'sha256:010203',
                 '\\x3000', 'ehc1', 'ehc1', now(), now())")

          assert_raise Postgrex.Error, ~r/immutable/, fn ->
            sql("UPDATE #{table(p, "submission_timestamps")} SET gen_time = now()")
          end

          Repo.rollback(:done)
        end)
        |> then(fn {:error, :done} -> {:ok, :done} end)
    end
  end

  describe "schema version 6" do
    setup %{p: p} do
      # The shared setup installs the newest version; these want the step.
      sql("DROP SCHEMA \"#{p}\" CASCADE")
      sql("CREATE SCHEMA \"#{p}\"")
      assert :ok = Ecto.Migrator.up(Repo, 5, ToV5, prefix: p, log: false)
      :ok
    end

    test "is reached from version 5 by one nullable column, and touches no row", %{p: p} do
      definition = definition(p, "sealed")
      publish(p, definition)
      record(p, definition, "kept")

      assert :ok = Ecto.Migrator.up(Repo, 6, ToV6, prefix: p, log: false)

      assert [[6]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
      assert [["CHECK ((version = ANY (ARRAY[1, 2, 3, 4, 5, 6])))"]] = marker_checks(p)
      assert [["kept"]] = sql("SELECT id FROM #{table(p, "submissions")}").rows
    end

    # `CLAUDE.md` requires a schema change against protected rows to be
    # additive, with a nullable column and a defined "absent means". A row
    # written before the column exists keeps whatever it said and reads back as
    # `:either`, which is the declaration it always carried.
    test "a definition published before the column keeps its row and means :either", %{p: p} do
      definition = definition(p, "sealed")
      publish(p, definition)

      assert :ok = Ecto.Migrator.up(Repo, 6, ToV6, prefix: p, log: false)

      assert [[nil]] =
               sql("SELECT subject_required FROM #{table(p, "definitions")} WHERE id=$1", [
                 definition
               ]).rows
    end

    test "the column admits the three rules and refuses a fourth", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 6, ToV6, prefix: p, log: false)

      for rule <- ["required", "forbidden", "either"] do
        id = definition(p, "plain", "form_#{rule}")

        sql("UPDATE #{table(p, "definitions")} SET subject_required=$1 WHERE id=$2", [rule, id])

        assert [[^rule]] =
                 sql("SELECT subject_required FROM #{table(p, "definitions")} WHERE id=$1", [id]).rows
      end

      id = definition(p, "plain", "form_bad")

      assert_raise Postgrex.Error, ~r/subject_required/, fn ->
        sql("UPDATE #{table(p, "definitions")} SET subject_required='maybe' WHERE id=$1", [id])
      end
    end

    test "comes back off while nobody declared one, and puts the marker back", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 6, ToV6, prefix: p, log: false)

      # Two rows that both mean "the author did not say", written the two ways
      # a row can say it: `NULL`, which is how a definition stored before
      # version 6 reads, and `'either'`, which is what the store writes for a
      # definition whose author declared nothing. A check that refused on
      # presence alone would pass this test on the first row and refuse every
      # real database on the second.
      older = definition(p, "plain", "wrote_nothing")
      publish(p, older)

      current = definition(p, "plain", "declared_either")

      sql("UPDATE #{table(p, "definitions")} SET subject_required='either' WHERE id=$1", [current])

      publish(p, current)

      assert :ok = Ecto.Migrator.down(Repo, 6, ToV6, prefix: p, log: false)

      assert [[5]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
      assert [["CHECK ((version = ANY (ARRAY[1, 2, 3, 4, 5])))"]] = marker_checks(p)

      assert :ok = Ecto.Migrator.up(Repo, 6, ToV6, prefix: p, log: false)
      assert [[6]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
    end

    # Version 6 adds no table, so the table-shaped emptiness check would pass
    # vacuously — which would look like a check and be none. Dropping the
    # column destroys a fact an index never holds: what the author declared
    # about the respondent's identity. So the question is asked of the column.
    test "refuses to come off while a definition declares one", %{p: p} do
      assert :ok = Ecto.Migrator.up(Repo, 6, ToV6, prefix: p, log: false)

      id = definition(p, "plain")
      sql("UPDATE #{table(p, "definitions")} SET subject_required='forbidden' WHERE id=$1", [id])
      publish(p, id)

      assert_raise Ecto.MigrationError, ~r/containing data/, fn ->
        Ecto.Migrator.down(Repo, 6, ToV6, prefix: p, log: false)
      end
    end

    test "a fresh database reaches it in one call", %{p: p} do
      sql("DROP SCHEMA \"#{p}\" CASCADE")
      sql("CREATE SCHEMA \"#{p}\"")

      assert :ok = Ecto.Migrator.up(Repo, 7, ToV6, prefix: p, log: false)

      assert [[6]] = sql("SELECT version FROM #{table(p, "schema_version")}").rows
      assert Schema.latest() == 6
    end
  end

  # One `:timestamped` record called `stamp`, and one token over its digest.
  # Called twice by the re-stamp test, so the record is made once and the token
  # is what differs — which is the shape being asserted.
  defp stamped(p, opts \\ []) do
    if sql("SELECT 1 FROM #{table(p, "submissions")} WHERE id='stamp'").rows == [] do
      definition = definition(p, "timestamped")
      publish(p, definition)
      record(p, definition, "stamp")
    end

    sql(
      "INSERT INTO #{table(p, "submission_timestamps")}
         VALUES ('stamp', $1, 'sha256:010203', $2, 'ehc1', 'ehc1', now(), now())",
      [
        Keyword.get(opts, :token_digest, "sha256:" <> String.duplicate("0", 64)),
        <<0x30, 0x00>>
      ]
    )
  end

  # The columns of `M35`'s read index, in order, which is what makes an
  # unversioned page an ordered index scan rather than a sort of the whole slug.
  defp results_index(p) do
    sql(
      "SELECT array_to_string(array_agg(a.attname ORDER BY k.ord), ', ')
         FROM pg_index i
         JOIN pg_class c ON c.oid = i.indexrelid
         JOIN pg_namespace n ON n.oid = c.relnamespace
         CROSS JOIN LATERAL unnest(i.indkey) WITH ORDINALITY AS k(attnum, ord)
         JOIN pg_attribute a ON a.attrelid = i.indrelid AND a.attnum = k.attnum
        WHERE n.nspname = $1 AND c.relname = 'eh_surveys_submissions_results'
        GROUP BY c.relname",
      [p]
    ).rows
  end

  defp tombstone(p, id) do
    sql(
      "INSERT INTO #{table(p, "tombstones")} (submission_id, definition_slug,
        definition_version, assurance, submitted_at, erased_at, ground)
       VALUES ($1, 'survey', 1, 'plain', now(), now(), 'the subject asked')",
      [id]
    )
  end

  defp marker_checks(p) do
    sql(
      "SELECT pg_get_constraintdef(oid) FROM pg_constraint
        WHERE conrelid = to_regclass($1) AND contype = 'c'
          AND pg_get_constraintdef(oid) LIKE '%version%'",
      ["#{p}.eh_surveys_schema_version"]
    ).rows
  end

  test "migrations reject disabled transactions and corrupt version markers", %{p: p} do
    assert_raise Ecto.MigrationError, ~r/require a transaction/, fn ->
      Ecto.Migrator.up(Repo, 3, NoTransaction, prefix: p, log: false)
    end

    sql("DELETE FROM #{table(p, "schema_version")}")

    assert_raise Ecto.MigrationError, ~r/unsupported stored/, fn ->
      Ecto.Migrator.up(Repo, 2, Repeated, prefix: p, log: false)
    end
  end

  test "a migration collision rolls back every preceding library object", %{p: p} do
    # Start with only an unrelated object occupying a library-reserved name.
    assert :ok = Ecto.Migrator.down(Repo, 1, Initial, prefix: p, log: false)
    sql("CREATE TABLE #{table(p, "questions")} (host_data text)")

    assert_raise Postgrex.Error, fn ->
      Ecto.Migrator.up(Repo, 1, Initial, prefix: p, log: false)
    end

    assert [[nil]] = sql("SELECT to_regclass($1)", [table(p, "definitions")]).rows

    assert [["host_data"]] =
             sql(
               "SELECT column_name FROM information_schema.columns
      WHERE table_schema=$1 AND table_name='eh_surveys_questions'",
               [p]
             ).rows
  end

  test "question configuration has one owner for built-in options", %{p: p} do
    id = definition(p)

    refused(
      "UPDATE #{table(p, "questions")} SET config='{\"options\":[]}' WHERE definition_id=$1 AND key='c'",
      [id]
    )

    refused(
      "UPDATE #{table(p, "questions")} SET type='grid',config='{\"columns\":[]}' WHERE definition_id=$1 AND key='c'",
      [id]
    )

    refused(
      "INSERT INTO #{table(p, "question_options")} VALUES ($1,'c','choice',0,'y','Y')",
      [id],
      :unique_violation
    )
  end

  test "typed projections do not cast unrelated host strings and selected options are referenced",
       %{p: p} do
    id = definition(p, "plain")

    sql(
      "INSERT INTO #{table(p, "questions")} (definition_id,key,position,type,label,gate) VALUES
      ($1,'date',3,'date','Date','optional'),($1,'bool',4,'boolean','Bool','optional'),($1,'host',5,'host_type','Host','optional')",
      [id]
    )

    for key <- ~w(date bool host),
        do:
          sql("INSERT INTO #{table(p, "flow_edges")} VALUES ($1,$2,0,NULL,'done',NULL)", [id, key])

    publish(p, id)
    record(p, id, "plain", false)

    Repo.transaction(fn ->
      for {key, type, value, position} <- [
            {"date", "date", ~s("2026-09-08"), 3},
            {"bool", "boolean", "true", 4},
            {"host", "host_type", ~s("not a date or number"), 5}
          ] do
        sql("INSERT INTO #{table(p, "submission_path")} VALUES ('plain',$1,$2,$3,0,'answered')", [
          id,
          position,
          key
        ])

        sql(
          "INSERT INTO #{table(p, "answers")} (submission_id,definition_id,question_key,question_type,value)
          VALUES ('plain',$1,$2,$3,$4::jsonb)",
          [id, key, type, Jason.decode!(value)]
        )
      end
    end)

    assert [[~D[2026-09-08]]] =
             sql("SELECT value_date FROM #{table(p, "answers")} WHERE question_key='date'").rows

    assert [[true]] =
             sql("SELECT value_bool FROM #{table(p, "answers")} WHERE question_key='bool'").rows

    assert [[nil, nil, nil]] =
             sql(
               "SELECT value_number,value_bool,value_date FROM #{table(p, "answers")} WHERE question_key='host'"
             ).rows

    refused(
      "INSERT INTO #{table(p, "answer_selections")} (submission_id,definition_id,question_key,position,option_value)
      VALUES ('plain',$1,'c',1,'not_declared')",
      [id],
      :foreign_key_violation
    )

    refused(
      "UPDATE #{table(p, "submission_path")} SET edge_position=99 WHERE submission_id='plain' AND question_key='a'",
      [],
      :foreign_key_violation
    )
  end
end
