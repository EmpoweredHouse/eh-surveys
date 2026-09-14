defmodule EhSurveysWeb.MixProject do
  use Mix.Project

  @source_url "https://github.com/EmpoweredHouse/eh-surveys"

  def project do
    [
      app: :eh_surveys_web,
      version: "0.1.0",
      elixir: "~> 1.16",
      elixirc_options: [warnings_as_errors: true],
      elixirc_paths: elixirc_paths(Mix.env()),
      deps: deps(),
      aliases: [
        gates: [
          "format --check-formatted",
          "compile --warnings-as-errors",
          "credo --strict",
          "test --warnings-as-errors",
          "dialyzer"
        ]
      ],
      preferred_cli_env: [gates: :test],
      dialyzer: dialyzer(),
      description: "Optional JSON API for eh_surveys: a Plug router the host mounts.",
      package: [
        licenses: ["Apache-2.0"],
        links: %{
          "GitHub" => @source_url,
          "Changelog" => @source_url <> "/blob/main/CHANGELOG.md"
        },
        files: ~w(lib mix.exs README.md LICENSE)
      ]
    ]
  end

  # No endpoint, no acceptor, no socket and no pool. This package ships a
  # router the host mounts inside its own endpoint (ADR 0019), so the library
  # still starts nothing.
  def application, do: [extra_applications: [:logger]]

  # The core's in-memory store and its chat channel are compiled into this
  # package's test build rather than copied into it. They are the second
  # implementation of `EhSurveys.Store` and the one real
  # `EhSurveys.Channel` — a copy would be a third thing to keep in step, and
  # the point of testing this router is that it runs the same domain the core's
  # own tests run.
  defp elixirc_paths(:test), do: ["lib", "test/support", core_support()]
  defp elixirc_paths(_env), do: ["lib"]

  defp core_support, do: Path.expand("../eh_surveys/test/support", __DIR__)

  defp deps do
    [
      eh_surveys(),
      {:plug, "~> 1.15"},
      {:jason, "~> 1.4"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false}
    ]
  end

  # The same flags the core and the PostgreSQL package use. This one turns a
  # host's request into a call and a result into a status code, and a mapping
  # that cannot return what its specification promises is exactly the defect
  # a reader would not see.
  defp dialyzer do
    [
      # The test build compiles this package's own test support into the app,
      # and Dialyzer analyses what is built — so ExUnit has to be in the PLT or
      # a case template reads as a call to a function that does not exist.
      plt_add_apps: [:ex_unit],
      plt_local_path: "priv/plts",
      plt_core_path: "priv/plts",
      flags: [:error_handling, :extra_return, :missing_return, :unmatched_returns]
    ]
  end

  # The sibling dependency, resolved two ways, because hex will not take a path.
  #
  # `mix hex.build` **drops** a path dependency — it says so in a note rather
  # than an error — so a package published as this repository builds it would
  # declare no dependency on `eh_surveys` at all, and a consumer's
  # `mix deps.get` would fetch something that cannot compile. Adding a version
  # requirement beside the path does not rescue it; hex excludes it either way.
  #
  # So: the path by default, which is what every gate and every developer in
  # this repository needs, and the version requirement under
  # `EH_SURVEYS_PUBLISH`. What makes that safe is not the default but the gate —
  # `scripts/adopt.sh` builds with the variable set and **reads the dependency
  # back out of the built metadata**, so a package about to be published
  # without its only dependency is a red build rather than a permanent mistake.
  defp eh_surveys do
    if System.get_env("EH_SURVEYS_PUBLISH") do
      {:eh_surveys, "~> 0.1"}
    else
      {:eh_surveys, path: "../eh_surveys"}
    end
  end
end
