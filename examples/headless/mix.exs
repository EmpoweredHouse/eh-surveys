defmodule Headless.MixProject do
  use Mix.Project

  # An example, not a package: no `package:` key, nothing published, nothing in
  # `packages/` depending on it. `docs/adr/0032`.
  def project do
    [
      app: :headless,
      version: "0.0.0",
      elixir: "~> 1.16",
      elixirc_options: [warnings_as_errors: true],
      deps: deps(),
      aliases: [demo: ["run demo.exs"]]
    ]
  end

  # Unlike the first two examples, this one **starts things** — a Repo and an
  # HTTP endpoint — because that is what a host does. The library starts
  # nothing, owns no pool and mounts no server; every one of those is in
  # `Headless.Application`, where a host can see it and change it.
  def application do
    [extra_applications: [:logger, :inets], mod: {Headless.Application, []}]
  end

  defp deps do
    [
      {:eh_surveys, path: "../../packages/eh_surveys"},
      {:eh_surveys_postgres, path: "../../packages/eh_surveys_postgres"},
      {:eh_surveys_web, path: "../../packages/eh_surveys_web"},
      # The host's own: a server, a JSON codec and a database driver. None of
      # them is a dependency of the library.
      {:bandit, "~> 1.5"},
      {:jason, "~> 1.4"}
    ]
  end
end
