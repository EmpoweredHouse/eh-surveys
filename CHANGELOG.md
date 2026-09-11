# Changelog

For somebody upgrading. That is the whole of what this file is for, which is why
it is not `IMPLEMENTATION.md` — that says what was built and when, in the
project's own terms — and not a `git log`, which says what changed without
saying what it changes for you.

**The four packages are versioned together.** `eh_surveys`,
`eh_surveys_postgres`, `eh_surveys_web` and `eh_surveys_tsa` share the two
frozen specifications, one vector corpus and one CI run, and a combination in
which one of them is older than the others is a combination nothing here
tests. So there is one version number, one entry per release, and this one
file.

Two things this project does that a changelog cannot soften, and that belong at
the top rather than in an entry:

- **A published specification is frozen.** A change to `canon-v1` or `flow-v1`
  is a new version with its own module and its own vectors; records written
  under the old one keep verifying under it, forever. A release note will never
  say "the byte format changed".
- **A sealed row is never updated, deleted or backfilled.** No migration in any
  release will touch one. Schema changes to those tables are additive, with
  nullable columns and a stated meaning for absence.

## 0.1.0 — not published yet

The first release, when somebody publishes it. Nothing is on hex, `README.md`
says so, and `CONTRIBUTING.md` has the command and what it does that cannot be
undone.

The version carries no `-dev`, deliberately and not as a claim that a release
exists: a `~>` requirement does not match a pre-release, so three packages
declaring `{:eh_surveys, "~> 0.1"}` beside a published `0.1.0-dev` would be
three packages a consumer cannot resolve. `scripts/adopt.sh` checks the
requirement against the version rather than leaving it to be discovered.

The library is complete through the free assurance levels — `:plain`,
`:sealed` and `:signed` — with `:timestamped` in its own optional package and
`:qualified` a documented seam. What it does and what it deliberately does not
is `README.md`; what a record is evidence of is `LEGAL.md`; where to start is
`guides/getting-started.md`.

If you are reading this from a future release wondering what `0.1.0` promised:
nothing, under semver, and the pre-alpha notice said as much. What it did carry
was a frozen byte format and a frozen corpus, which is a stronger promise about
your records than a version number is about an API.
