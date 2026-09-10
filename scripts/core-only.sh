#!/usr/bin/env bash
# Prove the zero-cost claim: the core package builds and its whole suite passes
# with no optional package present. A failure here is a layering defect — an
# optional module leaked into a core code path.
set -euo pipefail
cd "$(dirname "$0")/../packages/eh_surveys"

# Warm the build before asking anything of Mix. `mix run` writes "Compiling N
# files (.ex)" to STDOUT, which the capture below would otherwise read as if it
# were the name of a dependency — an invented failure on any cold checkout, and
# CI is always a cold checkout.
mix deps.get >/dev/null
MIX_ENV=test mix compile >/dev/null

# The answer is prefixed, so that a snippet which fails to run is a red gate
# rather than an empty string that reads as "no dependencies". This check must
# only be able to fail closed.
answer=$(MIX_ENV=test mix run --no-start --no-compile -e '
  Mix.Project.config()[:deps]
  |> Enum.reject(fn d ->
    opts = case d do
      {_, o} when is_list(o) -> o
      {_, _, o} when is_list(o) -> o
      _ -> []
    end
    # `:only` is not by itself an exemption. A dependency declared
    # `only: [:prod, :test]` ships, and reading any `:only` as "not a runtime
    # dependency" would let exactly that one through a gate whose whole job is
    # to be unfoolable. What exempts a dependency is being absent from `:prod`,
    # or `runtime: false`.
    Keyword.get(opts, :runtime) == false or
      :prod not in List.wrap(Keyword.get(opts, :only, [:prod]))
  end)
  |> Enum.map(&elem(&1, 0))
  |> Enum.join(",")
  |> then(&IO.write("runtime-deps:" <> &1))
')

case "$answer" in
  runtime-deps:) ;;
  runtime-deps:*)
    echo "CORE-ONLY: runtime dependencies present: ${answer#runtime-deps:}"
    exit 1
    ;;
  *)
    echo "CORE-ONLY: could not read the dependency list; got: $answer"
    exit 1
    ;;
esac

echo "CORE-ONLY: no runtime dependencies declared"
MIX_ENV=test mix test
echo "CORE-ONLY: clean"
