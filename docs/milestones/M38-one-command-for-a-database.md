# M38 — One command for a database, and one for the app

Phase: 8 · Estimate: 1d · Status: done · Depends on: M31, and M37 for the
studio entry

> This file is a **reservation**, not a work order, written the way every one
> since `M21` has been. It is unusual in one way and the reason is worth
> stating: it exists **before the pointer reaches it**, which
> `IMPLEMENTATION.md` says not to do — a detailed work order for three months
> out commits us to being wrong in a specific way. This is not three months
> out, it is the same phase, and its constraints were found while reserving
> `M37` rather than while planning `M38`. Written down now they are inherited;
> left in a conversation they are rediscovered, and the thing rediscovered is a
> defect somebody already reproduced.
>
> `Status: todo` is the word `IMPLEMENTATION.md` already uses for a row nobody
> has started. No new vocabulary, and the file flips to `in-progress` when the
> pointer arrives.
>
> Every reservation so far has missed one argument that turned out to matter,
> and the ledger is in `M37`. Expect one here too. This one is small enough
> that the likeliest miss is about what a reader *does next* rather than about
> what the files contain.

## Goal

Five `docker run` blocks become one `docker compose up -d`, and the two
examples that start a server become two entries in `.claude/launch.json`, so
that getting this repository running is one command for the database and one
for the app.

## The defect this milestone exists to fix

It is not tidiness. The four blocks disagree, and a reader who follows two
documents in sequence hits it:

    CONTRIBUTING.md                        --name eh-surveys-postgres
    packages/eh_surveys_postgres/README.md --name eh-surveys-postgres
    examples/headless/README.md            --name eh-surveys-example-postgres
    examples/kiosk/README.md               --name eh-surveys-example-postgres
    examples/studio/README.md              --name eh-surveys-example-postgres

**Five, and this file said four until the criteria were written.** `M37` added
the fifth after this reservation existed, which is the defect reproducing
itself inside the document that describes it: a sentence copied a fifth time,
and nothing counted. Read from the tree on 2026-09-11.

All five bind `127.0.0.1:55436:5432`, with the same image and the same
password. So they describe **one** database under **two** names, and the two
cannot run at once. Somebody who sets up the repository from
`CONTRIBUTING.md` and then opens an example's README runs the second command
and is told the port is allocated — a message about a port, when the true
situation is that the container they already have is the one they need. The
failure is at the exact moment a newcomer is least equipped to read it, and
nothing in the repository is wrong except that the sentence was written twice.

`M32` found the same class of thing in a package file list and `M33` in a path
nobody resolved. This is the third: a document duplicated until the copies
drifted, with no gate over the part that drifted, because no gate counts
container names.

## Read first

`CONTRIBUTING.md`'s setup section and the three other blocks above, together,
which takes two minutes and is the whole brief. Then `docs/adr/0032` for what
an example may cost — a compose file is a host cost and lands in the same
category as Phoenix and Ecto — and `scripts/examples.sh` for how the gate
obtains a database today, which is `EH_SURVEYS_DATABASE_URL` and not Docker: CI
supplies a service container and this milestone must not make the gate depend
on `docker`.

`examples/kiosk/config/runtime.exs` for the port convention, and
`docs/traps.md`'s group `## The documents, and the checkers over them`, because
this milestone edits four documents and one of them is checked.

## What is already settled

**1. One service, one name, one port, one volume.** `docker-compose.yml` at the
repository root: `postgres:16`, `127.0.0.1:55436:5432`, password
`local_test_only`. The port and password do not change, because every
`EH_SURVEYS_DATABASE_URL` already written in this tree — in four documents, in
`packages/eh_surveys_postgres`' test default, and in two examples' runtime
configuration — names them. A compose file is not an opportunity to renumber a
port.

**2. It replaces rather than supplements.** All four sites say the same
sentence afterwards. Two routes to one state is how these drifted into two
names in the first place, and adding compose beside `docker run` would leave the
defect in place with a third way to reach it.

**3. The gates do not learn about Docker.** `scripts/examples.sh` and
`scripts/postgres.sh` take a URL and must keep taking a URL. CI uses a service
container, a contributor uses compose, and a contributor with PostgreSQL already
running uses neither — three ways to satisfy one environment variable, which is
what the variable is for.

**4. `.claude/launch.json` follows the port convention already in the tree.**
Kiosk reads `KIOSK_PORT` and defaults to 4041; studio takes `STUDIO_PORT` and
4042. Two entries, `runtimeExecutable: "mix"`, `runtimeArgs: ["phx.server"]`,
each with its matching `port`. No entry for `plain` or `branching` — they start
no server, and an entry that launches nothing is a menu item that fails.

**5. That file is committed, and is named where somebody will see it.**
`.gitignore` does not mention `.claude/`, which is the right default here: this
is a shared affordance for anybody opening the repository in Claude Code, not
one person's local setup. But **nothing checks it and nothing runs it**, so it
is named in `CONTRIBUTING.md` beside the compose command, or it is a file
nobody knows exists. A convenience that is discovered by accident has the
maintenance cost of a feature and the value of a comment.

