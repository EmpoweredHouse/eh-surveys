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
          "test --warnings-as-errors"
        ]
      ],
      preferred_cli_env: [gates: :test],
      description: "Optional PostgreSQL persistence for eh_surveys.",
      package: [licenses: ["Apache-2.0"], files: ~w(lib priv mix.exs README.md)]
    ]
  end

  # No application callback, Repo or connection pool is started by this package.
  def application, do: [extra_applications: [:logger]]

  defp deps do
    [
      {:eh_surveys, path: "../eh_surveys"},
      {:ecto_sql, "~> 3.13.0"},
      {:postgrex, "~> 0.21.0"},
      {:jason, "~> 1.4"}
    ]
  end
end
