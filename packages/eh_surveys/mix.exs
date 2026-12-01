defmodule EhSurveys.MixProject do
  use Mix.Project

  @version "0.1.0"
  @source_url "https://github.com/EmpoweredHouse/eh-surveys"

  def project do
    [
      app: :eh_surveys,
      version: @version,
      elixir: "~> 1.16",
      elixirc_options: [warnings_as_errors: true],
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      elixirc_paths: elixirc_paths(Mix.env()),
      # Protocol consolidation is what makes `EhSurveys.FieldType` dispatch fast,
      # and it runs after the application is compiled — so an implementation
      # defined inside a test file arrives too late to be seen. Consolidation is
      # therefore off in `:test` only, which is what lets the suite prove the
      # claim that matters: a host adds a field type with a struct and a
      # `defimpl` in its own code, and nothing in this library is told about it.
      consolidate_protocols: Mix.env() != :test,
      aliases: aliases(),
      test_coverage: [tool: ExCoveralls],
      preferred_cli_env: [coveralls: :test, "coveralls.html": :test, gates: :test],
      dialyzer: dialyzer(),
      description: description(),
      package: package(),
      docs: docs(),
      name: "eh_surveys",
      source_url: @source_url
    ]
  end

  # A library, not an application. Nothing is started on our behalf; a host adds
  # what it needs to its own supervision tree.
  # `:crypto` is an OTP application, not a dependency: the definition checksum
  # and the record digest are SHA-256, and the core-only gate stays green.
  def application do
    [extra_applications: [:logger, :crypto]]
  end

  # RUNTIME DEPENDENCIES MUST STAY EMPTY. See the plan's zero-cost claim: the
  # core builds and its full suite passes with no optional package present.
  # Everything below is dev/test only and is asserted by the ci-core-only job.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      # test-only: reading the shared conformance corpus. Not a runtime dependency;
      # the core-only gate asserts the runtime list stays empty.
      {:jason, "~> 1.4", only: [:dev, :test]},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false},
      {:excoveralls, "~> 0.18", only: :test, runtime: false},
      {:stream_data, "~> 1.1", only: [:dev, :test], runtime: false}
    ]
  end

  defp aliases do
    [
      gates: [
        "format --check-formatted",
        "compile --warnings-as-errors",
        "credo --strict",
        # The flag the three optional packages carry on this line, and this
        # one did not: `compile --warnings-as-errors` above compiles `lib`
        # and `test/support`, never the `_test.exs` files, so a warning in
        # the suite itself passed every gate. Found reviewing `M51`.
        "coveralls --warnings-as-errors",
        "dialyzer"
      ]
    ]
  end

  defp dialyzer do
    [
      plt_add_apps: [:mix],
      plt_local_path: "priv/plts",
      plt_core_path: "priv/plts",
      flags: [:error_handling, :extra_return, :missing_return, :unmatched_returns]
    ]
  end

  defp description do
    "Surveys and forms with branching, immutable versioning and an optional evidence tier."
  end

  # `files` names what goes in the tarball, and hex refuses to build when one of
  # them is absent — which is how `M34` found that this list had named a
  # `CHANGELOG.md` that was never here. There is one changelog and it is at the
  # repository root, because four packages versioned together have one set of
  # changes; it is **linked** rather than shipped. `LICENSE` is shipped, in
  # every package, because a tarball claiming Apache-2.0 and carrying no licence
  # text is a defect rather than an untidiness.
  defp package do
    [
      licenses: ["Apache-2.0"],
      links: %{
        "GitHub" => @source_url,
        "Changelog" => @source_url <> "/blob/main/CHANGELOG.md"
      },
      files: ~w(lib mix.exs README.md LICENSE)
    ]
  end

  # The guides live at the repository root, beside `examples/`, because they are
  # written for a host rather than for whoever maintains this — and `docs/` is
  # this project's reasoning about itself. `ex_doc` reads them from there, so
  # `mix hex.publish docs` renders them onto hexdocs; they are deliberately not
  # in `package.files`, because hex packages only what is under the project root
  # and moving the guides inside one package would make them that package's.
  defp docs do
    [
      main: "readme",
      extras: [
        "README.md",
        "../../guides/getting-started.md": [title: "Getting started"],
        "../../guides/choosing-a-level.md": [title: "Choosing a level"],
        "../../guides/running-verification.md": [title: "Running verification"],
        "../../guides/producing-a-document.md": [title: "Producing a document"],
        "../../guides/an-event-log-host.md": [title: "An event-log host"]
      ],
      groups_for_extras: [Guides: ~r{guides/}]
    ]
  end
end
