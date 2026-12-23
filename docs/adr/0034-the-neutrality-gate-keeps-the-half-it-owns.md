# 0034 — The neutrality gate keeps the half it owns

Date: 2026-09-11 · Status: accepted · Records why `neutrality.sh` no longer
fails when no denylist is configured · Corrects `CLAUDE.md` and
`CONTRIBUTING.md` · Retires trap 12

## Context

`scripts/neutrality.sh` has two halves. One is structural: the engagement's
identifier schemes are shapes rather than words, so the script can carry them
itself and check them on every run. The other is a list of names — a company, a
person, a service — which the script cannot carry, because a public repository
holding the list of what must never appear in it is the leak it exists to
prevent. So the names live in a file outside the tree, named by
`NEUTRALITY_DENYLIST`.

That file was never written. The gate was built to fail without it, on the
argument that a gate protecting a public repository does not pass by default,
and the `neutrality` job has been red in CI since the day it was added — failing
before the script runs, on an empty secret. Fourteen of fifteen jobs green is
not a state a project can read: a permanently red job is indistinguishable from
a newly red one, and the discipline this repository keeps about reading CI by
job is worth nothing if one job's colour carries no information.

The name half was also asked to protect against something that has not
happened. The whole history as it stood at this record — every revision's content, every
commit message and every filename — was searched for the two names the
maintainer considers sensitive, case-insensitively and with looser variants.
Nothing was found. The scheme check has been green throughout on its own.

## Decision

**With no denylist configured, `neutrality.sh` runs the structural half alone,
says on stderr that no name was checked, and exits on that half's result.** With
one configured it behaves exactly as before. The gate is no longer failing
closed on missing data; it is reporting what it checked.

`NEUTRALITY_NAMES_UNCHECKED` goes with it. It existed to say "I know the names
are unchecked, run anyway", which is now what an unset `NEUTRALITY_DENYLIST`
already says.

**A configured denylist that yields no term still fails.** No denylist is this
decision; an empty one is somebody who meant names to be checked and has a
broken file or a mis-pasted secret, and a run over zero terms otherwise prints
the same "clean" as a run over all of them. The script counts what it read.

The CI job writes the denylist only when the secret carries one, and otherwise
prints that the scheme check is running alone. Filling the secret re-arms the
name half everywhere, with no further change.

**The invariant does not move.** `CLAUDE.md` still says no client names, and
that is still a rule somebody can break. What changes is the honesty of the
sentence next to it: the gate enforces the schemes mechanically and the names
only when somebody supplies them.

## Alternatives rejected

**Deleting the gate.** The structural half costs nothing to keep — no data, no
secret, no maintenance — and it is the half that catches the identifier schemes,
which are the likeliest thing to arrive by accident in a fixture. A rule with a
partial check is not the same as a rule with none.

**Writing the denylist.** It is ten minutes of work the maintainer has decided
against, for a risk the history says has not materialised. Recording that
decision is the point of this record; if the answer changes, the mechanism is
still here and the secret is the only thing missing.

**Leaving the job red and remembering why.** This is what the repository was
doing, and it is the option that costs the most: it spends the signal that makes
"read CI by job" worth doing.

## Consequences

Trap 12 said the job needs a secret rather than a patch, and that the gate must
not be made to pass by weakening it. That is exactly what this record does, on
the maintainer's decision rather than to get past a red build, so the trap is
retired by number and points here — a number stays stable, and a reader who
follows a commit message to 12 must land on why it stopped being true.

`CLAUDE.md`'s "Commands" section and `CONTRIBUTING.md` both described a gate that
fails without the variable, and both are corrected in this commit. `README.md`
describes it as a repository-wide content gate, which it still is.

A future engagement needing the name half gets it by writing the file and
setting the secret. Nothing else has to be rebuilt.

**Since 2026-12-23 the CI job reads the secret on `main` alone.** A pull request
brings its own copy of `neutrality.sh`, and what it proposes is public before any
check runs, so handing it the list protects nothing and shows the list to whoever
wrote the script. A pull request gets the structural half; filling the secret
re-arms the name half on `main` and wherever somebody sets the variable by hand.
This keeps the list from the script, not from a person who may push a branch here,
since a branch can change the workflow too. Holding it from both takes an
environment that only `main` may use, and a job of its own, on `main` alone, that
names that environment.
