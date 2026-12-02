defmodule EhSurveysPostgres.MixProject do
  use Mix.Project

  @source_url "https://github.com/EmpoweredHouse/eh-surveys"

  def project do
    [
      app: :eh_surveys_postgres,
      version: "0.1.0",
      elixir: "~> 1.16",
      elixirc_options: [warnings_as_errors: true],
      deps: deps(),
      aliases: [
        gates: [
          "format --check-formatted",
          "compile --warnings-as-errors",
          "credo --strict",
          # `coveralls` rather than `test`, and the flag stays: a coverage run
          # that dropped `--warnings-as-errors` would trade one guard for
          # another rather than adding one. The floor is in coveralls.json.
          "coveralls --warnings-as-errors",
          "dialyzer"
        ]
      ],
      test_coverage: [tool: ExCoveralls],
      preferred_cli_env: [coveralls: :test, "coveralls.html": :test, gates: :test],
      dialyzer: dialyzer(),
      description: "Optional PostgreSQL persistence for eh_surveys.",
      package: [
        licenses: ["Apache-2.0"],
        links: %{
          "GitHub" => @source_url,
          "Changelog" => @source_url <> "/blob/main/CHANGELOG.md"
        },
        # `priv/sql` and not `priv`. Dialyzer keeps its PLTs in
        # `priv/plts` — seven megabytes of machine-specific build output that
        # `mix hex.build` packaged happily, because it packages what is on disk
        # and `.gitignore` is not its business.
        files: ~w(lib priv/sql mix.exs README.md LICENSE)
      ]
    ]
  end

  # No application callback, Repo or connection pool is started by this package.
  def application, do: [extra_applications: [:logger]]

  defp deps do
    [
      eh_surveys(),
      # Test-only, and `env: :test` so that its fixtures and its record builder
      # come with it. `M30`'s proof proper is that a token **stored here** still
      # verifies years later and that a re-stamp is an append the triggers
      # permit — a claim about the two halves agreeing, which can only be
      # asserted where both are. The database is the harder half to arrange, so
      # it is asserted here rather than there; nothing in this package's own
      # code refers to it, which `mix compile` in any other environment shows.
      {:eh_surveys_tsa, path: "../eh_surveys_tsa", only: :test, env: :test, runtime: false},
      {:ecto_sql, "~> 3.14"},
      # Not called directly, and declared only for its floor: ecto_sql 3.14.0
      # accepts any ecto 3.14.x, and those before 3.14.3 carry an advisory
      # (EEF-CVE-2026-118391). A range this package publishes does not offer it.
      {:ecto, "~> 3.14 and >= 3.14.3"},
      # The same reason: 0.22.0 to 0.22.3 carry EEF-CVE-2026-32687,
      # EEF-CVE-2026-58225 or EEF-CVE-2026-66838.
      {:postgrex, "~> 0.22 and >= 0.22.4"},
      {:jason, "~> 1.4"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      # Test-only and not a runtime dependency, which is what exempts it from
      # this package's no-supply-chain claim — trap 6: `:only` is not the
      # exemption, absence from `:prod` is.
      {:excoveralls, "~> 0.18", only: :test, runtime: false}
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
