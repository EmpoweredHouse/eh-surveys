#!/usr/bin/env bash
# The conformance corpus runs, and each half is where it is supposed to be.
#
# Asserting the state of both halves is stronger than running the suite and
# tolerating whatever comes out: if the vectors vanish, if the loader silently
# finds nothing, or if a milestone closes without moving this gate, the build
# goes red.
#
#   canon (53 vectors) — GREEN since M11 implemented the encoder
#   flow  (30 vectors) — RED until M13 implements the evaluator
set -uo pipefail
cd "$(dirname "$0")/.."

fail=0

# Guarded: this gate's whole job is to make red mean something, and the message
# below must never fire for an environment problem.
if ! cd packages/eh_surveys; then
  echo "CONFORMANCE: cannot enter packages/eh_surveys."
  exit 1
fi

if ! MIX_ENV=test mix compile >/dev/null; then
  echo "CONFORMANCE: the suite could not be built, so nothing was asserted."
  echo "  Run `mix deps.get` and look at the compile output. This is not a"
  echo "  statement about the corpus."
  exit 1
fi

echo "CONFORMANCE: canon must be green."
if ! MIX_ENV=test mix test --only canon; then
  echo "CONFORMANCE: the canon corpus is red, and it built and ran."
  echo "  canon-v1 is frozen and the corpus is frozen, so this is the"
  echo "  implementation's problem: docs/milestones/M11 says the specification"
  echo "  is reopened only through an ADR, and a vector is never edited."
  fail=1
fi

echo "CONFORMANCE: flow must be red, and red for the right reason."
out=$(MIX_ENV=test mix test --only flow 2>&1)
status=$?

if [ "$status" -eq 0 ]; then
  echo "CONFORMANCE: the flow corpus passed, and nothing implements traversal yet."
  echo "  Either the corpus is not being executed, or M13 closed without"
  echo "  updating this gate. Both are defects."
  fail=1
elif case "$out" in *"not implemented"*) false ;; *) true ;; esac; then
  # No pipe here on purpose: `printf ... | grep -q` is a trap under pipefail,
  # because grep exits on its first match, printf takes SIGPIPE, and the
  # pipeline reports failure precisely when the phrase WAS found.
  echo "CONFORMANCE: flow is red for the wrong reason:"
  printf '%s\n' "$out" | tail -20
  fail=1
else
  echo "CONFORMANCE: flow is red, and names the unimplemented function. Good."
fi

cd ../..

# And the corpus must not be empty, independently of either runner.
n=$(find spec/vectors/v1 -name '*.json' | wc -l | tr -d ' ')
if [ "$n" -lt 50 ]; then
  echo "CONFORMANCE: only $n vectors found; the corpus looks truncated."
  fail=1
else
  echo "CONFORMANCE: $n vectors present."
fi

exit "$fail"
