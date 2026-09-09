# 0023 — A tenth action, and two sweeps that ask nothing

Date: 2026-09-10 · Status: accepted · Extends ADR 0021
· Amends `docs/design.md` §2.5, §3 and §5 · Concerns `M20` and `M35`

## Context

ADR 0021 closed `EhSurveys.Access` at nine actions and said the set is closed on
purpose: an action this library does not know is refused before the adapter is
asked, so a typo in a caller cannot become a question a host answers by
accident. `M20` adds three surfaces, and each of them has to be placed against
that set:

- **erasure of a stored record** (ADR 0022), which names one record and one
  actor and is irreversible;
- **verification** of stored records against their own bytes;
- **orphan reporting** — which host references no longer resolve (design §2.5).

Two of the three do not fit the nine, and the reason they do not fit is the
decision worth recording.

## The decision

**One new action.**

```
{:erase, id}
```

Ten, not nine, and this is the first extension since 0021. It is its own
authority rather than a reading of an existing one, for the reason `correct` is
separate from `complete`: nothing about permission to answer, to revise or to
export implies permission to remove. A host that folded erasure into
`{:correct, id}` would be saying that whoever may file a correction may also
delete, which is not what anybody means by either.

Both shipped adapters refuse it on the day it is added, without either file
being edited: `EhSurveys.Access.Public` and `EhSurveys.Access.Invitation` refuse
by **allow-list**, which is what that shape is for, and an existing test asserts
that every action outside a shipped adapter's `granted/0` is refused.

**Verification and orphan reporting ask nothing, and that is not an omission.**

They take the reading `EhSurveys.Fill.sweep/2` already established. A sweep
names no fill and no actor: it is a whole-store operation a host schedules from
its own worker, having already decided to run it. An authorisation question with
nothing to authorise about is one the adapter could only answer by guessing, and
a library that asked it would be training hosts to write `_ -> {:ok, grant}` for
the case where the question is meaningless.

What makes that safe is what the two return, and it is a constraint on the
implementation rather than an observation about it:

- **Verification returns verdicts.** Per record: whether the stored bytes
  verify against the stored digest, and — separately — whether the normalised
  rows still re-encode to those bytes. No answer value, no canonical bytes and
  no projection leaves the sweep. The bytes are read, hashed and discarded
  inside it.
- **Orphan reporting returns references and counts.** It reports which
  `subject_ref`, `operator_ref` or `device_ref` no longer resolves and how many
  rows carry each. It reads no answer.

A per-record verification on demand is deliberately **not** offered. It would be
a read of one named record, and that is `{:read, id}` — `M35`'s action, with the
filters, paging and scope isolation a read path needs. A caller already holding
a record verifies it with `EhSurveys.Submission.verify/1`, which needs no store
and asks nobody, because getting the record past `{:read, id}` was the
authorisation.

**Erasure gets no HTTP route.** ADR 0019 requires that the router adds no
capability the Elixir API lacks; it does not require the reverse, and
`EhSurveys.Fill.fields/2` and `EhSurveys.Fill.sweep/2` already have no route.
An erasure is irreversible, is carried out on a determination somebody made
about one person's request, and is not a self-service operation (ADR 0022) — so
the shipped router does not turn it into a `DELETE`. A host that wants one
mounts a route of its own around `EhSurveys.Erasure.execute/2`, which is a
decision it can find in its own diff.

## Consequences

`EhSurveys.Access.actions/0` returns ten. Every adapter written against the nine
keeps working and refuses the tenth, which is the property the allow-list rule
was bought for and the first time it has been collected.

The verification and orphan surfaces are ordinary functions a host calls from a
worker, plus a `mix` command each. Neither starts anything: design §5's "the
library starts nothing" is unchanged, and the parallelism inside a sweep is
`Task.async_stream/3` over a bounded window, owned by the caller's process.

**A sweep pages; it does not stream.** Design §5 said `Repo.stream/2` in a
transaction, and that is corrected there. `EhSurveys.Store` is a behaviour with
two unrelated implementations, and a lazy cursor whose validity depends on an
open transaction is not a shape a contract can carry — an in-memory store has
no transaction to be inside. So the store answers
`list_submission_ids/3`, a keyset page ascending by id, and the library windows
those pages through `Task.async_stream/3`. It is also the better operation: a
sweep over a large table holds no transaction open while it hashes, and a run
interrupted halfway can be resumed from the last id it reported.

`docs/design.md` §3 lists the actions and gains the tenth. §2.5 gains the
reference-resolution seam, which it named as a promise and did not have.

## Alternatives considered

**Add `{:verify, id}` as well.** Rejected. It is read-shaped, it overlaps
`{:read, id}`, and adding it here would settle by accident a piece of the read
vocabulary `M35` owns. A host that wants verification gated wraps the sweep in
its own authorisation, which it is already doing for the worker that calls it.

**Reuse `{:export_evidence, id}` for erasure.** Rejected on plain reading: an
export produces a copy and an erasure removes the original. Sharing one action
between them would mean no host could grant one without granting the other.

**Leave erasure unauthorized, like the sweeps.** Rejected. The sweeps are safe
to leave open because they name nobody and return no content; an erasure names
one record, acts on one person's request, and cannot be undone. It is the single
most consequential operation in the library, and it is the last one that should
be reachable by a caller nobody asked about.
