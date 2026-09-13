#!/usr/bin/env bash
# The examples gate.
#
# An example is run, not read. `examples/README.md` has claimed since the day it
# was written that all of them are "executed in CI", and an example nobody runs is
# documentation that has already drifted — so this script runs the literal
# command that file tells a reader to type, and a green build means a stranger
# typing it gets what the document promised.
#
# It also holds the one invariant in CLAUDE.md that no other gate reads:
# **nothing in `packages/` may depend on `examples/`.** That is the invariant
# M31 is most likely to break, and it was settled by argument alone until this
# script.
set -euo pipefail
cd "$(dirname "$0")/.."

fail=0

# Each example, and the number of checks its demo must make. The floors live
# here rather than in the example for the reason traps 5 and 8 both cost a day:
# an assertion that quietly stopped comparing anything looks exactly like a
# passing one unless something counts. Lowering one is then a
# diff in a gate whose only job is to be unfoolable, not a quiet edit in a demo.
EXAMPLES="plain:13 branching:23 headless:26 kiosk:28 studio:30"

# Which examples need a database. The first two need nothing at all, which is
# the zero-dependency claim made physical and is why they are first.
NEEDS_DATABASE="headless kiosk studio"

say() { printf 'EXAMPLES: %s\n' "$1"; }

# ---------------------------------------------------------------------------
# 1. The invariant.
#
# A path dependency is the only door: a package cannot call an example's code
# without declaring one, because each package is built from its own directory
# with only its own declared dependencies — which core-only.sh, web.sh,
# postgres.sh and tsa.sh each already prove for one package. So the check is on
# the declaration, plus a grep for the namespaces in case somebody finds a door
# nobody has thought of yet.
# ---------------------------------------------------------------------------
for mixfile in packages/*/mix.exs; do
  # Every `path:` dependency must be a sibling package: `../<name>`, with
  # `packages/<name>/mix.exs` there. Stricter than "resolves inside packages/",
  # and deliberately so — it is the only shape a package's dependency has, and
  # it can be checked without the directory existing.
  #
  # Two things here were wrong until CI said so, and both were invisible on a
  # warm checkout. `path: *"` matched **`plt_local_path: "priv/plts"`**, because
  # the key is a suffix of it, so the gate spent its whole life checking the
  # dialyzer's PLT directory. And resolving with `cd` made a path that does not
  # exist indistinguishable from one outside the tree — `priv/plts` exists the
  # moment dialyzer has run once and does not exist on a fresh clone, so the
  # same script passed here and failed there. Traps 3 and 4, in a gate.
  while IFS= read -r target; do
    [ -n "$target" ] || continue
    case "$target" in
      ../*/* | ../.. | /*)
        say "$mixfile declares a path dependency that is not a sibling package: $target"
        fail=1
        continue
        ;;
      ../*) ;;
      *)
        say "$mixfile declares a path dependency outside packages/: $target"
        fail=1
        continue
        ;;
    esac

    if [ ! -f "packages/${target#../}/mix.exs" ]; then
      say "$mixfile declares a path dependency on a package that is not there: $target"
      fail=1
    fi
  done < <(grep -oE '(^|[^A-Za-z0-9_])path: *"[^"]+"' "$mixfile" |
    sed -E 's/.*path: *"([^"]+)"/\1/')
done

# The examples' module namespaces, which no package may name. `Plain.`,
# `Branching.`, `Kiosk.` and `Headless.` are deliberately distinctive at the top
# level so that this grep is unambiguous.
#
# `--others --exclude-standard` as well as the tracked files, because the moment
# this gate exists to catch is while somebody is still writing the file — which
# is exactly when it is untracked. Reading `git ls-files` alone reported all
# green over a package file naming `Kiosk.Form`, which is a gate that checks
# nothing at the only time it matters.
namespaces='(^|[^A-Za-z0-9_.])(Plain|Branching|Kiosk|Headless|Studio)\.[A-Z]'
hits=$(git ls-files -z --cached --others --exclude-standard \
  'packages/*.ex' 'packages/*.exs' 'packages/*/mix.exs' 2>/dev/null |
  xargs -0 grep -nE -e "$namespaces" -- 2>/dev/null) || true
if [ -n "$hits" ]; then
  say "a package names an example's module:"
  printf '%s\n' "$hits"
  fail=1
fi

