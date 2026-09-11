import Config

# Deny by default: with nothing configured, `EhSurveys.Access` refuses every
# action. This line is where a reader can see that somebody turned it off on
# purpose, and `Studio.Access` is what they turned it off with.
config :eh_surveys, access: Studio.Access

config :studio, ecto_repos: [Studio.Repo]

config :studio, StudioWeb.Endpoint,
  url: [host: "127.0.0.1"],
  render_errors: [formats: [html: StudioWeb.ErrorHTML], layout: false],
  live_view: [signing_salt: "studio_example_salt"],
  secret_key_base: String.duplicate("studio_example_secret_key_base_", 3),
  adapter: Bandit.PhoenixAdapter,
  server: true

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
