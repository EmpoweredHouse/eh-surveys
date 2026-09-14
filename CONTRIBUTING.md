# Contributing

Short on purpose. The long version of every rule below is in
[`CLAUDE.md`](CLAUDE.md), which is the file to read first and is also short.

## Three things you can break irreversibly

Everything else is a pull request somebody can revise. These three are not.

**A published specification is frozen.** `spec/canon-v1.md` and
`spec/flow-v1.md` are never edited after publication. Records written years ago
must keep verifying under the version they were written with, so a change is a
**new version** — `canon-v2` — with its own module and its own vectors. If a
clause is wrong, it stays wrong in v1 and is right in v2.

**A vector is never edited.** `spec/vectors/` is a frozen corpus. When a vector
and the implementation disagree, **the implementation is wrong** until somebody
proves otherwise in an ADR. That has happened once, about whether the encoder or
the producer sorts a multi-select answer; the corpus was right. Editing a vector
to make a test pass removes the only reason the other 85 are worth having.

**A sealed row is never updated, deleted or backfilled.** Not by a migration,
not by a data fix, not by an erasure. `Erasure.erase/2` refuses from `:sealed`
up, and `docs/adr/0022` is what a host says instead. Schema changes touching
those tables are additive only, with nullable columns and a stated meaning for
absence.

## Running everything

```bash
mix gates                   # in each of packages/*: format, compile, credo, tests, dialyzer
                            # coverage too, with a floor, in all but eh_surveys_web
./scripts/core-only.sh      # the core builds and passes with no optional package present
./scripts/conformance.sh    # both halves of the vector corpus, asserted separately
./scripts/tsa.sh            # the RFC 3161 package carries no hex dependency
./scripts/web.sh            # the HTTP package
./scripts/postgres.sh       # against a real database; needs EH_SURVEYS_DATABASE_URL
./scripts/examples.sh       # the five examples, run the way a reader runs them
./scripts/guides.sh         # every elixir block in every guide, executed
./scripts/docs.sh           # paths, counted claims, and no container started by hand
./scripts/adopt.sh          # builds the four tarballs and builds against them; publishes nothing
./scripts/neutrality.sh     # a repository-wide content gate
python3 scripts/vector-coverage.py --check
python3 scripts/adr-index.py --check
```

PostgreSQL for the two that need it:

```bash
docker compose up -d
```

One service on `127.0.0.1:55436`, and the same one every package README and
every example README asks for — start it once and nothing else in this
repository needs a container. `docker compose up -d --wait` blocks until it is
accepting connections, which is what a script wants. To be rid of it:

```bash
docker compose down -v
```

**The `-v` is not decoration.** The file declares no volume, but the `postgres`
image declares one itself, so the container always gets an anonymous volume and
a plain `down` leaves it behind as a dangling volume holding the whole database.
`-v` removes it, which is what the `--detach --rm` containers this replaced did
on stop. A `docker compose stop` keeps everything, and `up -d` afterwards hands
you the same database rather than a fresh one.

Two of the examples start a web server, and `.claude/launch.json` has an entry
for each — `kiosk` on 4041 and `studio` on 4042 — so Claude Code can run them
without being told how. Nothing checks that file and no gate runs it; this
sentence is the whole of how you find out it is there.

`neutrality.sh` checks two things: the engagement's identifier schemes, which
are shapes and live in the script, and a list of names, which cannot — a public
repository holding the list of what must never appear in it is the leak the gate
exists to prevent. So the names come from a file **outside** this repository,
named by `NEUTRALITY_DENYLIST`. Without it the schemes are still checked and the
script says on stderr that no name was; `docs/adr/0034` records why running it
that way is a decision here. A denylist that is configured but holds no term
fails, because that is a broken file rather than a decision.

**Green locally is not green in CI**, and this project has the scar tissue: two
milestones running shipped a gate that passed on a warm checkout and failed on a
fresh one — once because a PLT directory happened to exist, once because
`_build` happened to be warm. Check the run.

## What the gates will refuse

- **A warning.** Every package compiles with `--warnings-as-errors`, and so
  does every example.
