defmodule M29Spike.MixProject do
  use Mix.Project

  # A spike, not a package. It is deliberately outside `packages/`, is never
  # published, and `mix gates` does not run here — `docs/milestones/M29`'s
  # "Where the spike lives" says why, and says it out loud so that a reader
  # does not infer from a green build that this ships.
  #
  # `deps` is empty of hex packages on purpose: the criteria this spike answers
  # are only worth answering under the core's own constraint, which is zero
  # runtime dependencies at every assurance level.
  def project do
    [
      app: :m29_spike,
      version: "0.0.0",
      elixir: "~> 1.18",
      start_permanent: false,
      deps: deps(),
      elixirc_paths: elixirc_paths(Mix.env())
    ]
  end

  def application do
    # `inets` and `ssl` are here for one thing only: the single interoperability
    # request in `mix spike.interop`. The verification path uses neither.
    [extra_applications: [:crypto, :public_key, :inets, :ssl]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [{:eh_surveys, path: "../../packages/eh_surveys"}]
  end
end
