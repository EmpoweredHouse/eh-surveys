# eh-surveys — invariants

Read this before touching anything. It is short on purpose. The full design lives
in `docs/` and the milestone you are working on; this file is only the set of
rules that must never be broken, because breaking them is expensive or
irreversible rather than merely wrong.

## Where to start

1. This file.
2. `IMPLEMENTATION.md` — find the milestone marked `→ current`.
3. That milestone's file in `docs/milestones/`, and only the sections of
   `docs/design.md` and `spec/` that it names under "Read first".

Those reads must be enough to begin work. If they are not, the milestone file is
wrong and fixing it is the first task.

Then, before touching a part of this tree, read that part's group in
`docs/traps.md` — the places where the obvious reading of an API, a fixture or a
gate is wrong. It is a reference rather than a read-through, it is grouped so
one section is the whole of what you need, and every entry is tagged with what
stands between you and it: `[theirs]` for somebody else's software, `[closed]`
for a defect this tree no longer has, `[live]` for one held up by a reader and
nothing else. `docs/adr/0033` says why it lives there.

A milestone file left as a **reservation** — a goal, the settled constraints, and
an empty Definition of done — is finished before any code is written, not after.
Where a criterion could be chosen to fit whatever the work turned out to do,
commit the criteria **on their own, first**: a file committed alongside the code
it judges cannot show which came first, and that is the whole value of having
written them. `M29` and `M30` both did this and both recorded a criterion the
work then had to meet rather than soften.

`docs/design.md` is design intent and may be revised, with a decision record.
`spec/` is normative and frozen. `docs/adr/` is why things are the way they are —
read one when you are about to argue with a decision.

## Invariants

**The specs are frozen.** `spec/canon-v1.md` and `spec/flow-v1.md` are normative
and are never edited after publication. A change is a new version — `canon-v2` —
with its own module and its own vector set. Old records must keep verifying under
the version they were written with, forever.

**A vector is never edited.** `spec/vectors/` is a frozen corpus. If a vector
disagrees with the implementation, the implementation is wrong until someone
proves otherwise in an ADR.

**`eh_surveys` has zero runtime dependencies, at every assurance level.** The
`core-only` CI job builds it and runs its whole suite with no optional package
present. A break there is a design defect, not a build error: something leaked an
optional module into a core code path. `eh_surveys_tsa` has none either, and
`tsa.sh` enforces it: a package promising to verify a record for as long as the
record is kept does not acquire a supply chain to solve a Tuesday problem.

**Sealed rows are never updated, deleted or backfilled.** Not by a migration, not
by a "harmless" data fix, and not by an erasure: `Erasure.erase/2` refuses a
record from `:sealed` up and the library supports erasure at `:plain` only —
ADR 0022 says what a host answers instead, and it is not "our storage does not
support that". Schema changes touching sealed rows are additive only, with
nullable columns and a defined "absent means" semantics. A correction is a new
record that supersedes the old one.

**Published definitions are immutable.** A change is a new version. A fill is
pinned to the version it was made against, so a historical answer never changes
meaning.

**A published version is forever.** Hex un-publication mostly does not exist
and a name is claimed permanently, so `adopt.sh` is run **before** any of it:
the four tarballs are built, unpacked, and built against from outside the tree.
It also reads one thing back that hex reports as a note rather than an error —
that a `path:` dependency is **dropped** from a published package, which would
ship an optional package declaring no dependency on the core. `mix hex.publish`
is the maintainer's and is taken by no script here.

