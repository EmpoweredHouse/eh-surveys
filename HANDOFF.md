# Handoff — continuing this work in a new context

Written at the close of `M30`. **This file is scaffolding for a session, not a
document the project keeps**: `M33` should delete it, or fold whatever is still
true into `CLAUDE.md` and the milestone files where it belongs.

## Where things stand

`main` is linear, clean, and pushed. `M30` is done: `:timestamped` ships.
`IMPLEMENTATION.md` has the status table and is the single source of truth —
read it top to bottom rather than by id.

Remaining, all in phase 8:

| ID | What | Status |
|---|---|---|
| `M31` | The four examples, wired into CI | **→ current**, reservation written |
| `M32` | The guide ladder | todo, no file yet |
| `M33` | README, `LEGAL.md`, ADR set, `CONTRIBUTING.md` | todo, no file yet |
| `M34` | Hex publish and the adoption test | todo, no file yet |

`docs/milestones/M31-examples.md` exists as a **reservation**: goal, reads,
settled constraints, three decisions not to make by accident, and an empty
Definition of done. Whoever starts it writes the rest first, per `CLAUDE.md`.

## Read these, in this order

1. `CLAUDE.md` — the invariants. Short on purpose, and every line of it has cost
   somebody something.
2. `IMPLEMENTATION.md` — the status table, and "The gate milestones", where
   `M11`, `M13` and `M29` are described including what each one's limit turned
   out to be.
3. The current milestone's file in `docs/milestones/`.
4. Only the sections of `docs/design.md` and `spec/` that the milestone names
   under "Read first". Those reads must be enough to begin; if they are not, the
   milestone file is wrong and fixing it is the first task.

## The four packages

- `packages/eh_surveys` — the core. **Zero runtime dependencies**, enforced by
  `scripts/core-only.sh`. 321 doctests, 4 properties, 1484 tests, 99.8%
  coverage.
- `packages/eh_surveys_postgres` — migrations, triggers, `Postgres.Store`.
  Schema at version **5**; `v01.sql`…`v05.sql` are frozen byte for byte once
  published. 177 tests, on PostgreSQL 16 **and** 18.
- `packages/eh_surveys_web` — one `Plug` router the host mounts. 95 tests.
- `packages/eh_surveys_tsa` — RFC 3161, new in `M30`. Also **zero hex runtime
  dependencies**, enforced by `scripts/tsa.sh`. 182 tests, offline.

`spikes/m29-rfc-3161/` is not a package, is not published and is not gated. It
stays because ADR 0030's central claim has to be re-runnable.

## Running everything

```
cd packages/<name> && MIX_ENV=test mix gates    # all four packages
./scripts/core-only.sh
./scripts/conformance.sh
./scripts/tsa.sh
python3 scripts/vector-coverage.py --check
NEUTRALITY_NAMES_UNCHECKED=1 ./scripts/neutrality.sh
```

PostgreSQL, both versions:

```
docker run --detach --rm --name eh-surveys-postgres \
  -e POSTGRES_PASSWORD=local_test_only -p 127.0.0.1:55436:5432 postgres:16
docker run --detach --rm --name eh-surveys-postgres18 \
  -e POSTGRES_PASSWORD=local_test_only -p 127.0.0.1:55438:5432 postgres:18
```

`55436` is the default in `test/test_helper.exs`; for 18, set
`EH_SURVEYS_DATABASE_URL=ecto://postgres:local_test_only@127.0.0.1:55438/postgres`.
Stop **only** these containers afterwards — others are running on this machine.

## CI, and the one job that is red

`gh run list --branch main --limit 3`, then
`gh run view <id> --json jobs -q '.jobs[] | "\(.conclusion)\t\(.name)"'`.

Eleven jobs. Ten are green. **`neutrality` is red and is expected to be**: the
`NEUTRALITY_DENYLIST` secret is empty, and the gate fails rather than passing on
the identifier-scheme check alone — `CLAUDE.md`'s "a gate protecting a public
repository does not pass by default". The fix is one command by somebody holding
the out-of-tree denylist:

```
gh secret set NEUTRALITY_DENYLIST --repo EmpoweredHouse/eh-surveys < /path/to/denylist.txt
```

**Do not "fix" it by changing `scripts/neutrality.sh` or the workflow.** The
script is right; the data is missing. Until the secret is set, say so in each
milestone's Verification rather than reporting green.

## How a milestone is closed here

`CLAUDE.md` has the list. What it does not say, and what has cost the most:

- **Write the work order and the Definition of done first, in their own
  commit**, whenever a criterion could be chosen to fit the result. `M29` and
  `M30` both did this; it is the only way the discipline can be shown rather
  than claimed.
- **Two reviews, both worth it.** `/code-review high` over the milestone's
  changes, then `coderabbit review --committed --base-commit <sha> --agent -c
  CLAUDE.md`. Across `M17`–`M30` they have found seventy-odd distinct defects
  and never the same one twice. The local one catches logic, naming and
  classification; CodeRabbit catches races, permissive defaults, contract
  widening, and — twice running now — **overstated claims in documentation**.
- **Neither review reads the repository, only the diff.** Check CI separately.
  `M29` was closed reporting "all gates green" while `main` was red on four
  jobs.
