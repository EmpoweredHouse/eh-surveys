defmodule Plain.MixProject do
  use Mix.Project

  # An example, not a package. There is no `package:` key here on purpose:
  # nothing under `examples/` is published, so nothing here carries a version
  # matrix or a compatibility promise. Copy the directory; do not depend on it.
  # `docs/adr/0032`.
  def project do
    [
      app: :plain,
      version: "0.0.0",
      elixir: "~> 1.16",
      elixirc_options: [warnings_as_errors: true],
      deps: deps(),
      aliases: [demo: ["run demo.exs"]]
    ]
  end

  # Nothing is started. This example has no supervision tree because it needs
  # none: a fill is pure functions over a state term.
  def application, do: [extra_applications: [:logger]]

  # One dependency, and it is the whole point of this example. `eh_surveys` has
  # no runtime dependencies at any assurance level, so this is the entire tree.
  defp deps do
    [{:eh_surveys, path: "../../packages/eh_surveys"}]
  end
end
