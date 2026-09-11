# M34 — Hex publish, and the adoption test

Phase: 8 · Estimate: 1d · Status: done, publication outstanding · Depends on: M31, M32, M33

> This file is a **reservation**, not a work order, and it is written the way
> every one since `M21` has been: the constraints that are already settled are
> recorded, so that the work order written when the work starts inherits them
> rather than rediscovering them. Whoever starts `M34` writes the rest, and
> `CLAUDE.md`'s rule applies — if these reads are not enough to begin, fixing
> this file is the first task. The Definition of done is written **before** any
> of the milestone's content, in its own commit.
>
> Every reservation so far has missed one argument that turned out to matter.
> `M22` missed which action an export asks, `M26` its second carry gate, `M29`
> where the request bytes are posted, `M30` that a gate resting on a missing
> contract checks nothing, `M31` that the invariant it was most likely to break
> was enforced by nobody, `M32` that the package file list it was about to edit
> was already wrong, `M33` that the path checker it was writing could be
> demonstrated rather than argued. Expect one here too.
>
> This is the last milestone in the plan, which introduces a failure mode none
> of the others had: there is no `M35` to hand a finding to.
>
> Everything from "What the milestone builds" down was written when the work
> began; everything above it is the reservation, unchanged.
>
> **The one it missed** is the size of what it already knew. It records that the
> core's `package` files list names two files that are not there, and calls the
> other three packages' lists "not examined at all" — which is true, and
> `mix hex.build` examines them in four seconds. None of the four builds, for
> three different reasons, and the third is not a file list at all: a path
> dependency is not a hex dependency, so **every optional package would publish
> with no dependency on the core**. The reservation had the tool that would
> have told it, named the tool, and did not run it.

## Goal

Publish the four packages, and find out — before anybody else does — what a
consumer who has only what hex gives them actually gets.

## Read first

`packages/eh_surveys/mix.exs`'s `package` and `docs` blocks, and the same in the
three optional packages. Then `docs/adr/0002`, which reserved the package names
and which `docs/adr/0016` partly superseded: `eh_surveys_render`,
`eh_surveys_oban` and `eh_surveys_phoenix` are names **no package will be
published under**, and a name claimed on hex is claimed forever.

Then `docs/adr/0032` for what `examples/` is, because the adoption test is the
question that directory exists to answer, and `M32`'s "Decisions taken" for why
the guides are `ex_doc` extras rather than package files.

## What is already settled, and is not to be reopened

**Four packages, and the names are `docs/adr/0002`'s.** `eh_surveys`,
`eh_surveys_postgres`, `eh_surveys_web`, `eh_surveys_tsa`. Nothing is published
under the three names ADR 0016 retired.

**Nothing under `examples/` is published**, and `scripts/examples.sh` refuses a
`package:` key there. That is ADR 0032's first rule and publication is exactly
when somebody would be tempted.

**The core has zero runtime dependencies and so does `eh_surveys_tsa`.** A
published package is where that claim is finally checkable by somebody who does
not trust us: `mix hex.info` lists the dependencies, and they are the gates'
subject rather than a README's.

**A published specification is frozen, and so is a published version.** Hex
retirement exists and un-publication mostly does not. A version published with
the wrong files in it is a version that stays published.

## What this milestone already knows is wrong

`M32` found it while editing the same list and left it deliberately, because
`M34` is the milestone that runs `mix hex.build` and finds out what else is
there:

**`packages/eh_surveys/mix.exs` lists `CHANGELOG.md` and `LICENSE` in its
`package` files, and neither is at that path.** The licence is at the repository
root; there is no changelog at all. Both options are open — add the files, or
narrow the list — and they are different decisions: a published package with no
licence file in the tarball is a real problem, and a published package with no
changelog is a choice.

The other three packages' lists have not been examined at all.

## The decisions this milestone must not make by accident

