defmodule EhSurveys.Migration do
  @moduledoc """
  Versioned PostgreSQL schema owned by the optional `eh_surveys_postgres` package.

  Call from a host Ecto migration's `up/0` and `down/0`. The host starts its Repo
  and owns the transaction; this module starts no process. Tables use an
  `eh_surveys_` name prefix, inside the requested schema (default `public`).
  The schema must already exist. PostgreSQL 16 or newer is supported.

      def up, do: EhSurveys.Migration.up(version: 1, prefix: "public")
      def down, do: EhSurveys.Migration.down(version: 0, prefix: "public")

  Versions name the target state: 0 is absent, 1 is the initial schema. Repeating
  the current target is a no-op. Down to 0 refuses if ANY library table contains
  data, including plain records and drafts. It never drops the host schema.
  Both directions require a transaction and serialize on a schema-specific
  advisory lock. Database failures roll back the host migration.

  Invalid options raise `ArgumentError` before SQL is queued. Unsupported stored
  versions and execution outside a transaction raise `Ecto.MigrationError`.
  Database constraint and privilege errors propagate from the host Repo.
  """
  import Ecto.Migration, only: [execute: 1, repo: 0]

  alias EhSurveys.Postgres.Schema

  @doc "Queues migration to version 1 in the host migration transaction."
  @spec up(keyword()) :: :ok
  def up(opts \\ []) do
    prefix = options!(opts, 1)
    host_repo = repo()
    execute(fn -> migrate(host_repo, prefix, :up) end)
  end

  @doc "Queues removal of an empty library schema (target version 0); never erases data."
  @spec down(keyword()) :: :ok
  def down(opts \\ []) do
    prefix = options!(opts, 0)
    host_repo = repo()
    execute(fn -> migrate(host_repo, prefix, :down) end)
  end

  defp options!(opts, target) do
    unless is_list(opts) and Keyword.keyword?(opts) and
             Enum.all?(Keyword.keys(opts), &(&1 in [:version, :prefix])) and
             length(Keyword.keys(opts)) == length(Enum.uniq(Keyword.keys(opts))) do
      raise ArgumentError, "expected unique :version and :prefix options"
    end

    unless Keyword.get(opts, :version, target) === target,
      do: raise(ArgumentError, "unsupported target schema version")

    prefix = Keyword.get(opts, :prefix, "public")

    unless is_binary(prefix) and byte_size(prefix) in 1..63 and
             Regex.match?(~r/\A[a-z_][a-z0-9_]*\z/, prefix),
           do: raise(ArgumentError, "prefix must be a PostgreSQL schema identifier")

    prefix
  end

  defp migrate(host_repo, prefix, direction) do
    unless host_repo.in_transaction?(),
      do: raise(Ecto.MigrationError, "eh_surveys migrations require a transaction")

    _lock =
      query(host_repo, "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
        "eh_surveys:" <> prefix
      ])

    schema = ~s("#{prefix}")
    marker = schema <> ".eh_surveys_schema_version"
    %{rows: [[exists]]} = query(host_repo, "SELECT to_regclass($1)", [marker])

    version =
      if exists do
        case query(host_repo, "SELECT version FROM #{marker}").rows do
          [[1]] -> 1
          _ -> raise Ecto.MigrationError, "unsupported stored eh_surveys schema version"
        end
      else
        0
      end

    case {direction, version} do
      {:up, 0} -> Enum.each(Schema.statements(schema), &query(host_repo, &1))
      {:down, 1} -> remove_empty(host_repo, schema)
      _ -> :ok
    end

    :ok
  end

  defp remove_empty(host_repo, schema) do
    tables = Enum.map(Schema.tables(), &(schema <> "." <> &1))
    _locked = query(host_repo, "LOCK TABLE #{Enum.join(tables, ", ")} IN ACCESS EXCLUSIVE MODE")

    occupied = Enum.map_join(tables, " OR ", &"EXISTS (SELECT 1 FROM #{&1})")

    if query(host_repo, "SELECT " <> occupied).rows == [[true]],
      do: raise(Ecto.MigrationError, "cannot remove eh_surveys schema containing data")

    _dropped =
      query(
        host_repo,
        "DROP TABLE " <> Enum.join(tables ++ [schema <> ".eh_surveys_schema_version"], ", ")
      )

    Enum.each(Schema.functions(), &query(host_repo, "DROP FUNCTION #{schema}.#{&1}()"))
  end

  defp query(host_repo, sql, params \\ []), do: Ecto.Adapters.SQL.query!(host_repo, sql, params)
end
