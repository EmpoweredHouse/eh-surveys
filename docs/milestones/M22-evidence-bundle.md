# M22 — The evidence bundle

Phase: 4 · Estimate: 3d · Status: in-progress · Depends on: M11, M20 and M21

> This file is a **reservation**, not a work order, and it is written the way
> `M21`'s was: the constraints that are already settled are recorded, so that
> the work order written when the work starts inherits them rather than
> rediscovering them. Whoever starts `M22` writes the rest, and
> `CLAUDE.md`'s rule applies — if these reads are not enough to begin, fixing
> this file is the first task.

## Goal

Hand out everything a reader needs to check a record without this library, as
**data**: the bytes, the digest and the projection a renderer would draw from,
with a documented layout.

## Read first

`docs/design.md` §1.1 (what each level does not prove), §2.7 and §4;
`spec/canon-v1.md` §6.3, §6.5.1, §8.1 and §8.2 (a record is self-sufficient,
and what may be verified against what); ADR 0016 (what `M22` was narrowed to,
and why `M23` and `M24` are not it), ADR 0021 (`{:export_evidence, id}` is one
of the ten actions), ADR 0022 (what an old record keeps, which is the property
this bundle rests on) and ADR 0027 (`:signed`'s requirements, whose evidence
this hands out); current `EhSurveys.Verification`, `EhSurveys.Descriptor` and
`EhSurveys.Results`.

## What is already settled, and is not to be reopened

**It is a data structure and a documented layout, not an archive writer.**
ADR 0016 narrowed it to exactly that when it retired `M23` and `M24`. No zip,
no tar, no file handles, no PDF, no HTML: the library starts nothing and
writes nothing to disk.

**No markup.** §4 promises a frontend contract with "no markup, no CSS
classes, no framework assumptions", so a renderer in the library contradicts
that sentence rather than extending it. The renderer is about twenty lines in
an example (`M31`).

**The action already exists.** `{:export_evidence, id}` has been in the
`Access` vocabulary since `M18` and is one of ADR 0021's ten. Authorisation
fails closed through it like every other; `M22` adds no eleventh action.

**Verification is `M20`'s and is not re-implemented.** `EhSurveys.Verification`
already answers what can and cannot be checked here, including the
`:not_checked` an unknown algorithm or a newer canon version earns.

**A `:plain` record has no bytes and no digest.** Whatever the bundle is, it
has to say that honestly rather than presenting an absence as a failure — the
same distinction `Verification` already draws.

## The decision this milestone must not make by accident

**Whether the bundle is a second source of truth.** `canon-v1` §8.2 forbids
verifying a record against a reconstruction, and `EhSurveys.Submission.load/1`
is careful about the direction: the digest is checked against the **stored**
bytes, and the re-encoding is a separate question. A bundle that handed out a
projection and invited a reader to digest *that* would undo it. Whatever
shape the bundle takes, the bytes in it are the record's own, and the
projection beside them is labelled as what it is.

## Definition of done

To be written when the work starts.

## Decisions taken

None yet.