**What the adoption test actually is.** The milestone's name promises one and
nothing says what it does. The version worth doing is the one nothing else in
this repository can do: take **only what hex gives a consumer** — the tarball,
not the working copy — and build something with it. Every gate here runs against
the repository, where `path:` dependencies resolve to sibling directories and
`test/support` is one `MIX_ENV` away. A consumer has none of that. The cheapest
honest form is to copy an example out of the tree, point its dependency at the
published version, and run its `mix demo`; the fact that an example is *already*
a standalone Mix project is what makes that a five-minute test rather than a
milestone of its own.

**Whether the adoption test is a gate or an event.** It cannot run in CI before
a version exists, and a gate that only runs after publication is an event with a
script. Deciding it is an event is legitimate; deciding it by writing a script
nothing calls is not.

**Version numbers, and what `0.1.0` promises.** Everything is `0.1.0-dev`.
`README.md` says pre-alpha. A `0.x` version promises nothing under semver, which
is true and is also the sentence every consumer skips — and the four packages
version **together or separately** is a decision that outlives this milestone,
because the optional packages depend on the core by version once they are
published rather than by path.

**What a changelog is for, if there is one.** The repository has thirty-three
milestone files and thirty-two ADRs, and none of them is addressed to somebody
upgrading. That is what a changelog is, and it is why "we have git log" is not
an answer. Whether it starts now or at `1.0` is a decision.

**Whether `mix hex.publish docs` is run, and from where.** `M32` made the four
guides `ex_doc` extras read from the repository root. That works in a working
copy. It has never been run from an unpacked tarball, and nobody has checked
whether it needs to be.

## What the milestone builds, and where each piece lives

**`scripts/adopt.sh`** — the adoption test, and the answer to the reservation's
"gate or event". It is a **gate**, because the thing worth testing exists before
publication does: `mix hex.build` produces the tarball a consumer would get, and
a tarball can be unpacked and built against without anybody claiming a name on a
public registry. The test is therefore run **before** the irreversible step
rather than after it, which is the only order that helps.

What it does, in the order that matters:

1. builds all four tarballs, which today fails for three different reasons;
2. unpacks each into a scratch directory — **only** what hex would hand over;
3. compiles `eh_surveys` from its unpacked tarball alone;
4. compiles each optional package from its unpacked tarball, with the core
   resolved the way a consumer's `mix deps.get` would resolve it;
5. copies `examples/plain` **out of the tree**, points its dependency at the
   unpacked core, and runs `mix demo`.

Step 5 is why `examples/` being four standalone Mix projects (ADR 0032) turns
the adoption test into five minutes rather than a milestone of its own. Step 4
is the one that catches what nothing else can.

**The four `package` blocks**, corrected. **`LICENSE`** in each package, because
a published Apache-2.0 package whose tarball carries no licence text is a real
defect rather than an untidiness. **`CHANGELOG.md`** — one, and where.
**`.github/workflows/ci.yml`** gains a fifteenth job. **`docs/adr/0033`** if the
version decision needs one.

**Nothing is published by this milestone's code.** `mix hex.publish` claims a
name on a public registry under a person's account, forever, and it is the one
action in this plan that a script must not take. The milestone ends with the
tarballs built, the adoption test green, and the command written down.

## What `mix hex.build` already says, before any of this

Run today, on all four. Recorded here because it is the milestone's subject and
because a work order that describes the fix without the failure is a work order
somebody can meet without fixing anything.

**The core does not build at all**: `Missing files: LICENSE, CHANGELOG.md`. Both
are declared in `package.files` and neither is at that path — `M32` found it
while editing the same list and left it deliberately.

**None of the three optional packages builds**: `Missing metadata fields:
links`. They have a description and a licence and no link to anything.

**And the one that matters**, reported by all three as a note rather than an
error:

> Dependencies excluded from the package (only Hex packages can be
> dependencies): eh_surveys

A path dependency is not a hex dependency, so it is **dropped**. Published as
it stands, `eh_surveys_postgres` would declare no dependency on `eh_surveys` at
all: `mix deps.get` would fetch it alone, and it would not compile. That is not
an untidiness in a file list. It is a package that does not work, at a version
number that can never be reused, and the reservation's "a version published with
the wrong files in it stays published" understates it.