**6. No container for a timestamp authority.** `M37` wires `:timestamped`
against a public URL supplied by the reader. A TSA in compose would be either a
network dependency in disguise or a certificate authority somebody has to
maintain, and ADR 0030 already declined to put either into the gates.

**7. The studio entry waits for the studio.** This milestone can be done in two
halves and the compose half does not depend on `M37`; if `M37` is retired, the
`launch.json` entry for studio goes with it and `kiosk` keeps its own.

## Scope

In: `docker-compose.yml`; `.claude/launch.json`; the replacement of all five
`docker run` blocks; one sentence in `CONTRIBUTING.md` naming `launch.json`;
and — widening what this file reserved — the one addition to
`scripts/docs-check.py` that criterion 8 argues for.

Out: a Dockerfile for the library or any example; a compose service for
anything but PostgreSQL; any change to how a gate obtains a database; `.envrc`,
`Makefile`, `justfile` or any other second way to run the commands that already
exist.

## Definition of done

Written before any of the work, in a commit touching this file and nothing
else. `IMPLEMENTATION.md` already carries `→ current` here, moved when `M41`
closed, so there is nothing to flip alongside them.

The sentence this file already committed to stands as the first of them.

**1. A reader's path is executed, not read.** Run the command in
`CONTRIBUTING.md`. Then, **without starting anything else**, run the README
command of every part that needs a database — `packages/eh_surveys_postgres`,
`examples/headless`, `examples/kiosk`, `examples/studio` — and all four
succeed against the one container that is already up. Recorded in the closing
commit as having been done, with what was run, because reading the files is
what produced two names for one database and reading them again would prove
nothing.

**2. Five blocks are replaced, not four, and none is supplemented.** The fifth
is `examples/studio/README.md`, added by `M37` after this file was written;
the count above was corrected in the same commit as these criteria. Afterwards
no tracked Markdown starts a database any way but the one, which criterion 8
makes checkable.

**3. The port and the password do not move.** Twelve occurrences of `55436`
across nine files — five documents, three `runtime.exs` and
`packages/eh_surveys_postgres/test/test_helper.exs` — already name them, and a
compose file is not an opportunity to renumber a port. Read from the tree
while writing these criteria; if the number has changed by the time the work
starts, the number is what is wrong, not this criterion.

**4. The database stays as disposable as `--rm` made it.** Every block today
is `--detach --rm`, so a `docker stop` takes the data with it, and
`scripts/postgres.sh` calls what it wants "a disposable PostgreSQL test
database". A named volume would quietly change that: the second run would meet
the first run's schema, and a test suite that assumed a clean database would
fail for a reason nobody could see in the diff. So either the service declares
no volume, **or** the milestone states in writing what now survives and what
the reader types to be rid of it. Either way `CONTRIBUTING.md` carries the
teardown command, which today only `packages/eh_surveys_postgres/README.md`
does.

**5. No gate learns about Docker.** `scripts/examples.sh` and
`scripts/postgres.sh` still take `EH_SURVEYS_DATABASE_URL` and still refuse
without it, and CI's service container — `postgres` on 5432, password
`postgres`, nothing to do with 55436 — is untouched. Asserted by running both
scripts green against a database that compose did **not** start, because that
is the third of the three ways the variable exists to serve.

**6. `.claude/launch.json` has exactly two entries and both actually start.**
`kiosk` on 4041 and `studio` on 4042, matching the `KIOSK_PORT` and
`STUDIO_PORT` defaults in the two `runtime.exs` files. Each is launched and its
port is seen to answer. An entry that launches nothing is worse than no entry,
and nothing in this repository would notice one: `launch.json` is run by a tool
and read by no gate.

**7. It is named where somebody will see it.** One sentence in
`CONTRIBUTING.md`, beside the compose command. This is the whole of what makes
the file discoverable, since nothing runs it and nothing checks it.

**8. The drift cannot come back silently, and this widens the reserved Scope.**
One line in `scripts/docs-check.py`: **no tracked Markdown contains `docker
run`.** A prohibition rather than a count, because the failure mode is a sixth
block appearing, and the fix for five copies is not a sixth place to keep them
consistent.

  The Scope this file settled did not list a gate, and this is a deliberate
  departure rather than an oversight. The argument is the file's own diagnosis:
  *"a document duplicated until the copies drifted, with no gate over the part
  that drifted, because no gate counts container names."* A milestone that
  removes today's five copies and leaves the sixth ungated fixes an instance
  and not the class, and `M32` and `M33` are the two previous instances.
  CLAUDE.md anticipates the cost exactly — "a count nobody added to that set is
  a count nobody checks, and adding one is a line in `scripts/docs-check.py`".

  **One line and not two.** The obvious second is a counted claim over
  `CONTRIBUTING.md`'s "PostgreSQL for the two that need it", which looks stale
  beside three examples that need a database. It is not: the two are
  `scripts/postgres.sh` and `scripts/examples.sh`, the only two of the thirteen
  commands above it that require `EH_SURVEYS_DATABASE_URL`, and that sentence
  must still read true after the block beneath it is replaced. Checked while
  writing these criteria, and recorded because the misreading is the natural
  one.

