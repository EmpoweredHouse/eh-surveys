import Config

# The database is the host's, so its URL is too. `mix demo` and `mix test` both
# read the same variable the library's own suites do.
config :headless, Headless.Repo,
  url:
    System.get_env("EH_SURVEYS_DATABASE_URL") ||
      "ecto://postgres:local_test_only@127.0.0.1:55436/postgres",
  pool_size: 5,
  log: false
