# M29 — The RFC 3161 spike, with an explicit go/no-go

Phase: 7 · Estimate: 2d · Status: in-progress · Depends on: M11 and M20

> This file is a **reservation**, not a work order, and it is written the way
> `M21`'s, `M22`'s and `M26`'s were: the constraints that are already settled
> are recorded, so that the work order written when the work starts inherits
> them rather than rediscovering them. Whoever starts `M29` writes the rest,
> and `CLAUDE.md`'s rule applies — if these reads are not enough to begin,
> fixing this file is the first task.
>
> Both preceding milestones met the limit of this pattern in the same shape: a
> reservation records the arguments somebody has already had, not a survey of
> the ones still waiting. `M22`'s first decision and `M26`'s second gate were
> both absent from their reservations. Expect one here too.

## Goal

Find out whether RFC 3161 on the BEAM is worth what it costs, and **record a
verdict** — go or no-go — in an ADR before any of `M30` is written.

## Read first

`docs/design.md` §1's ladder table (`:timestamped` adds an RFC 3161 token over
the digest with an archived certificate chain, proves the content existed no
later than a stated moment under a legal presumption, and is the first rung
that costs money), §1.1 (**a third-party timestamp is the only thing that
answers antedating, and nothing below it does**), §1.2's `:timestamped` bullet
(a configured timestamp client is checked at `publish/1`, never at completion)
and §1.3 (retroactive sealing is impossible); `spec/canon-v1.md` §6.8 and
§6.8.1 (`submitted_at` is the producer's observed moment and **is not evidence
of that time** — a server-observed time and any third-party timestamp are
recorded *outside* the payload) and §7 (the digest and its algorithm tagging,
which is what a token is taken over); ADR 0018 (signing is core, and why the
top two rungs are not), ADR 0016 (what `M30` was reduced to: requesting,
verifying, archiving and re-stamping **on demand**, with no scheduler), ADR
0022 (a sealed row is never touched, which constrains where a token can be
stored) and ADR 0025 (Ecto is a driver); current `EhSurveys.Integrity`,
`EhSurveys.Assurance` and `EhSurveys.Config`.

## What is already settled, and is not to be reopened

**It is not in the core.** ADR 0018 is explicit: a host wanting sealed records
and handwritten signatures with no vendor bill "must not acquire an RFC 3161
client". `:timestamped` is one optional package, and the core-only gate is what
enforces that.

**The token is outside the payload.** `canon-v1` §6.1 is frozen at fifteen
members and none of them is a token; §6.8.1 says a third-party timestamp is
recorded outside the payload, and §6.8 says `submitted_at` is not evidence of
the time it states. So a token is a **row beside the record**, never a payload
member, and any shape that needed a sixteenth member is a `canon-v2` question
rather than a milestone.

**`submission_hashes` was made a relation in the first migration for exactly
this.** `docs/design.md` §2.2: "over a decades-long retention you will add a
second digest over the same immutable bytes, and you cannot add a table to rows
you are forbidden to touch." A token, its chain and a re-stamp are additions of
that kind, and ADR 0022's invariant is why they cannot be columns on
`submissions`.

**The client is checked at publication, never at completion.** §1.2 gives the
reason and it is the same rule ADR 0007 and ADR 0027 applied: discovering a
missing configuration while somebody waits at a desk is the wrong time. A spike
that only proves a token can be fetched has not touched this.

**`M30` has no scheduler.** ADR 0016 cut it to requesting, verifying,
archiving and re-stamping on demand, for the same reason it cut the Oban
workers: the library starts nothing. Re-stamping is a function a host calls
from its own worker.

**The no-go branch is real and is already written down.** `IMPLEMENTATION.md`:
if RFC 3161 on the BEAM proves worse than expected, `:timestamped` ships as a
documented seam with an external-service adapter and the top rung of the ladder
waits. A spike whose only permitted answer is *yes* is not a spike, and this
one has somewhere to go.

## The decision this milestone must not make by accident

**What the spike is allowed to count as success.**

The easy half of RFC 3161 is getting a token: build a request over a digest,
post it to a timestamp authority, parse the response. A spike that did that,
reported *go*, and stopped would have answered a question nobody is at risk
from — and `M30` would then discover the hard half with the decision already
made and a package name already promised.

The hard half is **verification years later**, and it is hard for reasons that
are structural rather than incidental:

- a token is verified against the authority's certificate, and that certificate
  **expires**. The archived chain (§1's own table says "with archived
  certificate chain") is what makes a token verifiable after that, and
  archiving the right thing is a decision, not a download.
- verifying a token means ASN.1, `CMS`/`PKCS#7` and certificate-path
  validation. What OTP's `:public_key` supplies, what it does not, and what a
  pure-BEAM implementation would have to carry forever is the actual question
  this spike exists to answer.
- **re-stamping** is the operation that keeps a decades-old record provable,
  and it is a new token over the same immutable bytes — so it has to compose
  with ADR 0022's invariant rather than with a column update.

So the verdict has to rest on the half that outlives the vendor, and the work
order must state its success criteria **before** any code is written, because a
criterion chosen after a spike is a criterion chosen to be met.

Two things worth deciding deliberately rather than in passing while that
happens: whether a **no-go** ships the documented seam in this phase or defers
it, and whether the go branch commits to a package at all or to a behaviour
with one shipped implementation — ADR 0018's reasoning about what a host must
not be made to acquire cuts in both directions here.

## Definition of done

To be written when the work starts. Whatever else it contains, it contains an
ADR recording the verdict, because `M30` does not start until one exists.

## Decisions taken

None yet.
