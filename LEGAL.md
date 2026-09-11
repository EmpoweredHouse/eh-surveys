# What this library is evidence of

**Who this is for.** The engineer who is going to be asked a legal question
about a record this library produced — by a lawyer, a regulator, an auditor, or
somebody's solicitor — and who would rather know the answer beforehand.

**What this is not.** It is not legal advice and it is not a disclaimer. It does
not tell you whether your form is enforceable in your jurisdiction, because that
depends on your jurisdiction, your document and your process, and this project
has none of the three. What it can tell you is exactly what the software did,
what that is evidence of, and which of the questions you will be asked are
answered by the library and which are answered by you.

Every claim below is argued somewhere with more care. The ladder is in
[`README.md`](README.md); the decision about which rung to declare is in
[`guides/choosing-a-level.md`](guides/choosing-a-level.md); the reasoning is in
`docs/adr/`. Nothing here restates those tables, and if a fourth copy of them
ever appears, one of the four is already wrong.

## The short version

| Question you will be asked | Answered by |
|---|---|
| Has this record changed since it was recorded? | the digest — `:sealed` and above |
| What exactly was this person shown? | the record itself; it carries the text |
| Which version of the form did they answer? | the record; it is pinned, and versions are immutable |
| Did they refuse, skip, or never see that question? | the path; those are three recorded outcomes |
| Was this signed after the fact? | `:timestamped`, and **nothing below it** |
| Did this specific person sign it? | **your identity process** |
| Was that person who they said they were? | **your identity process** |
| Was the timestamp authority in good standing then? | **nothing here archives it** — `docs/adr/0031` |
| Was any of it true? | **nobody.** A digest secures content, not truth |

The last row is not a joke. A perfect digest over a fabricated record is a
perfect proof of a fabrication, and it is worth saying to a room before somebody
else says it.

## What the record contains, and why that matters

A record is **canonical bytes** plus a **tagged digest** over them, from
`:sealed` upward. The bytes carry, for every question the respondent was
presented with: its key, the **label and hint as they were shown**, the gate,
the option labels in the order they were offered, the answer, and the outcome —
answered, skipped, refused or presented.

That design decision is the one that matters in a dispute. A digest over
`{"q7": true}` secures a mapping and not a meaning: six years later, the form has
been re-worded twice and nobody can say what `q7` asked. Because the text is
inside the payload, **a reader holding only the bytes and the published
specification can verify and render the record without consulting any table of
yours** — including after you have gone out of business.

Two consequences worth being able to state:

- **Re-wording a question later cannot change what an old record says.** A
  published definition is immutable, a change is a new version, and a completed
  fill is pinned to the version it was made against.
- **A refusal is recorded as a refusal.** Not as an empty field. A form that
  cannot express "I would rather not say" either loses that fact or lies about
  it, and losing it is the failure that shows up in the dispute.

The byte format is `spec/canon-v1.md` — 111 numbered clauses — and it is frozen.
It is accompanied by an 86-vector corpus that any independent implementation can
run to prove it agrees. That is what makes "here are the bytes, check them
yourself" an offer rather than a phrase.

## What each rung is evidence of

**`:plain`** — that an answer is stored in your database. This is evidence about
your database. It is what a satisfaction survey needs and it is not what a
consent form needs.

**`:sealed`** — that the content has not changed since it was recorded.
Specifically: the stored bytes hash to the stored digest, and the digest is
tagged with the algorithm that produced it. Verification reads the **stored
bytes** and nothing else — it cannot be confused by a driver, a column type or
an encoder, because it does not touch them. This is the rung most documents
should be at, and it costs nothing.

**`:signed`** — that a signature was captured, with a stated `signer_role` and a
stated `identity_method`, and that all of it is inside the sealed content. What
it is evidence *of* is a declaration of intent made at your counter or on your
page. **It is not evidence of who made it**; see below.

**`:timestamped`** — that the content existed no later than a stated moment,
within a stated tolerance, attested by a third party who has no interest in your
dispute. Where that third party is a qualified authority under eIDAS this
carries a legal presumption; elsewhere it is ordering evidence, which is often
all that is needed.

**`:qualified`** — written form under eIDAS. A documented seam in this version
and not an implementation. If you need it, you need a trust service provider and
this library is not the thing standing between you and one.