## The decisions the reservation reserved, taken here

**The adoption test is a gate and it runs before publication.** Argued above.
The alternative — publish, then check — is an event with a script, and its
findings arrive after the only irreversible step in the plan.

**All four packages are `0.1.0` and are versioned together.** They are one
project with one specification, one corpus and one CI run; a consumer upgrading
the core and not the PostgreSQL adapter is a combination nothing here tests.
The optional packages therefore depend on the core by **version and path
together** — `{:eh_surveys, "~> 0.1", path: "../eh_surveys"}` — so that
development resolves the sibling directory and the published package declares
the requirement. That is the shape the excluded-dependency note demands, and
step 4 of the adoption test is what proves it took.

**One `CHANGELOG.md`, at the repository root.** Four packages versioned together
have one set of changes, and four copies of one file is four places for it to
disagree. It is linked from each package's `links` rather than shipped in each
tarball, and `package.files` stops naming a file that is not there. It is
addressed to somebody upgrading, which is what neither the thirty-three
milestone files nor the thirty-two ADRs are.

**`LICENSE` ships in every tarball**, which means four copies of the Apache text
in the repository. That is ordinary for a monorepo that publishes more than one
package, and the alternative — a package claiming a licence it does not carry —
is not.

## Scope

**In**: `scripts/adopt.sh`; a fifteenth CI job; the `package`, `links`, `files`
and dependency corrections in all four `mix.exs`; `LICENSE` in each package;
`CHANGELOG.md`; `CLAUDE.md`'s Commands list; `CONTRIBUTING.md`'s; `README.md`
where it says what is not published yet; `IMPLEMENTATION.md`.

**Out**: **running `mix hex.publish`**, which is the maintainer's and is
recorded as a command rather than taken as an action. Any change to `spec/`. Any
change to a closed ADR's text. A `1.0`, a deprecation policy, or a support
commitment. Publishing documentation to hexdocs, which is a second irreversible
action and belongs to the same decision. Claiming any of the three package names
`docs/adr/0016` retired.

## Definition of done

Publication is **not reversible**, which is a property no other milestone in
this plan has had. Everything below has to be true before anybody types the
command, and the command is not typed by this milestone.

1. **The criteria were written first**, in their own commit, before any of this
   milestone's code exists. Criterion 3 could otherwise be chosen to fit
   whatever `hex.build` turned out to accept.

2. **`mix hex.build` succeeds for all four packages**, with no missing file, no
   missing metadata field and **no excluded dependency**. The last is the one
   to check by reading the output rather than the exit status: hex reports an
   excluded dependency as a note, and a package that builds cleanly while
   silently dropping its only dependency is exactly the failure this milestone
   exists to catch.

3. **The adoption test builds each optional package from its tarball alone and
   proves the core is required.** Confirmed to bite by removing the version
   requirement from one dependency and watching the published metadata lose it.
   A test that only builds the happy path would have passed on the tree as it
   stood this morning.

4. **`examples/plain` runs from outside the tree against the unpacked core.**
   Copied to a scratch directory, its path dependency repointed, `mix demo`,
   and the `ok - <n> checks` line read — the same assertion `examples.sh`
   makes, over the bytes hex would have sent.

5. **Every tarball carries its licence**, and `package.files` names no file that
   is not there. Checked by listing the built tarball rather than by reading
   `mix.exs`.

6. **`CHANGELOG.md` exists, is addressed to somebody upgrading, and is linked
   from all four packages.** It is not a copy of `IMPLEMENTATION.md` and not a
   `git log`.

7. **All gates green in all four packages, every script, both PostgreSQL
   versions — locally *and* in CI.** `gh run list --branch main` and `gh run
   view --json jobs`. `M31` and `M32` each shipped a gate that passed locally
   and failed on a fresh checkout; this milestone's gate builds tarballs, which
   is the most checkout-sensitive thing in the repository. If `neutrality` is
   still red because the `NEUTRALITY_DENYLIST` secret is empty, that is written
   into "Verification". No `TODO`/`FIXME` and no undocumented public function.

