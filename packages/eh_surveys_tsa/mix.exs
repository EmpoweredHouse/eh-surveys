defmodule EhSurveysTsa.MixProject do
  use Mix.Project

  @source_url "https://github.com/EmpoweredHouse/eh-surveys"

  def project do
    [
      app: :eh_surveys_tsa,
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
      description: "Optional RFC 3161 timestamping for eh_surveys: request, verify, re-stamp.",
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

  # `:inets` and `:ssl` are declared for one thing: `EhSurveys.Tsa.Client.Httpc`,
  # the reference client a host may use instead of writing one. They are OTP
  # applications rather than dependencies, and declaring one is not this
  # library starting a process — no profile is created, no pool is opened and
  # nothing of ours is supervised (`docs/design.md` §2.1).
  #
  # The half that matters does not touch either, and that is asserted rather
  # than claimed: `EhSurveys.Tsa.OfflineTest` verifies a stored token with
  # `inets` and `ssl` **stopped**. A verification that reached the network
  # would be a verification that stops working the year the authority's web
  # server does.
  def application, do: [extra_applications: [:crypto, :public_key, :inets, :ssl]]

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_env), do: ["lib"]

  # Zero hex runtime dependencies, and `scripts/tsa.sh` is the gate that keeps
  # it that way. ADR 0030's criterion 7 was answered once by a spike's report;
  # a package promising to verify a record for thirty years needs it asserted
  # on every commit.
  defp deps do
    [
      eh_surveys(),
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      # Test-only and not a runtime dependency, which is what exempts it from
      # this package's no-supply-chain claim — trap 6: `:only` is not the
      # exemption, absence from `:prod` is.
      {:excoveralls, "~> 0.18", only: :test, runtime: false}
    ]
  end

  # The same flags the core and the other two optional packages use. This one
  # decides whether a record's proof still holds, so a function that cannot
  # return what its specification promises is the defect a reader would not
  # see.
  defp dialyzer do
    [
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
