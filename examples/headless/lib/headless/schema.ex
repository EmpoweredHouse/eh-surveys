defmodule Headless.Schema do
  @moduledoc """
  The host migration, which is two lines of the host's and a call.

  A real host puts `EhSurveys.Migration.up/1` in an ordinary Ecto migration and
  runs `mix ecto.migrate`. This example installs it into a schema of its own so
  that `mix demo` needs no setup beyond a database that exists, and so that
  running it twice is the same as running it once.
  """

  alias EhSurveys.Migration

  @prefix "eh_surveys_example"

  @doc """
  The PostgreSQL schema this example installs into.

  A constant, because `EhSurveys.Web.Router` is mounted with it at compile time
  the way a host mounts it — a host knows its schema, and usually it is
  `"public"`.
  """
  @spec prefix() :: String.t()
  def prefix, do: @prefix

  defmodule Install do
    @moduledoc false
    use Ecto.Migration

    def up, do: Migration.up(prefix: prefix())
    def down, do: Migration.down(version: 0, prefix: prefix())
  end

  @doc """
  Drops and reinstalls the example's schema, and answers with its name.

  Dropping is right for an example and wrong for a host: a sealed row is never
  updated, deleted or backfilled, and `CASCADE` over a whole schema is the one
  thing that gets round that. A host migrates forward.
  """
  @spec install(String.t()) :: String.t()
  def install(prefix \\ @prefix) do
    prefix = identifier!(prefix)
    Ecto.Adapters.SQL.query!(Headless.Repo, ~s(DROP SCHEMA IF EXISTS "#{prefix}" CASCADE), [])
    Ecto.Adapters.SQL.query!(Headless.Repo, ~s(CREATE SCHEMA "#{prefix}"), [])
    :ok = Ecto.Migrator.up(Headless.Repo, 1, Install, prefix: prefix, log: false)
    prefix
  end

  # A schema name cannot be a bound parameter, so it is interpolated — and
  # anything interpolated into SQL is checked first. `EhSurveys.Migration`
  # applies the same rule to the `:prefix` it is given, and an example that
  # skipped it would be teaching the habit rather than the rule.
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