8. **`/code-review high` and CodeRabbit both answered in writing.** Every
   finding fixed or argued with under "Decisions taken".

9. **`M34` is marked done with publication explicitly outstanding**, and
   `IMPLEMENTATION.md` says so rather than implying a release exists. The plan
   ends with a milestone whose last step is somebody else's, and the honest
   record of that is a row that says which step.

10. **The command is written down, with what it will do that cannot be undone.**
    Package names claimed on a public registry, a version number that can never
    be reused, and a tarball that stays fetchable. Whoever runs it should be
    reading that sentence at the time.


## Decisions taken

### The reserved decisions

**The adoption test is a gate, and it runs before publication.**
`scripts/adopt.sh`, a fifteenth CI job. The order is the whole argument: a
tarball can be built, unpacked and built against before anybody claims a name on
a public registry, so the checking belongs before the one irreversible step
rather than after it. What it checks:

1. all four tarballs build, and **no dependency is excluded** — hex reports that
   as a note rather than an error;
2. every optional package requires the core, by a version the core **satisfies**;
3. the four versions agree, because "versioned together" is a decision rather
   than an observation;
4. the **core's tarball declares no runtime dependency at all**, and
   `eh_surveys_tsa`'s declares the core and nothing else;
5. every tarball carries its licence, its README and its `lib`, and no build
   output;
6. a throwaway consumer project builds against each optional package;
7. `examples/plain`, copied out of the tree, runs `mix demo` against the
   unpacked core and prints its `ok - <n> checks`.

**All four are `0.1.0` and are versioned together**, and the optional packages
declare `{:eh_surveys, "~> 0.1"}`. The mechanism is `EH_SURVEYS_PUBLISH`: the
path by default, which every gate and every developer here needs, and the
version requirement under the variable. What makes that safe is not the default
but the gate, which builds with the variable set and reads the dependency back
out of the built metadata.

**One `CHANGELOG.md`, at the repository root**, linked from all four packages
rather than shipped in any of them. Four packages versioned together have one
set of changes, and four copies is four places for them to disagree.

**`LICENSE` ships in every tarball**, which is four copies of the Apache text in
the repository and is ordinary for a monorepo that publishes more than one
package. A package claiming a licence it does not carry is not.

### What `mix hex.build` found, which is the milestone

None of the four built. Three reasons, and the third is not a file list.

**The core**: `Missing files: LICENSE, CHANGELOG.md`, both declared and neither
at that path — `M32` found it while editing the same list and left it here
deliberately.

**The three optional packages**: `Missing metadata fields: links`.

**And every optional package would have published declaring no dependency on the
core.** A path dependency is not a hex dependency, so hex **drops** it and says
so in a note:

> Dependencies excluded from the package (only Hex packages can be
> dependencies): eh_surveys

`mix deps.get` would have fetched `eh_surveys_postgres` alone and it would not
have compiled — at a version number that can never be reused. Adding a version
requirement *beside* the path does not rescue it; hex excludes it either way,
which is why the resolution is a branch rather than a second option.

### What the reviews changed

**`/code-review high` found four, and the first was the same class from the
other side.** Every package was `0.1.0-dev` while the optional ones declared
`{:eh_surveys, "~> 0.1"}` — and a `~>` requirement **excludes pre-releases**, so
publishing would have put `eh_surveys 0.1.0-dev` on hex beside three packages
that could not resolve it. The adoption test could not see it: its consumer
projects resolve the core by path, so the requirement string was never matched
against a version by anything. It is matched now, with `Version.match?`, and the
versions are `0.1.0` — which this milestone's own "Decisions taken" said before
any of its code existed and which the code had not caught up to.

