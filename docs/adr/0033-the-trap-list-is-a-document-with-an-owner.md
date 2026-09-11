# 0033 — The trap list is a document with an owner

Date: 2026-09-11 · Status: accepted · Records where the accumulated list of
traps lives, and what checks it · Concerns `docs/traps.md`

## Context

Every milestone since `M16` has ended by adding to a list of things that had
already gone wrong: an OTP function that raises where its documentation says
`false`, a gate that passed because it had stopped looking, a fixture whose
default carries a scope nobody expects. The list is now a hundred and four
entries and it has never lived in this repository. It has been carried from one
working session to the next in the handoff prompt.

That has already cost something measurable. At one handover the list was
consolidated from a hundred-odd entries to twenty-five, because a prompt has a
budget and a list does not. The entries that went were not the ones that had
stopped being true; they were the ones that were longest to restate. A record
kept where it competes for room with everything else is a record that gets
shortened by whoever is busiest.

`M33` — the documentation milestone — was told to decide where the list should
live, and closed without doing it. The instruction was in the prompt rather than
in the milestone's scope and was never moved into it. That is worth writing down
because it is the same failure the list itself is about: a thing everybody
assumed somebody was holding, held by nobody.

The list is not an invariant and it is not a decision. `CLAUDE.md` states rules
that must never be broken; a trap is not a rule, it is a place where the obvious
reading of an API or a script is wrong. An ADR says what was decided and why; a
trap decides nothing. So neither of the two documents that already exist for
"things a contributor must know" is the right home, and that is precisely why
the question stayed open for four milestones.

## Decision

**The list lives in `docs/traps.md`**, as a fourth genre in `docs/` alongside
intent, decisions and work orders.

Three properties made it the choice rather than the least bad option.

**It has an owner.** The reader of `docs/traps.md` is whoever is about to touch
a part of this tree, and the file is grouped so that person reads one section
rather than all of it. `CLAUDE.md`'s "Where to start" now names it, which is the
only mechanism in this repository that reliably gets a document read. Every
other candidate had no such reader: a prompt is read by whoever happens to
inherit it, and a section appended to `CONTRIBUTING.md` is read by someone
looking for how to run the tests.

**It is checked where it can be checked.** `scripts/docs.sh` resolves every
repository path a document names, and `docs/traps.md` is full of them — a trap
that sends a reader to a file that no longer exists is worse than no trap. Four
counted claims are added to `scripts/docs-check.py` at the same time, all of
them things the traps assert about the tree and all of them things that have
already changed at least once: the nineteen `EhSurveys.Store` callbacks, the
four mocks that implement it, the ten `EhSurveys.Access` actions, and the schema
version. A fifth counts the traps themselves; it compares the document with
itself and catches only the entry appended without updating the sentence, which
is worth its one line and nothing more.

**It is not a closed record.** `docs/adr/` and `docs/milestones/` are exempt
from those checks for a reason this file has to be on the other side of: a
closed record keeps its text, and a plan names what has not been built. A trap
list is neither. It is edited, entries are corrected, and an entry that has
stopped being true is a defect rather than history. So it belongs in the checked
set, and putting it in `docs/adr/` would have moved it into the exempt one — a
second reason beyond "these are not decisions".

**Numbers are stable, and a retired entry keeps its number**, the way
`IMPLEMENTATION.md` keeps a retired milestone's row. Entries cite each other;
renumbering to close a gap breaks every citation at once.

## Alternatives rejected

**A section in `CONTRIBUTING.md`.** Its "What the gates will refuse" is the
nearest thing that exists, and the traps are arguably its second half. But that
document is short on purpose and is the one a first-time contributor reads
end to end; a hundred and four entries would make it a reference nobody
finishes. Short documents stay read.

**A record under `docs/adr/`.** These are not decisions, they carry no
alternatives and nothing was weighed. And the directory is exempt from the
checks that are half the value of writing the list down at all.

**Keeping it in the handoff prompt.** Legitimate only if recorded as a decision
with a reason, which is what made it worth taking seriously. It fails on both
counts above — no owner and no checking — and it has already demonstrably lost
content once. What it has going for it is that a prompt is read at the start of
every session and a file is not; the answer to that is the line in `CLAUDE.md`,
which is the same answer this project already gives for `spec/` and for the
invariants.

## Consequences

`docs/` now has four genres rather than three, and `README.md`'s tree listing,
`CONTRIBUTING.md`'s "Where code goes" and `CLAUDE.md`'s "Where to start" each
name the new one.

`scripts/docs-check.py` grows five counted claims, and `CLAUDE.md`'s sentence
enumerating that fixed set is corrected in the same commit — the same discipline
the file already demands when a script is added, for the same reason: the
enumeration is the only place a reader learns what is checked.

The handoff prompt should now carry a pointer rather than the list. That is the
point: what a prompt says about a repository can be wrong, and what the
repository says about itself is gated.
