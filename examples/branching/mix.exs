defmodule Branching.MixProject do
  use Mix.Project

  # An example, not a package: no `package:` key, nothing published, nothing in
  # `packages/` depending on it. `docs/adr/0032`.
  def project do
    [
      app: :branching,
      version: "0.0.0",
      elixir: "~> 1.16",
      elixirc_options: [warnings_as_errors: true],
      deps: deps(),
      aliases: [demo: ["run demo.exs"]]
    ]
  end

  def application, do: [extra_applications: [:logger]]

  # One dependency, and no store: a graph traversal needs nothing persisted.
  defp deps do
    [{:eh_surveys, path: "../../packages/eh_surveys"}]
  end
end
