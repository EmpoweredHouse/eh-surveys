#!/usr/bin/env bash
# The adoption test: what a consumer actually gets.
#
# Every other gate in this repository runs against the working copy, where a
# `path:` dependency resolves to a sibling directory and `test/support` is one
# `MIX_ENV` away. A consumer has none of that. They have a tarball.
#
# So this builds the four tarballs, unpacks them, and uses **only what is
# inside** — including copying `examples/plain` out of the tree and running its
# `mix demo` against the unpacked core. That an example is already a standalone
# Mix project (`docs/adr/0032`) is what makes that five minutes rather than a
# milestone of its own.
#
# It is a **gate and not an event**, and the order is the point: a tarball can
# be built and built against before anybody claims a name on a public registry,
# so the checking belongs before the one irreversible step rather than after it.
#
# **This publishes nothing.** `mix hex.publish` is the maintainer's, and
# `docs/milestones/M34` says what it does that cannot be undone.
set -euo pipefail
cd "$(dirname "$0")/.."

root=$(pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

optional="eh_surveys_postgres eh_surveys_web eh_surveys_tsa"

# The version is read out of each package's own `mix.exs` rather than written
# here — a literal would break the first time somebody drops `-dev` in
# preparation for publishing, which is precisely when this gate is meant to run.
#
# And "the four are versioned together" is a **decision** (`M34`), so it is
# asserted rather than assumed. Reading the core's version and using it to name
# every tarball, which is what this did first, fails on a diverged version with
# `mv: rename ...: No such file or directory` and nothing about versions in it.
version_of() {
  grep -oE '(@version|version:) "[^"]+"' "packages/$1/mix.exs" | head -1 | cut -d'"' -f2
}

version=$(version_of eh_surveys)

for package in $optional; do
  theirs=$(version_of "$package")
  if [ "$theirs" != "$version" ]; then
    printf 'ADOPT: %s is %s and eh_surveys is %s.\n' "$package" "$theirs" "$version"
    printf 'ADOPT:   The four packages are versioned together — one specification,\n'
    printf 'ADOPT:   one corpus, one CI run — and a combination where one is older\n'
    printf 'ADOPT:   than the others is one nothing here tests. CHANGELOG.md says so.\n'
    exit 1
  fi
done

say() { printf 'ADOPT: %s\n' "$1"; }

# ---------------------------------------------------------------------------
# 1. Build what hex would send.
#
# `EH_SURVEYS_PUBLISH` is what makes the optional packages declare a version
# requirement on the core instead of a path. Hex **drops** a path dependency and
# reports it as a note rather than an error, so a package built without this
# would publish declaring no dependency at all — a package that cannot compile,
# at a version number that can never be reused. That is the defect this gate
# exists for, and step 2 reads the dependency back out rather than trusting that
# the build was quiet.
# ---------------------------------------------------------------------------
for package in eh_surveys $optional; do
  (
    cd "packages/$package"
    rm -f "$package-$version.tar"
    EH_SURVEYS_PUBLISH=1 mix hex.build >"$work/$package.build" 2>&1
  ) || {
    say "$package: mix hex.build refused it."
    cat "$work/$package.build"
    exit 1
  }

  # Hex says "Dependencies excluded from the package" as a *note* when it can
  # still build. Treated as prose it is invisible; treated as a failure it is
  # the whole reason this script exists.
  if grep -q "excluded from the package" "$work/$package.build"; then
    say "$package: hex excluded a dependency from the tarball."
    grep "excluded from the package" "$work/$package.build"
    exit 1
  fi

  mv "packages/$package/$package-$version.tar" "$work/"
  say "$package: built."
done

# ---------------------------------------------------------------------------
# 2. The optional packages must declare the core, read out of the metadata.
# ---------------------------------------------------------------------------
for package in $optional; do
  if ! grep -qE '^ +eh_surveys ~> [0-9]' "$work/$package.build"; then
    say "$package: its tarball does not require eh_surveys."
    say "  A consumer running mix deps.get would fetch it alone, and it"
    say "  would not compile. This is what a path dependency does to a"
    say "  published package."
    exit 1
  fi
done

# And the requirement has to **match** the version that would be published,
# which is a different question from being present. `~> 0.1` does not match
# `0.1.0-dev`: a `~>` requirement excludes pre-releases, so publishing today
# would put `eh_surveys 0.1.0-dev` on hex beside three packages that cannot
# resolve it. Nothing else here can see that — the consumer projects below
# resolve the core by path, so the requirement string is never matched against
# a version by anything but this.
for package in $optional; do
  requirement=$(grep -oE '^ +eh_surveys ~> [^ ]+' "$work/$package.build" | head -1 |
    sed -E 's/.*~> //')

  elixir -e "
    unless Version.match?(\"$version\", \"~> $requirement\") do
      IO.puts(:stderr, \"$package requires ~> $requirement and the core is $version\")
      System.halt(1)
    end
  " || {
    say "$package: its requirement on the core does not match the core's version."
    say "  requires ~> $requirement, and eh_surveys is $version."
    say "  A consumer's mix deps.get would find nothing that satisfies it."
    exit 1
  }
done
say "every optional package requires the core by a version the core satisfies ($version)."

# ---------------------------------------------------------------------------
# 2b. The zero-dependency claim, read out of the tarball.
#
# `core-only.sh` asserts it over the **source** dependency list, which is the
# right place to catch a leak while somebody is writing one. This is the other
# end: what a consumer is handed, and the first form of the claim that somebody
# who does not trust us can check for themselves with `mix hex.info`. A package
# whose README says "zero runtime dependencies at every assurance level" and
# whose tarball says otherwise is the failure this repository would least like
# to ship.
#
# `eh_surveys_tsa` makes the same claim with one exception it states — the core
# — so it is allowed exactly that and nothing else.
# ---------------------------------------------------------------------------
# `|| true` because a package with **no** dependencies is the answer this is
# looking for, and `grep` exits 1 on no match — which under `set -e` ended the
# script at the assignment, silently, right before the check it was gathering
# input for. A gate that stops early looks exactly like a gate that passed.
dependencies_of() {
  sed -n '/^  Dependencies:/,/^  [A-Z]/p' "$work/$1.build" |
    grep -E '^    [a-z_]+ ' | sed -E 's/^ +([a-z_]+) .*/\1/' || true
}

core_dependencies=$(dependencies_of eh_surveys)
if [ -n "$core_dependencies" ]; then
  say "the core's tarball declares runtime dependencies, and it claims none:"
  printf '%s\n' "$core_dependencies"
  exit 1
fi
say "eh_surveys declares no runtime dependency, in the tarball and not only in a README."

tsa_dependencies=$(dependencies_of eh_surveys_tsa)
if [ "$tsa_dependencies" != "eh_surveys" ]; then
  say "eh_surveys_tsa's tarball declares more than the core, and it claims not to:"
  printf '%s\n' "$tsa_dependencies"
  exit 1
fi
say "eh_surveys_tsa declares the core and nothing else."

# ---------------------------------------------------------------------------
# 3. Unpack, and check the licence travelled.
#
# A hex tarball holds `contents.tar.gz` beside its metadata, so unpacking is two
# steps. The listing is read from the tarball rather than from `mix.exs`,
# because `package.files` is a promise and this is the delivery.
# ---------------------------------------------------------------------------
for package in eh_surveys $optional; do
  unpacked="$work/unpacked/$package"
  mkdir -p "$unpacked"
  tar -xf "$work/$package-$version.tar" -C "$work" contents.tar.gz
  tar -xzf "$work/contents.tar.gz" -C "$unpacked"
  rm -f "$work/contents.tar.gz"

  for required in LICENSE README.md mix.exs lib; do
    if [ ! -e "$unpacked/$required" ]; then
      say "$package: its tarball carries no $required."
      exit 1
    fi
  done

  # And nothing that is build output. `mix hex.build` packages what is on disk
  # and does not read `.gitignore`, so `files: ~w(... priv ...)` shipped seven
  # megabytes of dialyzer PLTs until somebody read the file list.
  for rubbish in priv/plts _build deps cover doc; do
    if [ -e "$unpacked/$rubbish" ]; then
      say "$package: its tarball carries $rubbish, which is build output."
      exit 1
    fi
  done
done
say "every tarball carries its licence, its README and its lib."

# ---------------------------------------------------------------------------
# 4. Use each optional package the way a consumer uses it: as a dependency.
#
# Not by compiling it standalone — that was the first thing this script tried
# and it is the wrong test. A consumer never builds the package; they build
# *their* project against it, and Mix does not fetch a dependency's dev and test
# dependencies. Compiling the unpacked core on its own asked for `credo` and
# `ex_doc`, which no consumer will ever have and which is a fact about this
# repository rather than about the tarball.
#
# So a throwaway project per package, depending on the unpacked tarball, with
# the core overridden to the unpacked core — which is standing in for what hex
# would have resolved `~> 0.1` to. Everything else resolves from hex the way a
# consumer's would.
# ---------------------------------------------------------------------------
module_of() {
  case "$1" in
    eh_surveys_postgres) echo "EhSurveys.Postgres.Store" ;;
    eh_surveys_web) echo "EhSurveys.Web.Router" ;;
    eh_surveys_tsa) echo "EhSurveys.Tsa" ;;
  esac
}

