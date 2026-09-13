import Config

# The database is the host's, so its URL is too.
config :studio, Studio.Repo,
  url:
    System.get_env("EH_SURVEYS_DATABASE_URL") ||
      "ecto://postgres:local_test_only@127.0.0.1:55436/postgres",
  pool_size: 5,
  log: false

config :studio, StudioWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: String.to_integer(System.get_env("STUDIO_PORT") || "4042")]
