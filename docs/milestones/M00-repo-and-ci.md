# M00 — Repo, monorepo wiring, CI spine and gates

Phase: 0 · Estimate: 2d · Status: done · Depends on: nothing

## Goal

A monorepo that can hold seven independently published Elixir packages and one
npm package, with every quality gate wired and *demonstrated to fail* on a
planted violation. At the end of this milestone no library code exists and the
project can already tell you when you have broken a rule.

## Read first

`CLAUDE.md`. Nothing else — this milestone is infrastructure and has no design
content.

## Scope

In: repo skeleton, `packages/eh_surveys` as a plain library project, the gate
scripts, CI workflow, licence, root README, this tracker.

Out: any library code, any spec text (`M01`, `M02`), any vectors (`M03`), the JS
package beyond an empty directory (`M04`).

## Decided

A **monorepo of sibling mix projects with `path` dependencies, not a mix
umbrella.** An umbrella shares one build, one config and one version, which is
right for an application and wrong for packages published independently: each
needs its own version, `mix.exs`, dependency set and release cadence — and
`eh_surveys` in particular must be buildable with nothing else present.

`eh_surveys` is a **library, not an application**: `application/0` starts nothing.
A host adds what it needs to its own supervision tree.

## Deliverables

- `packages/eh_surveys/` — `mix new`, zero runtime dependencies, `mix gates` alias
- `scripts/neutrality.sh` — denylist lives outside the repo, via `NEUTRALITY_DENYLIST`
- `scripts/core-only.sh` — asserts no runtime deps, then runs the suite
- `.github/workflows/ci.yml` — gates on an Elixir/OTP matrix
- `CLAUDE.md`, `IMPLEMENTATION.md`, `README.md`, `LICENSE`, `.gitignore`
- `spec/`, `js/client/`, `examples/`, `docs/adr/` as placeholders with intent

## Definition of done

- [x] `mix test` green; the seed module carries a doctest and it runs
- [x] `mix format --check-formatted` clean
- [x] `mix credo --strict` clean, with `TagTODO`/`TagFIXME` at exit status 2
- [x] `mix coveralls` reports ≥ 95% and the threshold is committed in `coveralls.json`
- [x] `mix dialyzer` clean, PLT cached in CI by `mix.lock` hash
- [x] `scripts/core-only.sh` passes and **fails** if a runtime dep is added
- [x] `scripts/neutrality.sh` passes clean and **fails** on a planted identifier
      of each denied scheme shape
- [x] CI runs every gate on push and on pull request, on an Elixir/OTP matrix
- [x] `git log` shows one commit; the tree is committed, not just present
- [x] Hex names checked for availability, recorded in `docs/adr/0002`

## Verify

    cd packages/eh_surveys && mix gates
    ./scripts/neutrality.sh
    ./scripts/core-only.sh

The two gate scripts are only credible if they have been seen to fail. Plant a
violation, watch it go red, remove it — do not take a green run as evidence on
its own.

## Decisions taken

- Monorepo over umbrella, as above.
- Apache-2.0, matching the Elixir ecosystem norm.
- `warnings_as_errors` is set in `elixirc_options`, not only in the alias, so a
  plain `mix compile` cannot pass on a warning either.
- The neutrality denylist is deliberately **not** in the repository: a repo that
  contains the list of names it must not contain has already failed.

- All seven Hex names and the npm scope were free when checked; recorded in
  `docs/adr/0002-package-names.md` rather than only in a shell history.
- CI matrix is the three most recent Elixir minors. OTP 28 is what this machine
  runs; CI pins OTP 27 as the highest widely-available `setup-beam` pairing, and
  the local toolchain being one ahead is itself useful signal.

- The gate found its first real violation in this very file: the checklist item
  above originally quoted two engagement identifiers verbatim as an example of
  what it rejects. It was right to reject them. Describe the shape, never write
  an instance — including in documentation about the rule.