for package in $optional; do
  consumer="$work/consumer/$package"
  mkdir -p "$consumer/lib"
  module=$(module_of "$package")

  cat >"$consumer/mix.exs" <<MIX
defmodule Adopt.MixProject do
  use Mix.Project

  def project do
    [app: :adopt, version: "0.0.0", elixir: "~> 1.16", deps: deps()]
  end

  def application, do: [extra_applications: [:logger]]

  defp deps do
    [
      {:$package, path: "$work/unpacked/$package"},
      {:eh_surveys, path: "$work/unpacked/eh_surveys", override: true}
    ]
  end
end
MIX

  cat >"$consumer/lib/adopt.ex" <<ADOPT
defmodule Adopt do
  @moduledoc false
  def present?, do: Code.ensure_loaded?($module)
end
ADOPT

  cat >"$consumer/check.exs" <<CHECK
true = Adopt.present?()
IO.puts("$package: $module is there")
CHECK

  (
    cd "$consumer"
    mix deps.get >"$work/$package.consumer" 2>&1
    mix compile --warnings-as-errors >>"$work/$package.consumer" 2>&1
    mix run check.exs >>"$work/$package.consumer" 2>&1
  ) || {
    say "$package: a project depending on its tarball does not build."
    tail -20 "$work/$package.consumer"
    exit 1
  }

  say "$package: a consumer's project builds against it, and $module loads."