- Every finding is fixed **or answered in writing** under "Decisions taken". A
  finding left neither fixed nor argued with is an open defect.

## Traps that have actually bitten

Kept here because they live nowhere else and are carried between sessions by
hand. `M33` is the milestone that should decide where they belong.

**Build and tooling**

1. **The PLT in the optional packages goes stale after a core change.**
   `rm -f packages/<pkg>/priv/plts/*deps-test.plt*` before trusting dialyzer.
   The mechanism is *dependencies*: the core is a path dependency, its modules
   live in the PLT, and dialyxir keys the PLT **filename** on Erlang, Elixir and
   the environment alone. A package's own modules are re-analysed every run and
   shadow the PLT copy, so they need no such care.
2. **`restore-keys` on a cache holding a PLT defeats the hash.** Fixed in
   `04c6c30`: the PLT gets its own cache entry with no prefix restore, while
   `deps` and `_build` keep theirs because mix recompiles what changed.
3. **An excluded test is still a compiled test.** A `@tag`-based exclusion does
   not stop the compiler resolving a call, so a function in a module that some
   OTP release does not ship is a warning — and these packages make warnings
   errors. Reach it through `apply/3`.
4. **`:code.which/1` answers `:cover_compiled` under `--cover`.** Any assertion
   reading a beam passes vacuously. Ask `:cover.is_compiled/1` only when
   `:code.which/1` says so, and assert the number of modules inspected before
   asserting the result.
5. **After editing files with a script, always `mix format`** — and `grep` for
   the change rather than trusting the exit code, because a multi-substitution
   Python block that raises part-way writes nothing at all.
6. **`mix run` prints "Compiling N files" on stdout.** Any shell capture must
   take `tail -n 1` and check the shape of what it got.

**Elixir and OTP**

7. Dialyzer `missing_range` when a function's spec is narrower than what a
   callee can return — narrow the value with a guard clause rather than widening
   the spec, so callers do not inherit a `nil`.
8. `%__MODULE__{}` in a function head carries **no field types** from `@type t`,
   so arithmetic over struct fields can be `float()` when the type says integer.
9. An opaque type (`Submission.t()`) must not be pattern-matched as a struct in
   a head, or every accessor call becomes an opacity violation.
10. `Inspect` must be **total**. It is most often called on a half-built struct
    on its way to an error tracker.
11. A name ending in `?` must return a boolean on every input, including
    unparsable ones.
12. `assert pattern = expr, message` checks the *first argument* for truthiness,
    so a failed match raises `MatchError` and the message never appears. Split
    it.
13. `String.to_existing_atom` for anything read from a row, never `to_atom`.
14. `function_exported?/3` needs the module loaded — `Code.ensure_loaded?/1`
    first.

**This library's own shapes**

15. **Extending `EhSurveys.Store` breaks four implementations**:
    `test/support/memory_store.ex`, `AuthoringTest.Faulty`,
    `ResultsTest.Halting`, `Web.RouterTest.Confused`. All four implement every
    callback. It has **nineteen** now.
16. `EhSurveys.Access` has **ten** actions and ADR 0021/0023 closed the set.
    Adding one needs an ADR.
17. `$n::jsonb` is always `$n::text::jsonb`; likewise `::text::numeric`,
    `::text::boolean`, `::text::date`.
18. A stored moment comes back with **six** fractional digits. Compare with
    `DateTime.compare/2`, or normalise before comparing —
    `EhSurveys.Timestamp.stored/1` exists because a store that did neither
    called an idempotent retry a conflict.
19. Adding a schema version moves `migration_test.exs`. Assert
    `Schema.latest/0` rather than a literal where the claim is "the newest".
20. **Interrupted PostgreSQL runs leave rubbish in `public`.** If "default
    public prefix" or "migration collision" starts failing, drop and recreate
    the schema.
21. A definition at `:signed` or above must declare a `signature` question with
    a `:blocking` gate, or `publish/2` refuses. `EhSurveys.TestDefinition`'s
    `signed_content/0` is the ready-made one.
22. `:timestamped` needs a **client** configured to publish at all, and since
    `M30` the configured module must actually implement
    `EhSurveys.Timestamp.Client`. `EhSurveys.Store.Conformance.Client` is the
    shipped double.
23. Publish-time warnings multiply. Filter by key — `for {:sections, w} <-
    warnings, do: w` — rather than asserting `{:ok, published, []}`.
24. The `canon-v1` §6.5 projection is **one** function,
    `EhSurveys.Question.snapshot/1`. There were three; they were merged in
    `M26`. Do not add a fourth.
25. `canon-v1` §6.7.1: ink coordinates are normalised to 0..1, not pixels.

## What the next milestone is likely to trip over

`M31`'s reservation names three decisions not to make by accident. The one most
likely to be made by whoever types first is **whether any example stamps** — it
needs either a timestamp authority in CI, a committed fixture with
`EhSurveys.Tsa.accept/3`, or a stub client that teaches nothing.

And the pattern that has held five times: **a reservation records the arguments
somebody has already had, not a survey of the ones still waiting.** `M22`,
`M26`, `M29` and `M30` each missed exactly one. Expect one.