Confirming that bite found a second: the version was read from the core's
`mix.exs` and used to name **every** package's tarball, so a diverged version
failed with `mv: rename ...: No such file or directory` and nothing about
versions in it. Each package's version is read and compared now.

The other two were documentation: a publish command covering one package of four
— and the three it omitted are the three that need `EH_SURVEYS_PUBLISH` — and a
`CHANGELOG.md` saying the packages share "one specification" seven lines above
naming both frozen ones.

**CodeRabbit found one, and it was the claim the whole repository rests on.**
The adoption test read the optional packages' dependencies and never the
core's. `core-only.sh` asserts zero runtime dependencies over the **source**
list, which is where a leak is caught while somebody is writing one; the tarball
is the other end, and the first form of that claim a stranger can check with
`mix hex.info`. It is read out of the tarball now, for the core and for
`eh_surveys_tsa`, whose own claim states the one exception it is allowed.

**And reading the build output for that finding turned up what neither review
could see.** `eh_surveys_postgres` declared `files: ~w(lib priv ...)`, and
`priv` holds dialyzer's PLTs — **seven megabytes of machine-specific build
output** in a published package, because `mix hex.build` packages what is on
disk and `.gitignore` is not its business. It is `priv/sql` now, and no tarball
may carry `priv/plts`, `_build`, `deps`, `cover` or `doc`.

The dependency check's own first version ended the script *at the assignment*
rather than running: `grep` exits 1 on no match, no match is the answer the core
is supposed to give, and under `set -e` that is an exit. The output stopped four
lines early and looked like a pass — a gate that stops early is indistinguishable
from one that agreed. `|| true`, with the reason beside it.

## Publication is outstanding, and it is the maintainer's

This milestone is done and **nothing is published**. That is not an omission: it
is the one action in the plan that cannot be undone, and it is taken by a person
rather than by a script.

`CONTRIBUTING.md` carries the command and the three things it does that cannot
be reversed — a name claimed on a public registry permanently, a version number
burned even after a retirement, and a tarball fetchable by anybody forever. Hex
has retirement; it does not have un-publication.

Everything that can be checked beforehand has been: the tarballs build, they
carry what they claim and nothing they should not, a consumer's project builds
against each of them, and an example runs from outside the tree against the
unpacked core. `IMPLEMENTATION.md` says publication is outstanding rather than
implying a release exists.

## Verification

Local, on `ad5787a`:

- **`scripts/adopt.sh`: four tarballs built, unpacked and built against**, with
  `examples/plain` printing `ok - 13 checks` from outside the tree against the
  unpacked core. Confirmed to bite six ways, each by breaking it: a path
  dependency hex would drop, a requirement the core's version does not satisfy,
  a diverged version, a dependency in the core, a hex dependency in
  `eh_surveys_tsa`, a licence that did not travel, and `priv` back to
  everything.
- core: 321 doctests, 4 properties, 1484 tests, Dialyzer clean, credo clean,
  zero runtime dependencies — asserted now over the tarball as well as the
  source. `eh_surveys_web`: 8 doctests and 98 tests.
  `eh_surveys_postgres`: 3 doctests and 177 tests on PostgreSQL 16 **and** 18.
  `eh_surveys_tsa`: 182 tests, offline, no hex dependency but the core.
- the four examples: 88 checks and 62 tests. The four guides: 25 executed blocks.
- `core-only.sh`, `conformance.sh`, `tsa.sh`, `web.sh`, `postgres.sh`,
  `examples.sh`, `guides.sh`, `docs.sh`, `adopt.sh`,
  `vector-coverage.py --check`, `adr-index.py --check` and scheme-only
  `neutrality.sh`: green.
- no `TODO` or `FIXME`; every public function documented.

In CI: **fourteen of fifteen jobs green, and `neutrality` red.** Red for the
reason it has been red since the job was written and for nothing in this tree:
the `NEUTRALITY_DENYLIST` secret is empty, and the gate fails rather than passing
on the identifier-scheme check alone. The fix is `gh secret set
NEUTRALITY_DENYLIST` and it is not a change to the script.
