#!/usr/bin/env bash
# What CI says about a branch, job by job.
#
# `docs/traps.md` 1: `M29` was closed reporting every gate green on the strength
# of local runs while `main` was red on four jobs. The check that would have
# caught it is two commands and one act of reading, and the reading is where it
# goes wrong — a run's own `conclusion` is `success` while a job inside it is
# `failure` if that job was not required, and a red job is a red gate whatever
# the run says about itself.
#
# So this reads the jobs and exits on them. It is not one of the gates: it runs
# no code and proves nothing about this tree — it reports what GitHub did with
# it, which is the half of the closing checklist a local run cannot reach.
set -euo pipefail
cd "$(dirname "$0")/.."

branch=${1:-main}

if ! command -v gh >/dev/null 2>&1; then
  echo "CI: gh is not installed, so nothing was read — and an unread CI is not a green one." >&2
  exit 1
fi

# The newest run **of this repository's workflow**, not the newest run of any
# workflow. `gh run list --limit 1` answers the second, so a scheduled or
# release workflow finishing after the gates would be the thing reported — and
# "every job green" about the wrong run is the M29 failure with extra steps.
#
# There is one workflow, so the assumption is asserted rather than trusted: a
# second one means this script has to be taught about it, and finding that out
# from a red script beats finding it out from a green one.
# `find` rather than a glob: a pattern matching nothing is a non-zero `ls`
# inside a command substitution, and under `set -e` that ends the script with
# no output at all — trap 5, met while writing this.
workflow_files=$(find .github/workflows -maxdepth 1 \( -name '*.yml' -o -name '*.yaml' \) | sort)
workflows=$(printf '%s' "$workflow_files" | grep -c . || true)

if [ "$workflows" != "1" ]; then
  echo "CI: .github/workflows holds $workflows workflows and this script reads one." >&2
  echo "CI:   Name the ones that gate a merge here, or it reports on whichever ran last." >&2
  exit 1
fi

workflow_file=$(basename "$workflow_files")

run=$(gh run list --branch "$branch" --workflow "$workflow_file" --limit 1 \
  --json databaseId,headSha,status,workflowName \
  --jq '.[] | "\(.databaseId) \(.headSha) \(.status) \(.workflowName)"')

if [ -z "$run" ]; then
  echo "CI: no run on '$branch'. A branch CI has not seen is not a branch CI has passed." >&2
  exit 1
fi

read -r id sha status workflow <<<"$run"
printf 'CI: %s on %s, run %s at %s\n' "$workflow" "$branch" "$id" "${sha:0:7}"

# The newest run is not necessarily a run about what is on the branch now. Push
# a commit, ask before CI has started, and the answer is the previous run —
# green, and about code that is no longer there. That is the M29 failure with a
# script in front of it, so the head is read from the remote and has to match.
head=$(git ls-remote origin "refs/heads/$branch" | cut -f1)

if [ -z "$head" ]; then
  echo "CI: '$branch' is not on origin, so this says nothing about what is pushed." >&2
  exit 1
fi

if [ "$sha" != "$head" ]; then
  printf 'CI: that run is for %s and %s is at %s on origin.\n' \
    "${sha:0:7}" "$branch" "${head:0:7}" >&2
  echo "CI:   CI has not answered about the head yet." >&2
  exit 1
fi

# One line per job, and the exit code counts the ones that are not `success`.
# `skipped` counts too: a job that did not run is a gate that did not run, and
# the point of reading jobs rather than the run is that the run hides both.
jobs=$(gh run view "$id" --json jobs --jq '.jobs[] | "\(.conclusion // .status)\t\(.name)"')

# A run with no jobs is not a run with no red jobs. Without this the count below
# reads the one empty line `printf` writes for an empty string and reports a job
# that does not exist.
if [ -z "$jobs" ]; then
  echo "CI: run $id lists no jobs at all, which is not an answer about $branch." >&2
  exit 1
fi

printf '%s\n' "$jobs" | while IFS=$'\t' read -r conclusion name; do
  printf 'CI:   %-12s %s\n' "$conclusion" "$name"
done

red=$(printf '%s\n' "$jobs" | grep -cv '^success' || true)

if [ "$status" != "completed" ]; then
  echo "CI: the run is $status, so this is not an answer yet." >&2
  exit 1
fi

if [ "$red" -ne 0 ]; then
  echo "CI: $red job(s) not green on $branch." >&2
  exit 1
fi

echo "CI: every job green on $branch."
