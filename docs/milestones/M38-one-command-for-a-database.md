# M38 — One command for a database, and one for the app

Phase: 8 · Estimate: 1d · Status: in-progress · Depends on: M31, and M37 for the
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

Four `docker run` blocks become one `docker compose up -d`, and the two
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

All four bind `127.0.0.1:55436:5432`, with the same image and the same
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

In: `docker-compose.yml`; `.claude/launch.json`; the replacement of all four
`docker run` blocks; one sentence in `CONTRIBUTING.md` naming `launch.json`.

Out: a Dockerfile for the library or any example; a compose service for
anything but PostgreSQL; any change to how a gate obtains a database; `.envrc`,
`Makefile`, `justfile` or any other second way to run the commands that already
exist.

## Definition of done

To be written when the work starts.

Whatever else it contains: a reader who runs only the command in
`CONTRIBUTING.md` can then run **every** example's README command without
starting a second container, and that is established by doing it rather than by
reading the files — because reading the files is what produced two names for one
database.

## Decisions taken

None yet.
