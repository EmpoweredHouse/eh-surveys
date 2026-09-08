ExUnit.start()

defmodule EhSurveys.Postgres.TestRepo do
  use Ecto.Repo, otp_app: :eh_surveys_postgres, adapter: Ecto.Adapters.Postgres
end

Application.put_env(:eh_surveys_postgres, EhSurveys.Postgres.TestRepo,
  url:
    System.get_env("EH_SURVEYS_DATABASE_URL") ||
      "ecto://postgres:local_m16_only@127.0.0.1:55436/postgres",
  pool_size: 8,
  log: false
)

{:ok, _} = EhSurveys.Postgres.TestRepo.start_link()
