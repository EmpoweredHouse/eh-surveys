ExUnit.start()

defmodule EhSurveys.Postgres.TestRepo do
  use Ecto.Repo, otp_app: :eh_surveys_postgres, adapter: Ecto.Adapters.Postgres
end

Application.put_env(:eh_surveys_postgres, EhSurveys.Postgres.TestRepo,
  url:
    System.get_env("EH_SURVEYS_DATABASE_URL") ||
      "ecto://postgres:local_test_only@127.0.0.1:55436/postgres",
  pool_size: 8,
  log: false
)

{:ok, _} = EhSurveys.Postgres.TestRepo.start_link()

defmodule EhSurveys.Postgres.TestSchema do
  @moduledoc """
  A throwaway PostgreSQL schema per test, migrated to version 1.

  Every test gets its own, which is what the conformance suite means by
  isolation being the store's business: two tests sharing one schema would
  interfere through the definitions they store under the same slug.
  """

  alias EhSurveys.Postgres.TestRepo, as: Repo

  defmodule Migration do
    @moduledoc false
    use Ecto.Migration

    def up, do: EhSurveys.Migration.up(version: 1, prefix: prefix() || "public")
    def down, do: EhSurveys.Migration.down(version: 0, prefix: prefix() || "public")
  end

  @doc "Creates and migrates a fresh schema, and removes it when the test ends."
  @spec setup(function()) :: String.t()
  def setup(on_exit) do
    prefix = "m17_#{System.unique_integer([:positive])}"

    Ecto.Adapters.SQL.query!(Repo, ~s(CREATE SCHEMA "#{prefix}"), [])
    on_exit.(fn -> Ecto.Adapters.SQL.query!(Repo, ~s(DROP SCHEMA "#{prefix}" CASCADE), []) end)
    :ok = Ecto.Migrator.up(Repo, 1, Migration, prefix: prefix, log: false)

    prefix
  end
end

defmodule EhSurveys.Postgres.RoleRepo do
  @moduledoc """
  A second repository, connected as the non-owner role the application is meant
  to run as. Configured and started by the test that uses it, because its URL
  names a role that test creates.
  """
  use Ecto.Repo, otp_app: :eh_surveys_postgres, adapter: Ecto.Adapters.Postgres
end
