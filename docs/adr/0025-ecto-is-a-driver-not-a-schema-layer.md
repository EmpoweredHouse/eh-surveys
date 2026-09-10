# 0025 — Ecto is a driver, not a schema layer

Date: 2026-09-10 · Status: accepted · Concerns `M16`, `M17`

## Context

`eh_surveys_postgres` depends on `ecto_sql` and `postgrex`. It contains no
`use Ecto.Schema`, no changeset, no `Ecto.Query` and no `Ecto.Multi`. Every
statement it runs is a string this package wrote, handed to
`Ecto.Adapters.SQL.query/3` with its parameters.

That has been true since M16 and was never written down anywhere. Anyone
reading the adapter has therefore had to reconstruct the reason, and the
reconstruction has two plausible endings. One is a deliberate boundary: Ecto
supplies the connection, the transaction and the migration runner, and stops
there. The other is an accident: the core has no dependencies, so nothing was
ever mapped, and the adapter simply inherited that. The difference decides what
happens the next time a version adds a table — the first ending says "write the
SQL", the second says "you may as well add the schema module now, since
somebody should have".

It is the first, and the reasons are worth keeping because they are not "we
prefer SQL".

## Decision

**Ecto is used for three things, and nothing else.**

`Ecto.Migration` and `Ecto.MigrationError`, because the host's migration runner
is Ecto's: `EhSurveys.Migration.up/1` is called from inside the host's own
`use Ecto.Migration` module, needs `repo/0` and `execute/1` from that context,
and refuses to run outside a transaction with the error that context expects.

`Ecto.Adapters.SQL.query/3`, as the single place a statement reaches the
database — once in `EhSurveys.Migration` and once in
`EhSurveys.Postgres.Store`.

`repo.transaction/1` and `repo.rollback/1`, because the host's `Repo` is where
the connection and the transaction scope live. `docs/design.md` §2.1 forbids
this library from starting a pool, so the unit it borrows has to be the host's
repository rather than a bare `Postgrex` connection.

**Nothing is mapped to a struct by Ecto.** Rows become library structs through
`EhSurveys.Store.Definition`, `EhSurveys.Store.Submission` and
`EhSurveys.Store.Draft`, which live in the core.

### What a schema layer would have to duplicate

The row shape is the library's, not the adapter's — ADR 0014 fixed that so two
adapters cannot normalise a definition two ways, and the in-memory store used
by the conformance suite shares those mapping modules with the PostgreSQL one.
Those modules are in a package with zero runtime dependencies, so they cannot
be Ecto schemas even if that were wanted. Adding schemas to
`eh_surveys_postgres` would therefore not replace the mapping; it would add a
second one, in one adapter only, that the conformance suite could not check —
and the first thing that drifts between two mappings of an append-only record
is the thing nobody notices until a digest fails.

### What a query layer would not have expressed anyway

The adapter's SQL is mostly not row selection. It is a transaction advisory
lock keyed by schema, slug and version (ADR 0012); a conditional `UPDATE ...
WHERE lock_version = $n`, which is the whole of the draft's optimistic
concurrency; table names built from a host-supplied, validated and quoted
schema prefix; and `jsonb` columns read as `::text` so a value does not depend
on which extensions the host's Postgrex type module carries
(`EhSurveys.Postgres.Json`). A query DSL would have had to be escaped for each
of those, and an escape hatch used on every write is not an abstraction.

### The database is the authority, so its errors are the interface

M16 put the immutability rules in triggers and constraints, where they hold
against a writer that is not this module. The adapter therefore reads failures
back out of PostgreSQL rather than predicting them: a `unique_violation` is
translated to a `{:conflict, reason}` by constraint name, and anything not on
that list is re-raised, because a check constraint this module tripped is a
defect in this module. Changeset-level validation would have sat in front of
that as a second, weaker copy of rules already enforced one layer down.

### The changeset shape is exported, not imported

The library speaks the ecosystem's dialect in the other direction. Errors are
`{field, {message, opts}}` throughout — the changeset shape — precisely so a
Phoenix host can render them in a form without glue (`docs/design.md` §5).
That is the interoperability Ecto was wanted for, and it is available to a host
whose storage is not PostgreSQL and not Ecto at all.

## Consequences

A new table means new SQL in a new frozen version file, and new column lists in
`EhSurveys.Postgres.Store`. That is the cost, it is paid per version, and it is
the same cost the frozen-SQL rule already imposes.

The dependency on `ecto_sql` is three call sites wide, so an Ecto major version
is a small, locatable change rather than a rewrite. It is also the reason the
pin can stay tight without much risk.

A host is still required to have an Ecto `Repo`, and that is deliberate: the
alternative is this library owning a second connection budget, which
`docs/design.md` §2.1 rules out. A host with no Repo implements
`EhSurveys.Store` instead — the third level of involvement — and the
conformance suite tells it whether it succeeded.

This decision would be worth revisiting if the mapping modules ever left the
core, because the argument above rests on them being shared and dependency-free.
Nothing plans to move them.