done

# ---------------------------------------------------------------------------
# 5. Run an example from outside the tree, against the unpacked core.
#
# The whole point, and the core's own version of step 4. `examples/plain` is a
# standalone Mix project whose only dependency is the core, so copying it out
# and repointing that one line is the closest thing to being a consumer that can
# be done before publication — and unlike a throwaway project, it *checks its
# own claims* and exits non-zero when one does not hold.
# ---------------------------------------------------------------------------
cp -R "$root/examples/plain" "$work/plain"
rm -rf "$work/plain/_build" "$work/plain/deps"
perl -0pi -e 's{\{:eh_surveys, path: "[^"]*"\}}{\{:eh_surveys, path: "../unpacked/eh_surveys"\}}' "$work/plain/mix.exs"

output=$(cd "$work/plain" && env -u MIX_ENV mix demo 2>&1) || {
  say "examples/plain does not run against the unpacked core."
  printf '%s\n' "$output"
  exit 1
}

if ! printf '%s\n' "$output" | grep -qE '^ok - [0-9]+ checks$'; then
  say "examples/plain ran and printed no 'ok - <n> checks' line."
  printf '%s\n' "$output"
  exit 1
fi

say "examples/plain: $(printf '%s\n' "$output" | grep -E '^ok - [0-9]+ checks$')"
say "all green. Nothing was published; docs/milestones/M34 says who does that."
