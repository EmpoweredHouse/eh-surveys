#!/usr/bin/env bash
# Prove the zero-cost claim: the core package builds and its whole suite passes
# with no optional package present. A failure here is a layering defect — an
# optional module leaked into a core code path.
set -euo pipefail
cd "$(dirname "$0")/../packages/eh_surveys"

runtime=$(mix run -e '
  Mix.Project.config()[:deps]
  |> Enum.reject(fn d ->
    opts = case d do
      {_, o} when is_list(o) -> o
      {_, _, o} when is_list(o) -> o
      _ -> []
    end
    Keyword.get(opts, :runtime) == false or Keyword.has_key?(opts, :only)
  end)
  |> Enum.map(&elem(&1, 0))
  |> Enum.join(",")
  |> IO.write()
' 2>/dev/null)

if [ -n "$runtime" ]; then
  echo "CORE-ONLY: runtime dependencies present: $runtime"
  exit 1
fi

echo "CORE-ONLY: no runtime dependencies declared"
MIX_ENV=test mix test
echo "CORE-ONLY: clean"