## What no rung is evidence of, and what you must have instead

**Identity.** The library collects no credentials, has no user table, runs no
session, and takes no view on who is filling anything in. It records
`identity_method` — a string **you** choose — at every level, with no default,
so that the record says how you believed you knew who was answering. A
photographic identity check, a staff member watching, a signed-in account, a
link sent to a verified address and "we did not check" are all legitimate values,
and the last one is legitimate precisely because it is honest.

If you are asked "how do you know this was them?", the answer is your process.
The library's contribution is that it refused to let you leave the field blank.

**The signature is geometry.** Strokes of `[x, y]` points, normalised, plus the
size of the surface. **No pressure, no timing, no velocity, no tilt.** This is
deliberate and it cuts both ways, so be ready to say both halves: those data
would not identify a person in any way a court has found reliable, and
collecting biometric characteristics raises a data-protection question with no
offsetting benefit. What the geometry is good for is that it is inside the
sealed content and can be redrawn faithfully at any size, years later.

**Time, below the top rung.** A `:sealed` record's `submitted_at` is a field
your own server wrote. The digest proves that field has not changed since —
which is a different claim from the field being right. If the dispute is about
*when*, you need `:timestamped`.

**The authority's standing, at the top rung.** `:timestamped` proves the content
existed no later than the moment the token states. It does **not** prove the
signing authority's certificate had not been revoked by then, because nothing
here captures revocation data at stamping time. `docs/adr/0031` says why —
briefly, capturing it is an HTTP fetch to a third party at the worst possible
moment, and a CRL obtained later cannot answer the question either, because a
CA may drop an expired certificate's entry. If that gap matters to you, archive
the revocation information yourself alongside the token.

## Erasure, and the one place two obligations point opposite ways

A sealed record cannot be redacted. Altering the content breaks the digest,
which destroys the property the record exists for — so "just remove that field"
is not available, and a system that offered it would be one whose proofs meant
nothing.

What this library does instead:

- **`:plain` records can be erased.** The row goes, and a **tombstone** stays,
  keeping the digest, the definition reference and the ground for erasure — so
  the fact that a record existed and was erased survives.
- **From `:sealed` upward, `erase/2` refuses**, and it refuses *with a reason*.
  Where a statutory retention covers the record it refuses with a date.

That refusal is a feature you will have to defend, so the argument is worth
having ready: it is not "our storage does not support that". It is that the
record was made under a guarantee of immutability, that the data subject was
told so, and that the lawful basis for keeping it is the obligation the
retention period expresses. `docs/adr/0022` is the long form, and it is the
document to read before you answer an erasure request about a sealed record.

A correction is a **new record that supersedes the old one**. Both remain. That
is also the honest answer to "we entered the wrong name": the history is part of
the evidence.

## What you have to do, that this cannot do for you

1. **Decide the level per form, and write down why.**
   [`guides/choosing-a-level.md`](guides/choosing-a-level.md).
2. **Have an identity process, and name it** in `identity_method`.
3. **Keep the bytes.** A rendered document — a PDF, a printed page — is a
   derived view. Reproduce it from the record; never the other way round.
   [`guides/producing-a-document.md`](guides/producing-a-document.md).
4. **Verify on a schedule**, so that a storage failure is something you find
   rather than something a claimant finds.
   [`guides/running-verification.md`](guides/running-verification.md).
5. **Know your retention periods**, and declare them, because that is what makes
   an erasure refusal answerable.
6. **Do not claim more than the rung you chose.** The table at the top of this
   file is the list of things somebody will eventually ask you to substantiate.

## What keeps this document honest

`scripts/docs.sh` checks that every path named here exists, and that the counts
in its fixed set match the repository — which does **not** include every number
above: `canon-v1`'s 111 clauses are checked by nobody, and are safe only because
a published specification is frozen. **Nothing checks whether the sentences
above are true** — that is what review is for, and it is why this document
points at `docs/adr/` for every argument rather than restating one. If you find
a claim here that the code does not support, that is a defect in this file and
worth reporting as one.

Apache-2.0. See [`LICENSE`](LICENSE). The licence's warranty disclaimer is the
warranty disclaimer; this document is not trying to be a second one.
