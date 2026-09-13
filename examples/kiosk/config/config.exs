import Config

# Deny by default: with nothing configured, `EhSurveys.Access` refuses every
# action. This line is where a reader can see that somebody turned it off on
# purpose, and `Kiosk.Access` is what they turned it off with.
config :eh_surveys, access: Kiosk.Access

config :kiosk, ecto_repos: [Kiosk.Repo]

config :kiosk, KioskWeb.Endpoint,
  url: [host: "127.0.0.1"],
  # Both spellings of the loopback address, because `check_origin` compares the
  # Origin header against `url:` **as a string** and `localhost` is what people
  # type. A page served here renders perfectly and never becomes live otherwise:
  # the socket is refused, the browser shows a bare WebSocket error, and the
  # only explanation is a line in this server's log. Trap 111 has described that
  # since 2026-09-11 and it was walked into twice in one afternoon anyway — once
  # after the entry had been read aloud while the first occurrence was being
  # diagnosed. Two days of documentation losing twice is why this is a line of
  # configuration rather than a third paragraph.
  #
  # It widens what is *accepted*, never what listens: `config/runtime.exs` binds
  # `{127, 0, 0, 1}`, so both spellings name the same loopback interface and
  # neither is reachable from another machine. `check_origin: false` would be
  # the other way round and is refused — an example is what people copy.
  check_origin: ["//127.0.0.1", "//localhost"],
  render_errors: [formats: [html: KioskWeb.ErrorHTML], layout: false],
  live_view: [signing_salt: "kiosk_example_salt"],
  secret_key_base: String.duplicate("kiosk_example_secret_key_base_", 3),
  adapter: Bandit.PhoenixAdapter,
  server: true

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
