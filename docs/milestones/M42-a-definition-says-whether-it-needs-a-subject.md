# M42 — A definition says whether it needs a subject, or refuses one

Phase: 3 · Estimate: unknown · Status: in-progress · Depends on: M08, M18, and M21
for the rule it extends

> This file is a **reservation**, not a work order: a goal, the constraints that
> are already settled, and no Definition of done. Whoever starts `M42` writes
> the rest, and `CLAUDE.md`'s rule applies — if these reads are not enough to
> begin, fixing this file is the first task.
>
> It is a reservation rather than a work order on purpose. The gap is real and
> the shape of the answer is not settled: there is a strong precedent for one
> shape and a real argument against it, and picking between them is the work
> rather than a preliminary to it.
>
> Every reservation so far has missed one argument that turned out to matter.
> `M22` missed which action an export asks, `M26` its second carry gate, `M29`
> where the request bytes are posted, `M30` that a gate resting on a missing
> contract checks nothing, `M31` that the invariant it was most likely to break
> was enforced by nobody, `M32` that the package file list it was about to edit
> was already wrong, `M33` that the path checker could be demonstrated rather
> than argued, `M34` a version requirement that did not match the tree, `M37`
> that three of its own criteria were unmeetable the day they were written.
> Expect one here too.

## Goal

An author can declare that a form **must** identify who answered it, or that it
**must not** — and publication and completion enforce the declaration, rather
than every host arriving at its own convention.

## What is already supported, and this is most of it

The gap is narrower than it looks, and stating it precisely is half the work.

**Anonymous is already legal.** `EhSurveys.Grant`'s `subject_ref` is
`String.t() | nil`, and `docs/design.md` §3 says `nil = anonymous, and that is
legal` in as many words. A public satisfaction survey has no subject and the
library has always allowed one.

**Identified is already legal**, and is the ordinary case: the host puts
whatever its own records call the person on the grant, once, when the fill
opens. The library never parses it.

**The two are already mutually exclusive with the signed tiers.**
`EhSurveys.Draft` refuses an anonymous grant at `:signed` and above, because a
signature whose signatory cannot be identified is not a documentary-form
signature. `one_per: :subject` likewise requires one, since anonymously it
would produce no dedup key while looking as though it did.

**What is missing is the declaration.** `EhSurveys.Definition` has ten members —
`slug`, `kind`, `assurance`, `signature_required`, `validity`, `retention`,
`questions`, `entry`, `edges`, `sections` — and none of them says anything about
the respondent's identity. So:

- A form that **must** be anonymous — a whistleblowing channel, a staff survey
  whose whole value is that nobody can be traced — can be filled with a
  `subject_ref` by a host that simply passed one, and nothing refuses it. The
  record then identifies somebody the form promised not to.
- A form that **must** identify — a consent at `:sealed` rather than `:signed`,
  where the level does not already demand it — can be filled anonymously, and
  the omission is discovered when somebody tries to use the record.
- Two hosts running the same published definition can disagree about which it
  is, and the definition's checksum will not tell them apart.

## The precedent, and the argument against it

`signature_required` is the precedent and it is a close one. It sits beside
`assurance` and means something deliberately different: **`assurance` is what
this library provides; `signature_required` is what the document's governing
rule demands.** A form demanding wet ink cannot be honoured at any level,
because that requirement is physical — and the field exists so the demand is
recorded rather than lost. `examples/kiosk`'s `Kiosk.Form` argues it at length.

An `identity_required` member would sit exactly there: not what the library can
prove about who answered, but what the form's own rule insists on.

The argument against, and it is why this is a reservation: **the library owns no
identity.** `CLAUDE.md` makes it an invariant — no credentials, no sessions, no
user tables, host references are opaque strings, and `context` is `term()` and
never inspected. A member that says "this form must know who answered" is close
to the line, because the library cannot check the claim: it can see whether a
string is present, and it can see nothing about whether that string identifies
anybody. `subject_ref: "anonymous"` satisfies a presence check and defeats the
purpose.

So the question the work has to answer is whether a presence check is worth
having when it can be defeated by a host that wants to defeat it — and the
honest answer may be yes, on the same grounds as `signature_required`, which
also cannot be enforced and is recorded anyway because a demand nobody wrote
down is a demand that gets forgotten.

## Read first

`docs/design.md` §3 in full — the identity boundary, `subject_ref`, `one_per`,
and the sentence that anonymous is legal — and §1.1 for why `:signed` refuses
it. `CLAUDE.md`'s "The library owns no identity", which is the invariant this
milestone is nearest to.

`spec/canon-v1.md` §6.2 for `subject_ref` in the record, and the fact that it is
`string | null` and **frozen**: whatever this milestone decides, the record's
shape does not change, and a definition member is not a record member.

`EhSurveys.Definition`'s members and `signature_required`'s documentation, which
is the precedent; `EhSurveys.Grant`; `EhSurveys.Draft`'s refusal of an anonymous
grant from `:signed` up, which is the enforcement point that already exists and
is where a new one would go; `docs/adr/0021` and `docs/adr/0027` for how the
`identity_method` argument has already been had once.

## What is already settled, and is not to be reopened

**1. The library still owns no identity.** No credentials, no sessions, no user
table, and `context` stays `term()`. Whatever is added is a **declaration by the
author**, checked for presence and nothing else.

**2. `spec/` does not change.** `subject_ref` in the record is `string | null`
and frozen. A definition member is not a record member, and a milestone that
needed a vector edited would have changed what a record says.

**3. It is a definition member, not a grant option.** The grant is what a host
supplies per fill; the point of this is that the **form** says what it demands,
once, and every fill is held to it. Putting it on the grant would be the
convention this milestone exists to replace.

**4. Published definitions stay immutable.** A form that changes its mind about
identity is a new version, like every other change.

**5. `:signed` and above keep their existing refusal.** Whatever is added must
be consistent with it rather than a second, differently-worded rule about the
same thing — and the interesting case is a form that demands anonymity at a
level that already demands a subject, which is a contradiction publication
should refuse at authoring time.

## Definition of done

To be written when the work starts.

Whatever else it contains: it says what the member is worth given that the
library cannot check the claim behind it, and it answers the case where a form
demanding anonymity is authored at a level that refuses it — because that is the
one combination that is incoherent rather than merely unenforceable.

## Decisions taken

None yet.
