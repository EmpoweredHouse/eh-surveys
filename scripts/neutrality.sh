#!/usr/bin/env bash
# Client-neutrality gate. This repository is public and derives from a client
# engagement that must not be identifiable in it.
#
# The denylist of names lives OUTSIDE this repository, so the repository never
# contains the very strings it checks for. Point NEUTRALITY_DENYLIST at a file
# of one term per line; blank lines and # comments are ignored.
#
# Optional: with none configured this runs the identifier-scheme half alone and
# says so, rather than failing (`docs/adr/0034`).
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
  # `|| [ -n "$term" ]` because `read` returns non-zero on a final line with no
  # trailing newline, which would silently drop the last name. The denylist
  # lives outside this repository, so nobody here can see whether it ends in one.
  # Counted, because a configured denylist that yields no term greps nothing
  # and would otherwise print "clean" — the same shape as a full run. No
  # denylist at all is a decision (`docs/adr/0034`); an empty one is a broken
  # configuration by somebody who meant names to be checked, so it fails.
  terms=0
  while IFS= read -r term || [ -n "$term" ]; do
    case "$term" in '' | \#*) continue ;; esac
    terms=$((terms + 1))
    # -F: a term is a literal name, not a pattern. Without it, any name
    # containing a regular-expression metacharacter — `+`, `.`, `(` — is read
    # as a pattern and stops matching the text it is meant to catch.
    hits=$(filelist | xargs -0 grep -nlI -i -F -e "$term" 2>/dev/null) || true
    if [ -n "$hits" ]; then
      printf 'NEUTRALITY: denylisted term present in:\n%s\n' "$hits"
      fail=1
    fi
  done < "$NEUTRALITY_DENYLIST"
  if [ "$terms" -eq 0 ]; then
    echo "NEUTRALITY: $NEUTRALITY_DENYLIST holds no term, so not one name" >&2
    echo "  was checked. Unset the variable to run the schemes alone." >&2
    fail=1
  fi
else
  # No denylist, so the structural half runs alone and says so. This gate used
  # to fail here instead, on the argument that a gate over a public repository
  # does not pass by default — and then stayed red in CI for want of a file
  # nobody was going to write, which spends the signal that makes reading CI by
  # job worth doing. `docs/adr/0034` is the decision; the mechanism below is
  # untouched, so filling the secret re-arms the name half everywhere.
  echo "NEUTRALITY: no denylist configured, so not one name was checked." >&2
  echo "  The identifier schemes above are checked on every run regardless." >&2
fi

if [ "$fail" -eq 0 ]; then echo "NEUTRALITY: clean"; fi
exit "$fail"
