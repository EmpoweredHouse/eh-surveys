#!/usr/bin/env bash
# During phase 0 the conformance corpus MUST be red, and red for the right
# reason. Asserting that is stronger than tolerating a failure: if someone
# deletes the vectors, or the loader silently finds nothing, this goes red too.
#
# M11 replaces the Elixir half of this with an assertion that it is GREEN.
#
# The reference runner in a second language is NOT run here. It can never go
# green — nothing is implemented on that side and nothing will be (docs/adr/0006)
# — and a suite that cannot pass is documentation wearing a test's clothes. It
# teaches a reader to expect red, which is the habit this gate exists to prevent.
# It stays in the tree, run by hand; see spec/vectors/runners-js/README.md.
set -uo pipefail
cd "$(dirname "$0")/.."

fail=0
expect_red() {
  local name="$1"; shift
  local out status
  out=$("$@" 2>&1); status=$?
  if [ "$status" -eq 0 ]; then
    echo "EXPECTED-RED: $name passed, but nothing is implemented yet."
    echo "  Either the corpus is not being executed, or a milestone closed"
    echo "  without updating this gate. Both are defects."
    fail=1
  elif case "$out" in *"not implemented"*) false ;; *) true ;; esac; then
    # No pipe here on purpose: `printf ... | grep -q` is a trap under pipefail,
    # because grep exits on its first match, printf takes SIGPIPE, and the
    # pipeline reports failure precisely when the phrase WAS found.
    echo "EXPECTED-RED: $name failed for the wrong reason:"
    printf '%s\n' "$out" | tail -20
    fail=1
  else
    echo "EXPECTED-RED: $name is red, and names the unimplemented function. Good."
  fi
}

expect_red "elixir conformance" env MIX_ENV=test sh -c \
  'cd packages/eh_surveys && mix test --only conformance'

# and the corpus must not be empty, independently of either runner
n=$(find spec/vectors/v1 -name '*.json' | wc -l | tr -d ' ')
if [ "$n" -lt 50 ]; then
  echo "EXPECTED-RED: only $n vectors found; the corpus looks truncated."
  fail=1
else
  echo "EXPECTED-RED: $n vectors present."
fi
exit "$fail"
