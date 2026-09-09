# 0022 — Erasure refuses a sealed record, and says what to do instead

Date: 2026-09-10 · Status: accepted · Rewrites `docs/design.md` §2.6
· Concerns `M20`, `M22` and `M35`

## Context

Two sentences in this repository pointed in opposite directions, and `M20` is
the milestone where one of them had to give.

`docs/design.md` §2.6 said erasure **deletes the row** and writes a tombstone
carrying the digest, because a sealed record cannot be redacted without
destroying the digest it exists for. `CLAUDE.md` says **sealed rows are never
updated, deleted or backfilled**.

The database had already answered. `eh_surveys_protect_submission` raises on
`DELETE` when the row is `finalized` and its assurance is above `plain`, and
`eh_surveys_protect_content` does the same for the child rows. So §2.6
described an operation the application role has never been able to perform, and
the contradiction was not merely on paper: it was a documented feature with a
trigger standing in front of it.

Resolving it needed the data-protection question answered first, because
"append-only" is an implementation fact and the right to erasure is not
something an implementation fact settles.

## What the research changed

The obvious defence — *the store is append-only, so the record cannot be
deleted* — is **not available**, and writing this ADR without checking would
have shipped it.

The EDPB's guidelines on processing personal data through blockchain
technologies address exactly this shape of system, and hold that **technical
impossibility cannot be invoked to justify non-compliance**. A design whose
answer to an erasure request is "our storage does not support that" is not a
compliant design; it is a design that has moved its problem into the schema. So
the refusal below is justified by what is being refused and by what is offered
instead, never by what the tables happen to permit.

Three findings shape the decision.

**The exceptions are not incidental here — they are why the record exists.**
Article 17(3)(b) covers processing required by a legal obligation and 17(3)(e)
covers the establishment, exercise or defence of legal claims. A record is
sealed precisely because somebody expected to have to prove what it says. And
for `kind: :consent`, Article 7(1) obliges a controller to be able to
*demonstrate* consent, so the proof of a consent legitimately outlives the
consent itself — for as long as limitation-period reasoning supports and no
longer.

**The EDPB's own accepted alternative to deletion is unlinking.** Where the
data on an immutable ledger cannot be removed, the guidance points at deleting
the off-ledger data that ties a record to a person, so that what remains cannot
be attributed to anyone. That pattern is not a workaround this library would
have to grow: it is the shape the library already has. `canon-v1` §6.1 puts
`subject_ref` inside the payload, but a `subject_ref` is an **opaque host
reference** and the mapping from it to a person lives in the host's own tables,
which this library does not have, does not read and could not name (design §3).
The additional information of Article 4(5) is, by construction, somewhere else.

**A digest is pseudonymous, not anonymous.** `EhSurveys.Erasure.Tombstone`
claimed that "a digest is not usefully personal data". That is too strong: a
hash of personal data is consistently treated as pseudonymisation rather than
anonymisation, because a hash is reproducible and a holder of a candidate
record can confirm a guess against it. The claim is corrected rather than
repeated.

## The decision

**`EhSurveys.Erasure.erase/2` refuses a record from `:sealed` up, and the
library supports erasure at `:plain`.**

At `:plain` there are no canonical bytes and no digest; the record promises
only that an answer was stored, and deleting it destroys no proof because there
was none. `EhSurveys.Erasure.execute/2` deletes the record and its children and
writes a tombstone, in one transaction. Statutory retention refuses there too,
and refuses with the date the obligation lapses.

From `:sealed` up the answer is no, and it is no for three reasons that are
stated to the caller rather than implied.

**The library cannot make the determination.** Whether the erasure right
prevails over 17(3)(b) or (e) depends on facts about a dispute, a limitation
period and a controller's own assessment — none of which are in this library,
and none of which a `retention_years` column captures. A library that shipped
`delete/1` would make the easy path the one that destroys evidence, and would
be making that call on behalf of every host that called it.

**A store whose application role can delete sealed rows has no sealed rows.**
The value of the level is that the process handling requests *cannot* remove a
record. An application-role erasure API gives whoever compromises the
application the ability to destroy the record of what they did. That is not a
theoretical cost; it is the cost of the whole feature.

**There is a correct answer to give the person, and it is not silence.** This
is the question §2.6 asked and answered with a tombstone, and it deserves a
real answer rather than a refusal with a shrug. A host facing an erasure
request against a sealed record has three moves, in order:

1. **Unlink.** Delete the mapping from `subject_ref` to the person, in the
   host's own identity tables. The record then names a token nobody can
   resolve, which is the EDPB's own accepted route, and
   `mix eh_surveys.orphans` is the report of exactly those records — so the
   act is auditable rather than invisible. This is the ordinary answer and it
   is available today, with no library operation at all, because the library
   never held the link.
2. **Wait, with a date.** Where a statutory retention applies,
   `EhSurveys.Erasure.retained_until/2` says when it lapses, and the refusal
   already carries that date. Telling somebody *until when* is a materially
   different answer from telling them no.
3. **Decide, and act with authority the application does not have.** Where the
   controller determines the erasure right prevails over the evidential
   ground, the deletion is performed by the database owner — the role that may
   drop the trigger — and `EhSurveys.Erasure.Tombstone.of/3` stays public as
   the shape of the trace to leave behind. That is an irreversible,
   individually justified act, and requiring an authority the request handler
   does not hold is the correct place to put it.

Move 1 has a limit and this ADR states it rather than leaving a host to find
it: unlinking does not make the residue anonymous by itself. A free-text answer
may carry whatever a respondent wrote about themselves, and a small enough
population can be singled out from the answers alone. Whether what remains is
anonymous is the controller's assessment, and the library does not pretend to
have made it.

**Erasure is authorized.** `{:erase, id}` is a tenth `EhSurveys.Access` action —
ADR 0023 — and both shipped adapters refuse it.

## Consequences

`CLAUDE.md`'s invariant **stands unchanged**, and gains one clause naming
erasure so the question is not reopened by somebody reading §2.6 alone. This is
the rare resolution where the invariant needed no weakening: what was wrong was
the design document describing an operation the invariant forbids and the
schema prevents.

`docs/design.md` §2.6 is rewritten to say what actually happens.

`M22` and `M35` keep the property they were resting on: an old record still
verifies, because nothing in the library removes one.

The tombstone's `digest` member stays, and is `nil` for every tombstone the
library itself writes, since only `:plain` records are erased here and a
`:plain` record has none. It is not vestigial: it is the member that carries the
proof-side of move 3, where a host with database authority erases a sealed
record and leaves a tombstone naming which one. Its documentation says so, and
says that the digest is pseudonymous rather than anonymous.

`Erasure.erase/2` refusing a sealed record is a **behaviour change** to a
function shipped in `M12`. It previously produced a tombstone for any record
and left the deletion to a caller that did not exist yet. No caller existed, so
nothing breaks; what changes is that the decision now lives where it is
enforced.

## Alternatives considered

**Keep §2.6: a privileged erasure role with its own trigger exemption.** It
buys a role and `GRANT` story in the schema, a trigger that has to be
distinguishable from a bypass, and a sealed record that a privileged path in
the *application's* deployment can remove — which is the property `M22`'s
evidence bundle rests on. It also does not avoid the hard question: somebody
still has to decide whether the erasure right prevails, and moving that
decision behind a role in the library does not make it the library's to make.

**Refuse, and say nothing about what to do instead.** Rejected because it is
the answer that reads as compliant and is not: the EDPB position above is that
a system may not answer an erasure request with its own storage model. A
refusal is defensible only alongside the routes that are open, which is why
they are named here and in the module documentation rather than left as
folklore.

**Redact the sealed record in place, keeping the digest row.** Rejected on the
original ground, which has not changed and is worth keeping written down: the
digest would then verify nothing, and a record that neither proves anything nor
has been erased is worse than either obligation asked for.

## Sources

- Regulation (EU) 2016/679, Articles 7(1), 7(3), 17(1), 17(3)(b) and 17(3)(e),
  and Article 4(5) on pseudonymisation.
- EDPB, *Guidelines 02/2025 on processing of personal data through blockchain
  technologies* — that data protection principles are not negotiable, that
  technical impossibility does not excuse non-compliance, and that deleting the
  off-ledger data which links a record to a person is an accepted route.
- EDPB, *Guidelines 01/2025 on Pseudonymisation* — that data remains personal
  while it can be attributed with additional information held elsewhere, which
  is why hashing is pseudonymisation and not anonymisation.
