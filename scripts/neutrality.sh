#!/usr/bin/env bash
# Client-neutrality gate. This repository is public and derives from a client
# engagement that must not be identifiable in it.
#
# The denylist of names lives OUTSIDE this repository, so the repository never
# contains the very strings it checks for. Point NEUTRALITY_DENYLIST at a file
# of one term per line; blank lines and # comments are ignored.
set -uo pipefail
cd "$(dirname "$0")/.."

fail=0

# Tracked files once committed, every file before that. Never the .git dir.
filelist() {
  local tracked
  tracked=$(git ls-files 2>/dev/null | wc -l | tr -d ' ')
  if [ "${tracked:-0}" -gt 0 ]; then
    git ls-files -z
  else
    find . -type f \
      -not -path './.git/*' -not -path './_build/*' -not -path './deps/*' \
      -not -path './node_modules/*' -not -name LICENSE -print0
  fi
}

# 1. Engagement identifier schemes. Structural, so safe to hardcode here.
schemes='(^|[^A-Za-z0-9_])(EK|AGG|CTX|DEC)-[0-9]+|(^|[^A-Za-z0-9_])U-[0-9]{2}([^0-9]|$)|(^|[^A-Za-z0-9_])H[0-9]{2,3}([^A-Za-z0-9_]|$)'
hits=$(filelist | xargs -0 grep -nEI "$schemes" 2>/dev/null) || true
if [ -n "$hits" ]; then
  printf 'NEUTRALITY: engagement identifier scheme found:\n%s\n' "$hits"
  fail=1
fi

# 2. The external denylist of names, if configured.
if [ -n "${NEUTRALITY_DENYLIST:-}" ]; then
  if [ ! -r "$NEUTRALITY_DENYLIST" ]; then
    echo "NEUTRALITY: denylist not readable: $NEUTRALITY_DENYLIST" >&2
    exit 2
  fi
  while IFS= read -r term; do
    case "$term" in '' | \#*) continue ;; esac
    hits=$(filelist | xargs -0 grep -nlI -i -e "$term" 2>/dev/null) || true
    if [ -n "$hits" ]; then
      printf 'NEUTRALITY: denylisted term present in:\n%s\n' "$hits"
      fail=1
    fi
  done < "$NEUTRALITY_DENYLIST"
else
  echo "NEUTRALITY: NEUTRALITY_DENYLIST unset — scheme check only, names unchecked." >&2
fi

if [ "$fail" -eq 0 ]; then echo "NEUTRALITY: clean"; fi
exit "$fail"