- **A runtime dependency in the core.** `eh_surveys` has none at any assurance
  level, and `eh_surveys_tsa` has none either. A break there is a layering
  defect rather than a build error.
- **A sixth `jsonb` column.** There are five permitted places, each with a
  reason. Structure lives in tables.
- **A permissive authorisation default.** With no `Access` implementation
  configured, every action is refused. Adapters refuse by allow-list, so an
  action added later is refused on the day it is added.
- **A path or a count a document gets wrong.** `docs.sh` — every repository
  path, and a **fixed set** of counts. A number outside that set is checked by
  nobody, and adding one is a line in `scripts/docs-check.py`.
- **A document that starts a database by hand.** `docker compose up -d` is the
  one way, and `docs.sh` refuses the alternative. There were five such blocks
  under two container names until `M38`, describing one service that could not
  run twice.
- **An example or a guide that does not run.** `examples.sh` runs the literal
  command each example's README tells a reader to type; `guides.sh` executes
  every `elixir` block in `guides/`.

## Where code goes

- **`packages/eh_surveys`** — the core. Zero runtime dependencies, forever.
- **`packages/eh_surveys_postgres`, `_web`, `_tsa`** — optional. Nothing in the
  core may reach into one.
- **`examples/`** — a host written small. It may cost whatever a host costs, it
  is published nowhere, nothing in `packages/` may depend on it, and it is
  allowed to be deleted. `docs/adr/0032`.
- **`guides/`** — written for a host; every `elixir` block is executed.
- **`docs/`** — this project's reasoning about itself: `design.md` for intent,
  `adr/` for decisions, `milestones/` for work orders, and `traps.md` for the
  places where the obvious thing is quietly wrong. Read the last one's group for
  whatever you are about to touch; `docs/adr/0033` says why it is a document
  rather than folklore.

Before proposing a new capability, apply both tests from `CLAUDE.md`: *would
this be the right shape for the third consumer, who has a good network and no
tablet?* and *do they need it to **use** the library, or to **build their
product**?* If the second, it is an example or a guide, and both are cheaper to
write and cheaper to be wrong in.

## How a change lands

**Milestones.** Work is organised into them; `IMPLEMENTATION.md` says which one
is current and `docs/milestones/` holds the work orders. A milestone's
Definition of done is written **before** its code, in its own commit, because a
criterion committed alongside the work it judges cannot show which came first.

**Decisions get records.** Anything contradicting `docs/design.md` needs an ADR
**and** a correction to that document. Write the ADR against the decision, not
after it — `docs/adr/README.md` is generated from the files and lists what each
one touches. A closed record keeps its text: a superseded sentence is corrected
elsewhere, never edited in place.

**Commit messages say what was decided and why**, not what was added. The diff
already says what was added.

**Identifiers are English** — modules, functions, field types, columns.
Localised text is content.

## What keeps this document honest

`scripts/docs.sh` checks that every path named here exists, including the
scripts in the block above. **Nothing checks that those commands still do what
this says they do** — if one of them
surprises you, that is a defect in this file.

Apache-2.0. By contributing you agree your contribution is licensed under it.

## Publishing

Four packages, published together, and none of it is a gate. The core first,
because the other three declare a requirement on it:

```bash
for package in eh_surveys eh_surveys_postgres eh_surveys_web eh_surveys_tsa; do
  (cd "packages/$package" && EH_SURVEYS_PUBLISH=1 mix hex.publish)
done
```

`EH_SURVEYS_PUBLISH` is what makes the optional packages declare a version
requirement on the core rather than a path. Hex **drops** a path dependency —
it says so in a note rather than an error — and a package published without it
would declare no dependency on `eh_surveys` at all, so a consumer's
`mix deps.get` would fetch something that cannot compile.
`./scripts/adopt.sh` sets it, builds all four tarballs and reads the dependency
back out of the built metadata, which is why that gate runs on every commit and
this command is run by nobody automatically.

**Three things it does that cannot be undone.** Read them at the time rather
than now: it claims the package name on a public registry, permanently; it
burns the version number, which can never be reused even after a retirement;
and it makes the tarball fetchable by anybody, forever. Hex has retirement.
It does not have un-publication.