# Nothing under examples/ is published. Hex requires a `package:` key, so its
# absence is the check, and it is checked rather than trusted because adding one
# is how an example acquires the compatibility promise ADR 0016 refused to ship.
for mixfile in examples/*/mix.exs; do
  [ -e "$mixfile" ] || continue
  if grep -qE '^\s*package:' "$mixfile"; then
    say "$mixfile declares a hex package; nothing under examples/ is published"
    fail=1
  fi
done

# ---------------------------------------------------------------------------
# 2. The one markup hazard a test cannot reproduce.
#
# `phx-value-value` is overwritten by the browser. LiveView's `extractMeta`
# collects every `phx-value-*` attribute and then assigns `meta.value =
# el.value` for any non-form element whose `value` property is defined — which
# is most of them, not only `<button>` — so the browser sends `""` where the
# markup plainly says otherwise. `Phoenix.LiveViewTest` does **not** reproduce
# it: `render_click/1` reads the attributes and sends what they say, so the
# test clicking that exact element passes while the screen is unusable.
# `examples/kiosk` shipped exactly this from M31 until M43: every boolean,
# consent and select_one question unanswerable in a browser, under 28 green
# tests. Trap 110.
#
# So it is refused statically, across the whole tree. A prohibition rather
# than a count, for the reason CLAUDE.md gives docs.sh: there is no permitted
# number of these. Whole-tree rather than examples-only because no part of this
# repository has a reason to write it, and a rule with a carve-out is a rule
# somebody finds the edge of — a caller who believes they need it on an element
# the browser leaves alone argues that in an ADR.
#
# `--others --exclude-standard` for the reason the namespace grep above gives:
# the moment this exists to catch is while somebody is still writing the file.
# The `=` is what makes the pattern the attribute rather than the prose, so the
# comments that document the trap — six of them, this one included — do not
# trip it.
#
# `-e` and `--` because git will happily track a file whose name begins with a
# dash, and `grep -n 'pat' -x.ex` reads `-x` as whole-line-match rather than as
# a file: the one file nobody would notice is the one that would never be
# scanned. The namespace grep above takes the same guard for the same reason.
overwritten=$(git ls-files -z --cached --others --exclude-standard \
  '*.ex' '*.exs' '*.heex' 2>/dev/null |
  xargs -0 grep -n -e 'phx-value-value=' -- 2>/dev/null) || true
if [ -n "$overwritten" ]; then
  say "phx-value-value is overwritten with \"\" by the browser, and Phoenix.LiveViewTest"
  say "does not reproduce it — the test passes and the screen does not work."
  say "Put the value in the element's own value attribute. See docs/traps.md, trap 110."
  printf '%s\n' "$overwritten"
  fail=1
fi

# ---------------------------------------------------------------------------
# 3. Text a reader cannot read.
#
# M49's second review measured white on the dark theme's light-blue accent at
# 2.52:1 against the 4.5:1 WCAG 2.2 SC 1.4.3 asks for, on a control that had
# been that way since it was written and under a green suite. The fix is in;
# what held it until M50 was a comment in two stylesheets carrying numbers
# nobody computed again.
#
# A contrast ratio is arithmetic over two declared colours, so unlike the rest
# of this class — the browser-shaped defects docs/adr/0016 accepts and M46 and
# M49 both paid for — it needs no browser, no Node and no headless Chrome. That
# is the whole reason it is gateable here: the cheap check is the real one.
#
# It lives with the static checks rather than with the runs because it is one,
# and it is here rather than in docs.sh for M46's reason: this is the gate whose
# subject is the examples, and all three style blocks in the tree are theirs.
# The script states its model and its limits in its own header; it is one
# success criterion and not an accessibility audit.
# ---------------------------------------------------------------------------
if ! python3 scripts/contrast-check.py; then
  say "a text pair above is below the contrast a reader needs, or is written in"
  say "a form scripts/contrast-check.py cannot read. Its header says what it models."
  fail=1
fi

# Three different faults reach here now — a broken layering invariant, a markup
# hazard and text nobody can read — so the summary says what was refused rather
# than naming the first one and sending a reader after a `path:` dependency that
# is fine.
if [ "$fail" -ne 0 ]; then
  say "a static check above refused this tree; not running anything."
  exit 1
fi

# ---------------------------------------------------------------------------
# 4. Each example, run the way a reader runs it.
# ---------------------------------------------------------------------------
for entry in $EXAMPLES; do
  name=${entry%%:*}
  floor=${entry##*:}
  directory="examples/$name"

  if [ ! -d "$directory" ]; then
    say "$name is named here and is not in examples/"
    exit 1
  fi

  case " $NEEDS_DATABASE " in
    *" $name "*)
      : "${EH_SURVEYS_DATABASE_URL:?examples/$name needs a disposable PostgreSQL database}"
      ;;
  esac

  say "$name"
  (
    cd "$directory"
    mix deps.get >/dev/null
    mix format --check-formatted
    MIX_ENV=test mix compile --warnings-as-errors >/dev/null
    mix compile --warnings-as-errors >/dev/null
  )

  # `mix demo` is the string examples/README.md prints, run as printed. Its
  # output is searched rather than tailed, because `mix run` writes
  # "Compiling N files (.ex)" to stdout on any cold checkout and CI is always a
  # cold checkout.
  # `MIX_ENV` is unset for this one call. The workflow sets it to `test` for
  # every job, and a reader typing `mix demo` has it set to nothing — so running
  # it any other way would make the gate exercise a build the reader never gets.
  output=$(cd "$directory" && env -u MIX_ENV mix demo)
  marker=$(printf '%s\n' "$output" | grep -E '^ok - [0-9]+ checks$' || true)

  if [ -z "$marker" ]; then
    say "$name: mix demo printed no 'ok - <n> checks' line"
    printf '%s\n' "$output"
    exit 1
  fi

  made=$(printf '%s\n' "$marker" | grep -oE '[0-9]+')
  if [ "$made" -lt "$floor" ]; then
    say "$name: the demo made $made checks and this gate requires $floor"
    exit 1
  fi
  say "$name: $made checks, floor $floor"

  (cd "$directory" && mix test)
done

say "all green."
