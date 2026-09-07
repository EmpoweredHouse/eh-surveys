# 0001 — A monorepo of sibling mix projects, not a mix umbrella

Date: 2026-09-07 · Status: accepted

## Context

The project ships seven Elixir packages plus an npm package. A mix umbrella is
the reflexive choice for several related Elixir projects in one repository.

## Decision

A monorepo of sibling mix projects wired with `path` dependencies in development
and versioned Hex dependencies for consumers. Not an umbrella.

## Why

An umbrella shares one build, one config and one version. That is right for an
application split into contexts and wrong for packages published independently:
each package needs its own version, its own `mix.exs`, its own dependency set and
its own release cadence.

The decisive constraint is stronger than convenience. `eh_surveys` must be
buildable and testable with **no other package present**, because the whole
zero-cost claim rests on it — a consumer who wants a plain survey engine must not
acquire signing, timestamping or persistence code. Under an umbrella that
property is awkward to state and easy to lose; as a standalone project it is a
one-line CI job (`scripts/core-only.sh`).

## Consequences

One CI pipeline covers all projects, with a job matrix rather than one build.
Cross-package changes need coordinated version bumps, which is the cost of
independent publication and is paid deliberately.
