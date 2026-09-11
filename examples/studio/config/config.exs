import Config

# Deny by default: with nothing configured, `EhSurveys.Access` refuses every
# action. This line is where a reader can see that somebody turned it off on
# purpose, and `Studio.Access` is what they turned it off with.
config :eh_surveys, access: Studio.Access

config :studio, ecto_repos: [Studio.Repo]

config :studio, StudioWeb.Endpoint,
  url: [host: "127.0.0.1"],
  # `Studio.Application` starts this; without the endpoint being told its name,
  # anything that broadcasts through the endpoint raises — a LiveView **upload**
  # is the first thing here that does, and it raises at the moment somebody
  # chooses a file rather than at boot.
  pubsub_server: Studio.PubSub,
  render_errors: [formats: [html: StudioWeb.ErrorHTML], layout: false],
  live_view: [signing_salt: "studio_example_salt"],
  secret_key_base: String.duplicate("studio_example_secret_key_base_", 3),
  adapter: Bandit.PhoenixAdapter,
  server: true

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
