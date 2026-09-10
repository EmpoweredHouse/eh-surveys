#!/usr/bin/env bash
# The optional RFC 3161 package: its own gates, plus the claim the whole verdict
# was conditional on — that it carries **no hex runtime dependency**.
#
# ADR 0030's criterion 7 was answered once, by a spike, with a report. A package
# undertaking to verify a record for as long as the record is kept needs it
# asserted on every commit: a dependency added here is a supply chain and a
# version matrix attached to a promise measured in decades, and it would be
# added by somebody solving a Tuesday problem.
#
# This is `core-only.sh`'s check with one difference: the core is allowed.
set -euo pipefail
cd "$(dirname "$0")/../packages/eh_surveys_tsa"

# Warm the build before asking anything of Mix. `mix run` writes "Compiling N
# files (.ex)" to STDOUT, which the capture below would otherwise read as part
# of the answer — an invented failure on any cold checkout, and CI is always a
# cold checkout.
mix deps.get >/dev/null
MIX_ENV=test mix compile >/dev/null

# The answer is prefixed, so that a snippet which fails to run is a red gate
# rather than an empty string reading as "no dependencies". This check must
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
  |> Enum.reject(&(elem(&1, 0) == :eh_surveys))
  |> Enum.map(&elem(&1, 0))
  |> Enum.join(",")
  |> then(&IO.write("hex-deps:" <> &1))
')

case "$answer" in
  hex-deps:) ;;
  hex-deps:*)
    echo "TSA: hex runtime dependencies present: ${answer#hex-deps:}"
    exit 1
    ;;
  *)
    echo "TSA: could not read the dependency list; got: $answer"
    exit 1
    ;;
esac

# And that the core is reached by path rather than from hex, because a released
# version pinned here would be a second answer to "which core is this".
if ! MIX_ENV=test mix run --no-start --no-compile -e '
  Mix.Project.config()[:deps]
  |> Enum.find(&(elem(&1, 0) == :eh_surveys))
  |> then(fn
    {:eh_surveys, opts} when is_list(opts) -> if Keyword.has_key?(opts, :path), do: :ok, else: exit({:shutdown, 1})
    _ -> exit({:shutdown, 1})
  end)
' >/dev/null 2>&1; then
  echo "TSA: the core is not a path dependency"
  exit 1
fi

echo "TSA: no hex runtime dependencies declared"
MIX_ENV=test mix gates
echo "TSA: clean"
