defmodule Studio.MixProject do
  use Mix.Project

  # An example, not a package: no `package:` key, nothing published, nothing in
  # `packages/` depending on it. `docs/adr/0032`.
  def project do
    [
      app: :studio,
      version: "0.0.0",
      elixir: "~> 1.16",
      elixirc_options: [warnings_as_errors: true],
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(),
      aliases: [demo: ["run demo.exs"]]
    ]
  end

  def application do
    [extra_applications: [:logger, :inets, :ssl], mod: {Studio.Application, []}]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  # Every one of these is already declared by `examples/kiosk` or
  # `examples/headless`, and that is a constraint rather than a coincidence:
  # `M37`'s ninth criterion is that this example spends nothing new. It is the
  # union of the two it is built from — the kiosk's screen and the headless
  # host's router — and nothing else.
  #
  # There is no esbuild, no npm and no asset pipeline. `phoenix.js` and
  # `phoenix_live_view.js` ship prebuilt in their packages' `priv/static`.
  # `:inets` and `:ssl` are OTP's, not hex's: `Studio.Client` and
  # `Studio.Timestamps` post with `:httpc`.
  defp deps do
    [
      {:eh_surveys, path: "../../packages/eh_surveys"},
      {:eh_surveys_postgres, path: "../../packages/eh_surveys_postgres"},
      {:eh_surveys_web, path: "../../packages/eh_surveys_web"},
      {:eh_surveys_tsa, path: "../../packages/eh_surveys_tsa"},
      {:phoenix, "~> 1.7"},
      {:phoenix_live_view, "~> 1.0"},
      {:bandit, "~> 1.5"},
      {:jason, "~> 1.4"},
      # Test-only, and LiveView's own requirement: `Phoenix.LiveViewTest`
      # parses the rendered HTML with it. A parser, not a browser.
      {:lazy_html, ">= 0.1.0", only: :test}
    ]
  end
end
