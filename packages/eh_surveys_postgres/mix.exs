defmodule EhSurveysPostgres.MixProject do
  use Mix.Project

  def project do
    [
      app: :eh_surveys_postgres,
      version: "0.1.0-dev",
      elixir: "~> 1.16",
      elixirc_options: [warnings_as_errors: true],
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
      description: "Optional PostgreSQL persistence for eh_surveys.",
      package: [licenses: ["Apache-2.0"], files: ~w(lib priv mix.exs README.md)]
    ]
  end

  # No application callback, Repo or connection pool is started by this package.
  def application, do: [extra_applications: [:logger]]

  defp deps do
    [
      {:eh_surveys, path: "../eh_surveys"},
      # Test-only, and `env: :test` so that its fixtures and its record builder
      # come with it. `M30`'s proof proper is that a token **stored here** still
      # verifies years later and that a re-stamp is an append the triggers
      # permit — a claim about the two halves agreeing, which can only be
      # asserted where both are. The database is the harder half to arrange, so
      # it is asserted here rather than there; nothing in this package's own
      # code refers to it, which `mix compile` in any other environment shows.
      {:eh_surveys_tsa, path: "../eh_surveys_tsa", only: :test, env: :test, runtime: false},
      {:ecto_sql, "~> 3.13.0"},
      {:postgrex, "~> 0.21.0"},
      {:jason, "~> 1.4"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false}
    ]
  end

  # The same flags the core uses. This package holds the SQL and the
  # transactions, so it is exactly where an unmatched return or a function that
  # cannot return what its spec promises would go unnoticed.
  defp dialyzer do
    [
      plt_local_path: "priv/plts",
      plt_core_path: "priv/plts",
      flags: [:error_handling, :extra_return, :missing_return, :unmatched_returns]
    ]
  end
end
