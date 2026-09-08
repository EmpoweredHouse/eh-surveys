#!/usr/bin/env bash
# The conformance corpus runs, and both halves are green.
#
# Asserting the state of each half separately is stronger than running the
# suite and tolerating whatever comes out: if the vectors vanish, if the loader
# silently finds nothing, or if one half stops being executed, the build goes
# red rather than quietly proving less than it did yesterday.
#
#   canon (53 vectors) — GREEN since M11 implemented the encoder
#   flow  (30 vectors) — GREEN since M13 implemented the graph and the evaluator
#
# Neither half is allowed to be red for any reason. Until M13 this gate also
# asserted that the flow half was red *for the right reason*, which is the only
# honest way to run a suite nothing implements yet; that scaffolding is gone
# with the thing it described.
set -uo pipefail
cd "$(dirname "$0")/.."

fail=0

# Guarded: this gate's whole job is to make red mean something, and the
# messages below must never fire for an environment problem.
if ! cd packages/eh_surveys; then
  echo "CONFORMANCE: cannot enter packages/eh_surveys."
  exit 1
fi

if ! MIX_ENV=test mix compile >/dev/null; then
  echo "CONFORMANCE: the suite could not be built, so nothing was asserted."
  echo "  Run 'mix deps.get' and look at the compile output. This is not a"
  echo "  statement about the corpus."
  exit 1
fi

for half in canon flow; do
  echo "CONFORMANCE: $half must be green."

  # `--only` exits non-zero when it selects nothing, so a half that stopped
  # being executed fails here rather than passing vacuously.
  if ! MIX_ENV=test mix test --only "$half"; then
    echo "CONFORMANCE: the $half corpus is red, and it built and ran."
    echo "  The specification is frozen and the corpus is frozen, so this is"
    echo "  the implementation's problem: a vector is never edited, and"
    echo "  reopening a specification takes an ADR. See CLAUDE.md."
    fail=1
  fi
done

cd ../..

# And each half must be the size it was frozen at, independently of the runner.
# M15 may add vectors for the clauses spec/vectors/coverage.md reports as gaps;
# nothing may ever remove one.
check_size() {
  half="$1"
  least="$2"
  found=$(find "spec/vectors/v1/$half" -name '*.json' | wc -l | tr -d ' ')

  if [ "$found" -lt "$least" ]; then
    echo "CONFORMANCE: $found $half vectors found, and the frozen corpus has $least."
    fail=1
  else
    echo "CONFORMANCE: $found $half vectors present."
  fi
}

check_size canon 53
check_size flow 30

exit "$fail"
