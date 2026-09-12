defmodule EhSurveys.Migration do
  @moduledoc """
  Versioned PostgreSQL schema owned by the optional `eh_surveys_postgres` package.

  Call from a host Ecto migration's `up/0` and `down/0`. The host starts its Repo
  and owns the transaction; this module starts no process. Tables use an
  `eh_surveys_` name prefix, inside the requested schema (default `public`).
  The schema must already exist. PostgreSQL 16 or newer is supported.

      def up, do: EhSurveys.Migration.up(version: 2, prefix: "public")
      def down, do: EhSurveys.Migration.down(version: 0, prefix: "public")

  Versions name the **target state**, not a step: 0 is absent, 1 is the initial
  schema, 2 adds invitations and the one-response-per-person slot, 5 adds the
  RFC 3161 timestamps a `:timestamped` record is stamped with. Asking for a
  target several versions away applies every step in between, so a fresh
  database at `version: 2` runs both files in order. A target already reached —
  or already passed, which is what `up(version: 1)` means on a database at 2 —
  is a no-op rather than a downgrade: going down is `down/1`, and asking to go
  up is never a request to lose a table. Omitting `:version` means the newest
  this release knows,
  which is what an unpinned request means; a host that wants a particular one
  says so, and its migration then keeps installing that one forever.

  Down to 0 refuses if ANY library table contains data, including plain records
  and drafts. Down to 1 refuses if any invitation is stored or any record
  occupies a slot, because dropping the column that records which would erase a
  fact about records that are not allowed to change. Down to 4 refuses if any
  timestamp is stored, for the same reason and more sharply: a stored token is
  the only evidence of a moment nobody can obtain again. Neither ever drops the
  host schema.

  Both directions require a transaction and serialize on a schema-specific
  advisory lock. Database failures roll back the host migration.

  Invalid options raise `ArgumentError` before SQL is queued. Unsupported stored
  versions and execution outside a transaction raise `Ecto.MigrationError`.
  Database constraint and privilege errors propagate from the host Repo.
  """
  import Ecto.Migration, only: [execute: 1, repo: 0]

  alias EhSurveys.Postgres.Schema

  @doc """
  Queues migration **up to** a target version in the host migration transaction.

  Defaults to `EhSurveys.Postgres.Schema.latest/0`.
  """
  @spec up(keyword()) :: :ok
  def up(opts \\ []) do
    {target, prefix} = options!(opts, Schema.versions(), Schema.latest())
    host_repo = repo()
    execute(fn -> migrate(host_repo, prefix, :up, target) end)
  end

  @doc """
  Queues removal **down to** a target version; never erases data.

  Defaults to 0, which is the schema absent.
  """
  @spec down(keyword()) :: :ok
  def down(opts \\ []) do
    {target, prefix} = options!(opts, [0 | Schema.versions()] -- [Schema.latest()], 0)
    host_repo = repo()
    execute(fn -> migrate(host_repo, prefix, :down, target) end)
  end

  defp options!(opts, targets, default) do
    unless is_list(opts) and Keyword.keyword?(opts) and
             Enum.all?(Keyword.keys(opts), &(&1 in [:version, :prefix])) and
             length(Keyword.keys(opts)) == length(Enum.uniq(Keyword.keys(opts))) do
      raise ArgumentError, "expected unique :version and :prefix options"
    end

    target = Keyword.get(opts, :version, default)

    unless target in targets,
      do: raise(ArgumentError, "unsupported target schema version #{inspect(target)}")

    prefix = Keyword.get(opts, :prefix, "public")

    unless is_binary(prefix) and byte_size(prefix) in 1..63 and
             Regex.match?(~r/\A[a-z_][a-z0-9_]*\z/, prefix),
           do: raise(ArgumentError, "prefix must be a PostgreSQL schema identifier")

    {target, prefix}
  end

  defp migrate(host_repo, prefix, direction, target) do
    unless host_repo.in_transaction?(),
      do: raise(Ecto.MigrationError, "eh_surveys migrations require a transaction")

    _lock =
      query(host_repo, "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
        "eh_surveys:" <> prefix
      ])

    schema = ~s("#{prefix}")
    version = stored_version(host_repo, schema)

    case direction do
      :up -> Enum.each(steps(:up, version, target), &install(host_repo, schema, &1))
      :down -> Enum.each(steps(:down, version, target), &remove(host_repo, schema, &1))
    end

    :ok
  end

  # Up runs low to high and down runs high to low, so that each step sees the
  # state the one before it left. The direction is a parameter rather than
  # something inferred from the two numbers, because a target already reached
  # is no steps in either direction and inferring it would silently run the
  # other way.
  defp steps(:up, current, target) when current >= target, do: []
  defp steps(:up, current, target), do: Enum.to_list((current + 1)..target)
  defp steps(:down, current, target) when current <= target, do: []
  defp steps(:down, current, target), do: Enum.to_list(current..(target + 1)//-1)

  defp install(host_repo, schema, version) do
    Enum.each(Schema.statements(version, schema), &query(host_repo, &1))
  end

  defp remove(host_repo, schema, 1), do: remove_empty(host_repo, schema)

  defp remove(host_repo, schema, version) do
    :ok = removable(host_repo, schema, version)

    Enum.each(Schema.removals(version, schema), &query(host_repo, &1))
  end

  defp stored_version(host_repo, schema) do
    marker = schema <> ".eh_surveys_schema_version"
    %{rows: [[exists]]} = query(host_repo, "SELECT to_regclass($1)", [marker])

    if exists do
      # The version set is `Schema`'s, not a second copy here: a release that
      # adds a version and forgets this line would refuse the database it had
      # just created.
      case query(host_repo, "SELECT version FROM #{marker}").rows do
        [[version]] -> if version in Schema.versions(), do: version, else: unsupported()
        _rows -> unsupported()
      end
    else
      0
    end
  end

  @spec unsupported() :: no_return()
  defp unsupported do
    raise Ecto.MigrationError, "unsupported stored eh_surveys schema version"
  end

  # Every version above the first has to say what removing it would destroy,
  # because the default cannot be "nothing": a version that adds a column to a
  # table of sealed rows is one whose removal erases a fact about them.
  #
  # Version 2's addition to `eh_surveys_submissions` is a column, and
  # PostgreSQL drops one from the catalogue without rewriting the table — so
  # removing one that is null everywhere touches no record at all, which is the
  # only case this permits.
  defp removable(host_repo, schema, 2) do
    empty!(host_repo, schema, 2)

    # The lock is the check. `ALTER TABLE ... DROP COLUMN` takes this lock
    # anyway, so without taking it first a record could claim a slot between
    # the query and the drop — and the drop would then wait for that writer and
    # erase what it had just written. Held to the end of the transaction, like
    # every other lock this module takes.
    _locked =
      query(host_repo, "LOCK TABLE #{schema}.eh_surveys_submissions IN ACCESS EXCLUSIVE MODE")

    occupied =
      "SELECT EXISTS (SELECT 1 FROM #{schema}.eh_surveys_submissions WHERE dedup_key IS NOT NULL)"

    if query(host_repo, occupied).rows == [[true]] do
      raise Ecto.MigrationError,
            "cannot remove the one-response-per-person slot while records occupy one"
    end

    :ok
  end

  # Version 3 adds one table and nothing else, so removing it destroys exactly
  # what is in it: the tombstones of records that are already gone, and the only
  # remaining evidence that they existed. It comes out while it is empty and not
  # otherwise.
  defp removable(host_repo, schema, 3) do
    empty!(host_repo, schema, 3)

    :ok
  end

  # Version 4 adds an index and nothing else, so removing it destroys no fact
  # about any row: an index is derived, and dropping one loses only the plan a
  # query would have used. It is therefore the first version whose removal
  # needs no emptiness check — and the check is absent because there is nothing
  # to check rather than because nobody wrote one, which is why this clause
  # exists at all instead of falling through to "not implemented".
  defp removable(_host_repo, _schema, 4), do: :ok

  # Version 5 adds one table, and what is in it is the only evidence that a
  # record existed no later than a stated moment — the proof somebody paid an
  # authority for and cannot obtain again for the moment it names. It comes out
  # while it is empty and not otherwise.
  defp removable(host_repo, schema, 5) do
    empty!(host_repo, schema, 5)

    :ok
  end

  # Version 6 adds no table, so `empty!/3` would check nothing and pass — which
  # would look like a check and be none. It adds one nullable column to a table
  # version 1 created, and dropping a column destroys a fact about rows that an
  # index never holds: the author's declaration about the respondent's
  # identity. So the emptiness test is asked of the column rather than of a
  # table.
  #
  # It asks for a declaration that is not the **default**, and not merely for a
  # value. `NULL` and `'either'` say the same thing — the author did not
  # constrain the respondent's identity — and the store writes `'either'`
  # rather than `NULL` for such a definition, so a test for presence alone
  # would refuse the rollback for every database this library has ever written
  # to. Only `'required'` and `'forbidden'` are facts the drop would destroy.
  defp removable(host_repo, schema, 6) do
    table = schema <> ".eh_surveys_definitions"

    _locked = query(host_repo, "LOCK TABLE #{table} IN ACCESS EXCLUSIVE MODE")

    declared =
      query(
        host_repo,
        "SELECT EXISTS (SELECT 1 FROM #{table}
           WHERE subject_required IS NOT NULL AND subject_required <> 'either')"
      )

    if declared.rows == [[true]],
      do: raise(Ecto.MigrationError, "cannot remove eh_surveys schema containing data")

    :ok
  end

  defp removable(_host_repo, _schema, version) do
    raise Ecto.MigrationError,
          "removing eh_surveys schema version #{version} is not implemented"
  end

  # The lock is the check, for the reason the `dedup_key` one below is: without
  # taking it first, a writer could land between the query and the drop.
  defp empty!(host_repo, schema, version) do
    Enum.each(Schema.introduces(version).tables, fn table ->
      _locked = query(host_repo, "LOCK TABLE #{schema}.#{table} IN ACCESS EXCLUSIVE MODE")

      if query(host_repo, "SELECT EXISTS (SELECT 1 FROM #{schema}.#{table})").rows == [[true]],
        do: raise(Ecto.MigrationError, "cannot remove eh_surveys schema containing data")
    end)
  end

  defp remove_empty(host_repo, schema) do
    tables = Enum.map(Schema.tables(1), &(schema <> "." <> &1))
    _locked = query(host_repo, "LOCK TABLE #{Enum.join(tables, ", ")} IN ACCESS EXCLUSIVE MODE")

    occupied = Enum.map_join(tables, " OR ", &"EXISTS (SELECT 1 FROM #{&1})")

    if query(host_repo, "SELECT " <> occupied).rows == [[true]],
      do: raise(Ecto.MigrationError, "cannot remove eh_surveys schema containing data")

    _dropped =
      query(
        host_repo,
        "DROP TABLE " <> Enum.join(tables ++ [schema <> ".eh_surveys_schema_version"], ", ")
      )

    Enum.each(Schema.functions(1), &query(host_repo, "DROP FUNCTION #{schema}.#{&1}()"))
  end

  defp query(host_repo, sql, params \\ []), do: Ecto.Adapters.SQL.query!(host_repo, sql, params)
end
