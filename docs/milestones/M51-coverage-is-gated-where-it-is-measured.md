# M51 — Two packages measure coverage and neither is held to it

Phase: 8 · Estimate: 1d · Status: done · Depends on: M30 for the
timestamp package, M17 for the store

> The third of the four candidates the user asked about after `M50`. Trap 79
> has recorded this as a fact about the tree for as long as it has existed, and
> a fact nobody acts on is a fact that gets worse.

## The gap, measured on 2026-09-14

`packages/eh_surveys` gates coverage: `coveralls.json` sets
`minimum_coverage: 95`, `mix gates` runs `coveralls` rather than `test`, and CI
runs `mix coveralls` on three Elixir/OTP legs. Nothing else in the tree does.
`eh_surveys_tsa` and `eh_surveys_postgres` run `test --warnings-as-errors` and
measure nothing at all.

What they would measure, with `excoveralls` added and `test/` skipped the way
the core skips it — two runs each, identical both times:

    eh_surveys_tsa        96.1%    lowest file: certificate.ex at 83.0%
    eh_surveys_postgres   96.5%    lowest file: migration.ex at 95.6%

So neither is short of tests. That is the point: **this milestone adds no
coverage, it adds the thing that notices when coverage leaves.** A package
promising to verify a record for as long as the record is kept, and a package
that owns every write to a sealed row, are the two worst places in this tree for
a test suite to quietly stop covering a branch.

Trap 79 also carries a number that is now wrong — it says `eh_surveys_tsa` is
"actually 95.6%", which is what the package measures when `test/support` is
counted as source. With `test/` skipped, as the core skips it and as any floor
here would, it is 96.1%.

## What is settled, and is not to be reopened

**1. The examples and the guides stay ungated.** `docs/adr/0032` gives the
reason and it has not changed: an example is a host written small, it is
published nowhere, and it is allowed to be deleted.

**2. `excoveralls` is `only: :test, runtime: false`.** `eh_surveys_tsa`'s whole
claim is that it carries no supply chain, and `scripts/tsa.sh` is what enforces
that. A test-only, non-runtime dependency is exactly what the core already
carries for the same tool; trap 6 is why the exemption is *absence from `:prod`*
rather than the presence of `:only`.

**3. No new gate script and no CI change.** Both packages' CI jobs run
`MIX_ENV=test mix gates` through `scripts/postgres.sh` and `scripts/tsa.sh`, so
changing the alias is the whole wiring. A milestone that edited the workflow to
add a coverage step would be adding a second place to keep this true.

**4. `eh_surveys_web` is out of scope**, because it was not asked for. It has
the same gap and the same shape, and this file says so rather than leaving the
next reader to wonder whether it was considered.

## Definition of done

Written before any of the code, in a commit touching this file and
`IMPLEMENTATION.md` alone.

**1. Both packages measure coverage and fail below a floor.** `excoveralls` as a
test-only dependency, `test_coverage: [tool: ExCoveralls]`, a `coveralls.json`
that skips `test/`, and `coveralls` in place of `test` in the `gates` alias.

**2. `--warnings-as-errors` survives the swap.** Both aliases run
`test --warnings-as-errors` today; a coverage run that dropped the flag would
trade one guard for another rather than adding one.

**3. The floor is the measured total rounded down to a whole point** — 96 for
both — and **not** the core's 95. That number was set when the core measured
99.8%; copying it here would bake in a point and a half of slack nobody earned,
and a floor with slack in it is a floor that notices nothing. Lowering one later
is then a visible diff in a gate, which is the argument `scripts/examples.sh`
already makes for its per-example check floors.

**4. The floor is proved to bite.** A test is removed in a scratch copy, the
gate is observed to fail, the change is thrown away, and this file records what
the failure said. Traps 5 and 8: a gate nobody has seen fail is a gate nobody
knows works.

**5. It holds on every leg CI runs.** `postgres` runs on Elixir 1.16 / OTP 26
and 1.18 / OTP 27, and a floor this tight is the first thing in this tree that
could differ between two legs. If one of them disagrees with the local number,
that is a **finding to record** — not a reason to quietly lower the floor to
whatever passes.

**6. Trap 79 is corrected rather than deleted.** Its subject — what is measured
and what is merely true — still exists, because the examples and the guides are
still ungated by decision. What changes is that two of its three clauses stop
being true, and its stale 95.6% goes.

