defmodule Studio.Schema do
  @moduledoc """
  The host migration, installed into a schema of this example's own.

  A real host puts `EhSurveys.Migration.up/1` in an ordinary Ecto migration and
  runs `mix ecto.migrate`. Dropping and reinstalling, as `install/1` does, is
  right for an example and wrong for a host: a sealed row is never updated,
  deleted or backfilled, and dropping a schema is the one thing that gets round
  that.
  """

  alias EhSurveys.Migration

  @prefix "eh_surveys_studio"

  defmodule Install do
    @moduledoc false
    use Ecto.Migration

    def up, do: Migration.up(prefix: prefix())
    def down, do: Migration.down(version: 0, prefix: prefix())
  end

  @doc "The PostgreSQL schema this example installs into."
  @spec prefix() :: String.t()
  def prefix, do: @prefix

  @doc "Drops and reinstalls the example's schema."
  @spec install(String.t()) :: :ok
  def install(prefix \\ @prefix) do
    prefix = identifier!(prefix)
    Ecto.Adapters.SQL.query!(Studio.Repo, ~s(DROP SCHEMA IF EXISTS "#{prefix}" CASCADE), [])
    Ecto.Adapters.SQL.query!(Studio.Repo, ~s(CREATE SCHEMA "#{prefix}"), [])
    :ok = Ecto.Migrator.up(Studio.Repo, 1, Install, prefix: prefix, log: false)
  end

  # A schema name cannot be a bound parameter, so it is interpolated — and
  # anything interpolated into SQL is checked first.
  defp identifier!(prefix) do
    if is_binary(prefix) and byte_size(prefix) in 1..63 and
         Regex.match?(~r/\A[a-z_][a-z0-9_]*\z/, prefix) do
      prefix
    else
      raise ArgumentError,
            "prefix must be a PostgreSQL schema identifier, got: #{inspect(prefix)}"
    end
  end
end