**A document's paths and counts are checked.** `docs.sh` resolves every
repository path any Markdown file names, and compares a **fixed set** of counted
claims — the vector totals, the examples, the guides, the optional packages, the
assurance levels, the field types, the `Store` callbacks and the mocks that
implement them, the `Access` actions, the schema version, the traps and how many
of them carry each of the file's three tags — against the tree. It also resolves
every trap number cited anywhere in the tree, code as well as prose. Fixed, and therefore not
every number in the prose: a count nobody added to that set is a count nobody
checks, and adding one is a line in `scripts/docs-check.py`. `docs/adr/` and `docs/milestones/`
are exempt for a reason rather than a convenience: **a closed record keeps its
text** and names what was rejected, and a plan names what has not been built.
It also refuses one thing outright: a document that starts a container by hand.
`docker-compose.yml` is the one way to get a database, and the failure this
catches is a **sixth** copy of a command that already existed five times under
two names — so it is a prohibition rather than a count, because a sixth place
to keep five copies consistent is the defect and not the fix (`M38`).
What no script checks is whether a sentence is *true*, so `README.md`,
`LEGAL.md` and `CONTRIBUTING.md` each end by naming what holds them up.

**A guide's code is executed.** Every ```` ```elixir ```` block in `guides/` is
extracted and run against the core alone, in order, by `guides.sh`. A block that
cannot run there is fenced ```` ```elixir <anything> ````, which highlights the
same and is counted against a ceiling — prose can relabel a fence and nothing
notices unless something counts. Same argument as an example being run, applied
where `M31` could not reach.

**Nothing in `packages/` may depend on `examples/`.** An example is a host
written small: it may cost whatever a host costs — Phoenix, LiveView, Ecto, a
database — because none of it reaches a package. It is published nowhere, it is
copied rather than depended on, and it is allowed to be deleted. `examples.sh`
reads all three; ADR 0032 says why. An example is **run**, not read: the gate
executes the literal command each README tells a reader to type.

**`jsonb` is permitted in exactly five places** — a field type's `config`, a flow
edge's `guard`, an answer's `value`, ink `strokes`, and a draft's in-flight
`state`. Everything else is columns and rows. Reject a new `jsonb` column that is
not one of those five.

**Authorization fails closed.** With no `Access` implementation configured, every
action is refused. Never ship a permissive default.

**The library owns no identity.** No credentials, sessions, cookies, OAuth, JWT,
or user/role/tenant tables. Host references are opaque strings. `context` passed
to `Access.authorize/2` is `term()` and is never inspected.

**No client names.** This repository is public and derives from a client
engagement that must not be identifiable in it. No company or person names, no
service catalogues, no contract figures, and none of the engagement's identifier
schemes (`EK-`, `S-`, `AGG-`, `CTX-`, `H-`, `DEC-`, `U-` followed by a number).
The `neutrality` gate checks the schemes on every run, because a shape can live
in the script; it checks names only when somebody points `NEUTRALITY_DENYLIST`
at a list of them, and says on stderr when nobody has. `docs/adr/0034` records
why an unconfigured name half is a decision here rather than a gap.

**The library is Elixir, and one deployment's conditions are not a library
requirement.** Bytes are produced server-side. Before accepting any
architectural cost, apply the test from `docs/adr/0006`: *would this still be the
right shape for the third consumer, who has a good network and no tablet?* The
drift that test exists to catch is not a stray client name — it is measured
evidence, honestly cited, applied at the wrong scope.

That test catches a medium and misses a deliverable, so `docs/adr/0016` adds a
second: *does that consumer need this to **use** the library, or to **build their
product**?* If the second, it is an example or a guide. What the library is for
is `docs/design.md` §0, stated positively so it can be checked in both
directions.

**Identifiers are English.** Module, function, field-type and column names.
Localised text is content and belongs in example data or locale files.

## Commands

    mix gates                                  # format, compile, credo, coverage, dialyzer
    ./scripts/ci.sh [branch]                   # what CI says, job by job — not a gate, see below
    ./scripts/neutrality.sh                    # client-neutrality over the whole tree
    ./scripts/core-only.sh                     # the core builds with no runtime deps
    ./scripts/conformance.sh                   # both canon and flow corpora must be green
    ./scripts/tsa.sh                           # the RFC 3161 package carries no hex dependency
    ./scripts/examples.sh                      # the five examples, run the way a reader runs them
    ./scripts/guides.sh                        # every elixir block in every guide, executed
    ./scripts/docs.sh                          # paths, counted claims, and no container started by hand
    ./scripts/adopt.sh                         # what a consumer gets: the tarballs, built and built against
    python3 scripts/vector-coverage.py         # regenerate spec/vectors/coverage.md
    python3 scripts/vector-coverage.py --check  # fail if it is stale, or a citation is unresolvable
    python3 scripts/adr-index.py               # regenerate docs/adr/README.md
    python3 scripts/adr-index.py --check       # fail if it is stale

`neutrality.sh` takes `NEUTRALITY_DENYLIST` pointing at an out-of-tree file of
names, one per line. Without it the identifier schemes are still checked and the
script says on stderr that no name was — see `docs/adr/0034`, which also records
why it stopped failing there.

## Definition of done

Every milestone's own checklist, plus three implicit criteria that are never
restated: all gates green, no `TODO` or `FIXME` in shipped code, and no public
function without documentation. A red gate means not done, whatever the
checklist says.

## Closing a milestone

In this order, and the review is not optional:

1. All gates green — `mix gates` in every package, and **every** script under
   "Commands" above: `neutrality.sh`, `core-only.sh`, `conformance.sh`,
   `tsa.sh`, `examples.sh`, `guides.sh`, `docs.sh`, `adopt.sh`,
   `vector-coverage.py --check` and `adr-index.py --check`. Named rather than
   counted, because the count was wrong the first time a script was added — and
   this list then went out of date twice more, in `M31` and `M32`, which is why
   adding a script means editing this line in the same commit.

   **Locally *and* in CI**, and the second half is not a formality:
   `./scripts/ci.sh`, which reads the last run on a branch job by job and exits
   non-zero on any job that is not `success`. It is listed under "Commands" and
   is **not** one of the gates that list enumerates: it runs no code and proves
   nothing about this tree — it reports what GitHub did with it, which is the
   half a local run cannot reach. `M29` was closed reporting every gate green
   on the strength of local runs while `main` was red on four jobs — and a
   review does not catch it, because both reviews read the diff rather than the
   repository. A record that claims more than was checked is the defect class
   this project tracks in its own code.
2. **Run `/code-review` over the milestone's changes, before committing.** The
   gates prove the code compiles, is covered and type-checks; they do not read
   it. Every finding is either fixed or answered in writing under "Decisions
   taken" — a finding left neither fixed nor argued with is an open defect,
   and the commit waits. What the gates cannot see is exactly what a review
   catches: a function documented to return an error tuple that raises
   instead, an attribute nobody validated, a message that names the wrong
   cause.
3. **Then CodeRabbit, over the same range** — `coderabbit review --committed
   --base-commit <the sha before the milestone> --agent -c CLAUDE.md`, and it is
   the second of the two reviews step 1 says cannot catch a red CI. A reader
   with a different bias is worth the minute: between `M17` and `M34` the two
   of them found more than eighty distinct defects and repeated none, and four
   milestones running CodeRabbit's best findings were about **claims rather
   than code** — a sentence that is false in a way no gate can read. Its
   findings are answered on the same terms as the local review's: fixed, or
   argued with in writing.
4. Fill in "Decisions taken" in the milestone file. Anything contradicting
   `docs/design.md` gets an ADR **and** a correction to that document, never a
   note in the milestone file alone.
5. Flip the status in the milestone file and in `IMPLEMENTATION.md`, and move
   the `→ current` pointer to the next milestone, setting its file to
   `in-progress`.
6. Commit, with a message that says what was decided and why — not what was
   added.

## Handing the work on

A session ends when its context does, not when the work does, so most of this
tree was built across several. What the next one gets is pointers, plus numbers
**read from the tree at the moment of writing** — never carried over from the
prompt that started this session. `docs/adr/0033` is the argument: what a prompt
says about a repository can be wrong, and what the repository says about itself
is gated.

So a handoff names what to read first and why, says which gates were run and
where each was checked — the CI half by job rather than by a run's status, for
the reason in step 1 — and states what is left and whose it is, including
anything that is deliberately not the assistant's. What this repository already
carries is cited rather than restated: a copy is a second source of truth that
no script reads, which is how the trap list ended up in `docs/traps.md`.