**7. `scripts/tsa.sh` stays green**, and is the criterion rather than a hope:
the package that promises no supply chain has just gained a dependency, and the
gate that reads that promise must say so on this tree.

Plus the three implicit criteria of `CLAUDE.md`, all gates green locally and in
CI job by job, and both reviews.

## Decisions taken

- **The floor is 96 in both packages, and it was proved to bite before the
  commit.** Criterion 4, in a scratch copy, thrown away afterwards:

  | Removed | Coverage | `mix gates` |
  |---|---|---|
  | `eh_surveys_tsa/test/httpc_test.exs` | 89.8% | `FAILED: Expected minimum coverage of 96%, got 89.8%`, exit 1 |
  | `eh_surveys_postgres/test/json_test.exs` | 95.8% | `FAILED: Expected minimum coverage of 96%, got 95.8%`, exit 1 |

  The second is the one that justifies 96 rather than 95: **one test file** of
  five takes the package below the floor. At 95 it would have sailed through,
  and a floor that a whole file can pass under is a floor that notices nothing.
  In both cases `gates` stopped there and never reached `dialyzer`, which is
  the alias doing what a gate should — refusing rather than continuing.

- **`--warnings-as-errors` survives the swap, demonstrated rather than
  assumed.** Criterion 2. An unused variable inside a test body produces
  `warning: variable "x" is unused` and then

      ERROR! Test suite aborted after successful execution due to warnings
      while using the --warnings-as-errors option

  with `mix gates` exiting 1. It took three attempts to *write* the probe —
  format and credo each refused it first, which is its own small evidence that
  the earlier steps of the alias are awake.

- **The number does not move between Elixir versions, which criterion 5 said to
  find out rather than hope.** CI runs `postgres` on 1.16/26 and 1.18/27, and a
  floor this tight is the first thing in this tree that could differ between two
  legs. Measured locally on both versions available here, the second in an
  isolated build root so the first could not contaminate it:

      eh_surveys_tsa        1.18.4  96.1%     1.17.3  96.1%
      eh_surveys_postgres   1.18.4  96.5%     1.17.3  96.5%

  Identical. The 1.16 leg was the one this milestone could not measure and
  refused to guess at; CI answered it at `e136352` — `postgres 16
  (elixir 1.16)` green, alongside `postgres 18` and `tsa`. All fifteen jobs
  green, read job by job.

- **The review found the core was the weakest of the three, not the strongest.**
  Its `gates` ran `coveralls` with no `--warnings-as-errors`, and the
  `compile --warnings-as-errors` above it compiles `lib` and `test/support` but
  never the `_test.exs` files — so a warning in the core's own suite passed
  every gate, while the same mistake in `eh_surveys_tsa` would now abort the
  run. The flag is on that line too, and the core is green with it. Outside the
  two packages this milestone named, and left alone it would have meant shipping
  a milestone that made the asymmetry worse.

- **Trap 79 keeps its number and loses its numbers.** Two of its three clauses
  stopped being true, and the third — that `eh_surveys_web` measures nothing —
  is now the half that can bite, because a reader who has watched three packages
  fail on a floor will assume the fourth would. Its `95.6%` was stale and its
  `99.8%` is 99.7% as measured today, which is the argument for the entry
  pointing at each `coveralls.json` instead of restating a figure: a number in
  prose that no gate reads is a number that drifts.

- **`eh_surveys_web` is still ungated, on purpose and on the record.** It was not
  asked for. The same four lines would do it, and the only reason it is not in
  this commit is that widening a request quietly is worse than leaving a named
  gap.

- **`scripts/tsa.sh` is green with a new dependency in the package**, which is
  the criterion that mattered most for that half. `excoveralls` is
  `only: :test, runtime: false` — trap 6's distinction, where the exemption is
  absence from `:prod` rather than the presence of `:only` — so the package that
  promises to carry no supply chain still carries none where it counts.

## What the reviews found

**`/code-review` found one**, above: the core's missing `--warnings-as-errors`.
Fixed before the commit.

**A second session was editing this working copy while this milestone was being
written**, and that is recorded here because the commit order looks odd
otherwise: `1681b6b` — repository URL and install sections — sits between this
milestone's criteria and its code, and touched the same two `mix.exs` files.
Nothing was lost: the tree was left alone until that commit landed, the gates
were then run again from the top, and every hunk in this commit is this
milestone's. Two agents in one working directory is a thing this repository now
does; the handoff rule that saved it was mechanical — do not commit a file you
did not write every hunk of.
