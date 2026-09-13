import Config

# The database is the host's, so its URL is too.
config :studio, Studio.Repo,
  url:
    System.get_env("EH_SURVEYS_DATABASE_URL") ||
      "ecto://postgres:local_test_only@127.0.0.1:55436/postgres",
  pool_size: 5,
  log: false

port = String.to_integer(System.get_env("STUDIO_PORT") || "4042")

# `check_origin` is listed rather than left to default, and both spellings of
# this address are in it. The endpoint binds `127.0.0.1`, so a socket opened
# from `localhost` is a different origin to a string comparison — the page
# renders, never becomes live, and says so nowhere but the server log. Typing
# the name instead of the number is the natural thing to do, and this is a
# demonstration: it should survive being read by somebody who has not read the
# README. `docs/traps.md` 111.
config :studio, StudioWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: port],
  check_origin: ["http://127.0.0.1:#{port}", "http://localhost:#{port}"]