**9. No ADR is expected.** Nothing here contradicts `docs/design.md`, and
`docs/adr/0032` already settled what an example may cost. If compose or
`launch.json` turns out to argue with either, that is an ADR and a correction
to the document, not a note in this file.

**10. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list` and `gh run view <id> --json jobs`,
read job by job.

**11. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing under "Decisions taken".

**12. `M38` is marked done here and in `IMPLEMENTATION.md`, and the pointer
moves to a milestone that has an id.** Not to `M42` unless its shape has been
agreed with the user first — it is a reservation on purpose and its own file
says so. Naming the successor is part of closing this milestone, not part of
writing these criteria, and the candidate with neither id nor criteria is the
four assurance levels in `examples/studio`.

## What these criteria deliberately do not require

A `Makefile`, a `justfile`, an `.envrc`, or a second command that wraps the
first — the Scope rules them out and settled constraint 2 is the reason: two
routes to one state is how this started.

A compose service for anything but PostgreSQL, and in particular not a
timestamp authority. Settled constraint 6 and `docs/adr/0030`.

A gate that runs `docker`. Criterion 5 forbids it, and criterion 1 is
deliberately a **person doing it once** rather than something CI repeats: CI
has a service container and will never take the reader's path, so a gate
claiming to check that path would be checking something else.

## Decisions taken

**The fix reproduced the defect it was fixing, and `/code-review high` caught
it.** Compose names the project after the directory it runs from. With
`container_name` pinned, a second checkout — or a git worktree, which this
repository is in fact developed in — resolved to a different project, tried to
create `eh-surveys-postgres` a second time, and failed with *"container name is
already in use"*. That is this milestone's own defect one noun along: a reader
who started the database in one directory and followed a README in another
would be told about a clash instead of being handed the container they already
have. `name: eh-surveys` at the top of the file pins the project, and the
second directory now answers `Running`. Reproduced against the daemon before
the fix and after it.

**`container_name` is kept rather than letting compose generate one.** Two
documents already told readers to type `eh-surveys-postgres`, and
`eh-surveys-postgres-1` would make `docker ps` a small puzzle for no gain. With
the project name pinned, the two settings agree instead of fighting.

**The teardown is `docker compose down -v`, and the `-v` is load-bearing.**
Criterion 4 offered two ways to keep the database as disposable as
`--detach --rm` made it, and the first — declare no volume — turned out not to
be enough. The file declares none; the `postgres` image declares one itself, so
the container gets an **anonymous** volume regardless, and a plain
`docker compose down` leaves it dangling with the whole database in it.
Measured: after `down` the volume was still listed, after `down -v` it was
gone. So the criterion is met by the second route — what survives is stated in
writing, in `CONTRIBUTING.md` where a reader meets it and in the compose file
where somebody would otherwise "simplify" the flag away.

**A command was lost and the gate stops it coming back.**
`packages/eh_surveys_postgres/README.md` used to end with *"For PostgreSQL 18,
use image `postgres:18` and a different container name/port"* and a block a
reader could copy. The prohibition means no document may carry that block
again, so the README now says what to do in prose and not how. That is a real
cost and it is deliberate: CI covers 16 and 18, the compose service is the
local one, and a second service in the file would be the second route to one
state that settled constraint 2 exists to refuse. Recorded rather than
softened, because the next person to want it will read this.

**`.claude/launch.json` runs `sh -c "cd examples/<name> && mix phx.server"`.**
The tidier spelling is `mix cmd --cd`, and it is unavailable: `mix cmd` has to
run inside a Mix project and there is no `mix.exs` at the repository root. The
entries are checked by nothing, so both were started through the tool that
reads the file — `reused: false` each time — and both ports were seen to answer
`200`.

**The Scope widening is the one criterion 8 argued for and no more.** One check
in `scripts/docs-check.py`, whose file list already excludes `docs/adr/` and
`docs/milestones/` — which is what lets this file keep quoting the five blocks
it removed. Adding a third kind of check made `CLAUDE.md` and `CONTRIBUTING.md`
describe the gate incompletely, so both were corrected in the same commit; a
gate that does more than its description is the drift this repository spends
its documents on.

**CodeRabbit found nothing**, over `6bd45ef..0ffdfe0`.

## What the next milestone inherits

Nothing blocking. The one thing worth knowing is that `scripts/examples.sh`
starts the kiosk and studio endpoints on 4041 and 4042, so a server left
running from `.claude/launch.json` makes it fail with `:eaddrinuse` — which
happened once while closing this milestone, because the two entries had just
been demonstrated. `docs/traps.md` 108 and 109 already carry the class.
