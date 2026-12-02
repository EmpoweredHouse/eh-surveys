#!/usr/bin/env bash
# The guides gate.
#
# `M31` settled that an example is **run**, not read, because a claim nothing
# runs has already drifted. Every word of that applies to a code block in a
# guide — and a guide is prose, which cannot be run. So the blocks are.
#
# Every ```elixir fence in a guide is extracted, in order, and executed against
# **the core alone**, in the environment a reader has. That is half the point: a
# guide that cannot be written against a package with no runtime dependencies
# is a guide about somebody's deployment, and `examples/` is where those are.
#
# The extraction preserves line numbers — every line outside a fence becomes a
# blank line — so a failure at `getting-started.md.exs:74` is at
# `guides/getting-started.md:74`, and a reader does not have to count.
set -euo pipefail
cd "$(dirname "$0")/.."

root=$(pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Warm the build before anything is captured, and discard what that prints.
#
# `mix run` compiles the project **and its dependencies** first, and a cold
# checkout is where that happens — on CI, always. One of the core's dev
# dependencies emits a compiler warning of its own while building, which the
# `warning:` check below then read as the guide's. Locally it never appeared,
# because everything was already compiled. That is traps 1 and 4 a second
# time: green here, red there, in a gate.
#
# So the build is warmed here and every guide is then run with `--no-compile`,
# which means the only diagnostics the capture can contain are the script's.
# `core-only.sh` warms for a neighbouring reason: `mix run` writes "Compiling N
# files (.ex)" to stdout, and a capture that reads it as an answer is an
# invented failure on any fresh clone.
(cd "$root/packages/eh_surveys" && mix deps.get && MIX_ENV=dev mix compile) >/dev/null 2>&1

# guide : the fewest executed ```elixir fences it may have : the most
# ```elixir fences it may leave unexecuted.
#
# Both numbers, not one. A ceiling on unexecuted blocks alone is satisfied by
# deleting the code; a floor on executed ones alone is satisfied by moving it.
# This is traps 5 and 8 a third time, after `examples.sh`'s marker line:
# prose can relabel a fence and nothing notices unless something counts.
GUIDES="getting-started:6:2 choosing-a-level:6:2 running-verification:4:3 producing-a-document:4:2 an-event-log-host:6:0"

say() { printf 'GUIDES: %s\n' "$1"; }

for entry in $GUIDES; do
  name=${entry%%:*}
  rest=${entry#*:}
  floor=${rest%%:*}
  ceiling=${rest##*:}
  guide="guides/$name.md"

  if [ ! -f "$guide" ]; then
    say "$name is named here and is not in guides/"
    exit 1
  fi

  # An opening fence is ```<language>; a closing one is bare. Only a bare
  # ```elixir is executed — ```elixir anything-else highlights the same in a
  # browser and is the way a guide says "this one cannot run here".
  executed=$(grep -cE '^```elixir$' "$guide" || true)
  illustrative=$(grep -cE '^```elixir .+$' "$guide" || true)

  if [ "$executed" -lt "$floor" ]; then
    say "$name: $executed executed elixir blocks, and this gate requires $floor"
    exit 1
  fi

  if [ "$illustrative" -gt "$ceiling" ]; then
    say "$name: $illustrative unexecuted elixir blocks, and this gate allows $ceiling"
    exit 1
  fi

  script="$work/$name.md.exs"
  awk '
    /^```elixir$/ { inside = 1; print ""; next }
    /^```$/       { if (inside) { inside = 0; print ""; next } }
                  { if (inside) print; else print "" }
  ' "$guide" > "$script"

  if ! grep -q '[^[:space:]]' "$script"; then
    say "$name: nothing was extracted, so nothing was checked"
    exit 1
  fi

  # `MIX_ENV=dev`, explicitly, and never `:test`. The core's `elixirc_paths`
  # adds `test/support` in `:test` only, so a guide written against `:test`
  # could use `EhSurveys.MemoryStore` or `EhSurveys.TestDefinition` — modules
  # that are `@moduledoc false` and ship to nobody — and this gate would report
  # all green while every reader got "module is not available". `:test` is
  # strictly more than a reader has, and a gate that runs in more than a reader
  # has is checking something else. Dev is also where protocols are
  # consolidated, which is what a reader's build does.
  #
  # No optional package is on this path either, which is what makes a guide
  # reaching for one a red gate rather than a paragraph somebody notices.
  #
  # stderr is kept, because a `defmodule` a guide hands a reader compiles
  # without running its bodies — an undefined call inside one is a *warning*,
  # and a warning in a guide is a guide that does not work.
  output=$(cd "$root/packages/eh_surveys" && MIX_ENV=dev mix run --no-compile "$script" 2>&1) || {
    say "$name: the guide's own code failed. Line numbers are the guide's."
    printf '%s\n' "$output"
    exit 1
  }

  if printf '%s\n' "$output" | grep -qE '(^|[^a-z])warning:'; then
    say "$name: the guide's code compiles with a warning."
    printf '%s\n' "$output"
    exit 1
  fi

  say "$name: $executed blocks executed, $illustrative left unexecuted (at most $ceiling)"
done

say "all green."
