defmodule Kiosk.MixProject do
  use Mix.Project

  # An example, not a package: no `package:` key, nothing published, nothing in
  # `packages/` depending on it. `docs/adr/0032`.
  def project do
    [
      app: :kiosk,
      version: "0.0.0",
      elixir: "~> 1.16",
      elixirc_options: [warnings_as_errors: true],
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(),
      aliases: [demo: ["run demo.exs"]]
    ]
  end

  def application do
    [extra_applications: [:logger], mod: {Kiosk.Application, []}]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  # Phoenix and LiveView are the **host's** choice and appear nowhere in
  # `packages/`. ADR 0016 retired the LiveView components as a package
  # precisely so that this version matrix lives here, where it costs a reader
  # a copy-and-paste rather than a compatibility promise.
  #
  # There is no esbuild, no npm and no asset pipeline: `phoenix.js` and
  # `phoenix_live_view.js` ship prebuilt in their packages' `priv/static`, and
  # three `<script>` tags reach them. A build step that downloads a binary is
  # the runtime outside the BEAM that ADR 0016 retired `M24` to avoid.
  defp deps do
    [
      {:eh_surveys, path: "../../packages/eh_surveys"},
      {:eh_surveys_postgres, path: "../../packages/eh_surveys_postgres"},
      {:phoenix, "~> 1.7"},
      {:phoenix_live_view, "~> 1.0"},
      {:bandit, "~> 1.5"},
      {:jason, "~> 1.4"},
      # Test-only, and LiveView's own requirement: `Phoenix.LiveViewTest` parses
      # the rendered HTML with it. It is a parser, not a browser — nothing is
      # downloaded and no runtime outside the BEAM appears in the build.
      {:lazy_html, ">= 0.1.0", only: :test}
    ]
  end
end
