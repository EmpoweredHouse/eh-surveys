import Config

# Deny by default: with nothing configured, `EhSurveys.Access` refuses every
# action. This line is where a reader can see that somebody turned it off on
# purpose, and `Kiosk.Access` is what they turned it off with.
config :eh_surveys, access: Kiosk.Access

config :kiosk, ecto_repos: [Kiosk.Repo]

config :kiosk, KioskWeb.Endpoint,
  url: [host: "127.0.0.1"],
  render_errors: [formats: [html: KioskWeb.ErrorHTML], layout: false],
  live_view: [signing_salt: "kiosk_example_salt"],
  secret_key_base: String.duplicate("kiosk_example_secret_key_base_", 3),
  adapter: Bandit.PhoenixAdapter,
  server: true

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
