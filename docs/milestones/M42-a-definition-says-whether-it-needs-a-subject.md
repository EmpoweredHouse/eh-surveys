# M42 — A definition says whether it needs a subject, or refuses one

Phase: 3 · Estimate: 2d · Status: done · Depends on: M08, M18, and M21
for the rule it extends

> This file **was** a reservation: a goal, the constraints that were already
> settled, and no Definition of done, because the gap was real and the shape of
> the answer was not settled — there was a strong precedent for one shape and a
> real argument against it, and picking between them was the work rather than a
> preliminary to it.
>
> **The shape was agreed on 2026-09-13 and the rest was written then**, in a
> commit touching this file alone. The paragraphs above "The shape, agreed" are
> the reservation as it stood and are not edited to fit what was chosen.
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

## The shape, agreed

**Agreed on 2026-09-13: one member with three states, `subject_required`.**

```
subject_required :: :required | :forbidden | :either
```

It sits beside `signature_required` and means the same *kind* of thing: not
what the library can prove about who answered, but what the form's own rule
insists on. `:either` is the default and is what every definition in this tree
means today.

Three shapes were on the table and the other two are left standing, because the
argument is what a reader will want when they ask why a presence check that can
be defeated was worth adding.

**1. One member, three states.** Agreed. It cannot be set to a combination that
means nothing, and it reads beside the field it is modelled on.

**2. Nothing — a documented convention.** Cheapest today, and it leaves the
reservation's third symptom untouched: two hosts running the same published
version disagree about what it demands and the checksum does not tell them
apart. A convention that is not in the definition is not in the checksum.

**3. Two booleans, one to demand and one to forbid.** Rejected. Both can be set
at once, which needs a rule to forbid a state that shape 1 cannot express.

The question the reservation said the work had to answer — whether a presence
check is worth having when a host that wants to defeat it can pass
`subject_ref: "anonymous"` — is answered **yes, on `signature_required`'s
grounds and no stronger ones**. A demand for wet ink cannot be enforced either.
It is recorded because it travels with the published version, sits inside its
checksum, and a demand nobody wrote down is a demand that gets forgotten. It is
not a security control, and criterion 9 puts that sentence where a reader will
meet it rather than only here.

**The argument this reservation predicted it would miss is criterion 7.** The
member is not only a struct member: `EhSurveys.Postgres.Store`'s
`@definition_columns` names every one of them, so the PostgreSQL package takes
a new schema version — and every version's SQL is frozen once it ships. The
estimate moved from unknown to 2d on finding it.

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

Written after the shape was agreed and before any of the code, in a commit
touching this file alone.

**1. One member, three states, and its name is not `identity`.**
`subject_required :: :required | :forbidden | :either` on
`EhSurveys.Definition`, beside `signature_required` and typed the way that one
is — `signature_rule` has a `subject_rule` for a neighbour. Not
`identity_required`: `CLAUDE.md` reserves identity for the thing this library
does not own, and this member governs the presence of `subject_ref` and
nothing else. A name that promised more would be the first sentence a reader
believed.

**2. It defaults to `:either` and is not in `@enforce_keys`.** The four
enforced keys are enforced because none has a defensible default. This one has:
`:either` is what every definition in the tree means today, and it is the
honest name for *the author did not say* — which is a real answer, not a
missing one, for a form embedded in a host that has already authenticated the
respondent. The counter-argument is that silence is the dangerous default for
exactly the whistleblowing case this milestone exists to serve; it is answered
in writing rather than by enforcement, because an author who needs a form to be
anonymous is the author who will say so, and making every author of a
satisfaction survey answer a question about anonymity turns the field into
noise.

**3. The contradiction is refused at publication.** `:forbidden` with
`assurance` at `:signed` or above is incoherent rather than merely
unenforceable — the level already demands a signatory the library can name —
and it is the case the reservation named as the one this milestone must answer.
`EhSurveys.Definition.publish/2` refuses it, by `docs/adr/0027`'s rule: a
property of the form is checked while somebody can still fix it, not with a
respondent waiting at a desk. The message names both halves and does not
prescribe which to change, because lowering the level and dropping the demand
are both legitimate fixes and the library does not know which the author meant.

**4. The two fill-time rules go where the existing one already is.**
`EhSurveys.Grant.check/2` gains `:required` with `subject_ref: nil` refused,
and `:forbidden` with a `subject_ref` present refused. There rather than
anywhere else because `EhSurveys.Draft.new/1` and
`EhSurveys.Submission.complete/2` both already call it — the enforcement points
are built, and a third would be the second differently-worded rule about the
same thing that settled constraint 5 forbids.

**5. The rule that already exists keeps working, and is asserted separately.**
A `:signed` definition with `subject_required: :either` still refuses an
anonymous grant, for its own reason and with its own message. It is asserted on
its own because it is the rule a host actually depends on today, and the way to
break it is to quietly fold it into the new member and call that a
simplification.

**6. The member is inside the checksum, and the tag moves to `d4`.** The
reservation's third symptom — two hosts running one published definition,
disagreeing about what it demands, with nothing to tell them apart — is
answered only if the member is serialised. `M14` and `M36` are the precedent
for the bump, and `d1`, `d2` and `d3` checksums keep their own tags and keep
verifying, which is what makes the scheme additive. Nothing frozen moves: no
vector in `spec/vectors/` pins a definition checksum and neither spec names
one, which was read from the tree rather than assumed.

**7. PostgreSQL goes to schema version 6, additively.**
`EhSurveys.Postgres.Store`'s `@definition_columns` gains one, so `v06.sql` and
its `down` are added and no earlier version's SQL is touched. The column is
**nullable, and `NULL` means `:either`** — `CLAUDE.md`'s rule for a schema
change against protected rows, and it agrees with the struct's default instead
of needing a second story about what absence means. Trap 74 says the schema is
at version 5 and says 6 after this; `migration_test.exs` moves with it and
asserts `Schema.latest/0` rather than a literal, which is trap 75. No `jsonb`:
this is a column, and the five permitted places do not include it.

**8. What `:forbidden` does not reach is decided rather than omitted.** It
governs `subject_ref`. It does **not** govern `operator_ref` or `device_ref` —
the staff member who unlocked a kiosk is not the respondent, and a form that
wants neither recorded has a host that can decline to supply them. It does
**not** govern `identity_method`, which stays required at every level, because
a form that admits anonymous respondents still records how it admitted them.
`one_per: :subject` needs no new rule: `EhSurveys.Grant.new/1` already refuses
it without a subject, and a test says so rather than a paragraph.

**9. What the member is worth is written where a reader meets it.** The
reservation asks for this and the documentation is the place, not this file:
the library can see whether a string is present and can see nothing about
whether it names anybody, and `subject_ref: "anonymous"` satisfies a presence
check. `EhSurveys.Definition`'s moduledoc says what the member is — a demand
recorded so it travels with the published version and sits inside its checksum
— and says in the same breath that it is not a security control, on
`signature_required`'s precedent, which cannot be enforced either and is
recorded anyway.

**10. An ADR, and `docs/design.md` §3 extended in the same commit.** This is
the nearest anything has come to the "library owns no identity" invariant, so
the presence-check argument is priced in a decision record rather than left in
a milestone file. §3's grant block reads `subject_ref: "u_8f3a" | nil, # nil =
anonymous, and that is legal` — still true, and now incomplete, because whether
it is legal **for a given form** is something a definition may now decide.
`CLAUDE.md` requires the ADR and the correction together.

**11. An example demonstrates the refusal, and the floor moves by what
changed.** `examples/kiosk`'s `Kiosk.Form` is where the legal gate is already
argued at length and is the likeliest home; the work confirms that rather than
this file deciding it. `scripts/examples.sh`'s floor for whichever example it
is moves by however many checks change, and by no more.

**12. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list` and `gh run view <id> --json jobs`,
read job by job rather than by the run's status. Kill anything on 4041 and 4042
first.

**13. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing under "Decisions taken". A
CodeRabbit run that dies in transport reports zero findings and looks exactly
like a clean review, so `{"type":"complete","status":"review_completed"}` is
checked before a result is recorded, and a transport failure is retried.

**14. The plan closes.** `M42` is marked done here and in
`IMPLEMENTATION.md`, and the table then carries **no `→ current` at all** —
which is what it did the last time this plan was complete, and the prose below
it says so. The pointer does not move to `M34`: publication is one command, it
is the only irreversible action in the plan, and it is the maintainer's.

## What this milestone deliberately does not do

**Put the member on the grant.** Settled constraint 3, and it is the convention
this milestone exists to replace.

**Put the member on the descriptor.** A fill's descriptor carries
`%{slug, version}` and what the next question needs to be drawn; by the time
one exists, the declaration has been enforced at draft open and there is
nothing left for it to decide. A host that wants to tell a respondent the form
is anonymous reads the definition it published. Written down so it is a line
somebody drew rather than a thing nobody thought of.

**Check that a `subject_ref` identifies anybody.** It cannot, it must not
start, and criterion 9 is where that is said out loud instead of implied by
silence.

**Touch `spec/`.** Settled constraint 2. `subject_ref` in the record stays
`string | null` and frozen; a definition member is not a record member, and a
milestone that needed a vector edited would have changed what a record says.

## Decisions taken

**1. The member is `subject_required`, not `identity_required`.** It governs
the presence of `subject_ref` and nothing else, and `CLAUDE.md` reserves
identity for what this library does not own. A name that promised more would
be the first sentence a reader believed. `docs/adr/0040` records the shape and
prices the three it rejected.

**2. It defaults and is not enforced.** The four enforced keys are enforced
because none has a defensible default; `:either` is one. The counter-argument
— that silence is the dangerous default for the whistleblowing case this
milestone exists to serve — is answered by the fact that an author who needs a
form to be anonymous is the author who will say so, while making every author
of a satisfaction survey answer a question about anonymity turns the field into
noise.

**3. The estimate moved from unknown to 2d, and criterion 7 is why.** The
member is not only a struct member: `EhSurveys.Postgres.Store`'s
`@definition_columns` names every one of them, so the PostgreSQL package took
schema version 6 and every version's SQL is frozen once it ships. This is the
argument the reservation predicted it would miss, and it was found before the
criteria were written rather than during the work.

**4. The HTTP layer was in scope and the descriptor was not.** A host driving
the library over JSON could not have declared the member at all without
`EhSurveys.Authoring.Params` and `EhSurveys.Web.Json` carrying it, which would
have defeated the milestone for that host — and `M40`'s property, *what comes
back is what a second POST would accept*, would have quietly round-tripped a
declaration to its default. The descriptor is the other way: by the time a fill
has one, the declaration has been enforced at draft open and there is nothing
left for it to decide.

**5. Version 6's `down` asks its question of the column.** Version 6 adds no
table, so the table-shaped emptiness check would have passed vacuously — a
check that looks like one and is none.

## What the two reviews found

Both ran. `/code-review` found two; CodeRabbit completed on the first attempt
— `{"type":"complete","status":"review_completed","findings":2}` — and found
two more. Nothing repeated.

**Fixed — the version 6 `down` refused every database this library had written
to.** It asked whether any row carried a non-NULL `subject_required`, but the
store writes `'either'` for a definition whose author declared nothing, so one
ordinary definition was enough. It now asks for a declaration that is not the
default. **Its test had passed because the fixture inserts the row with raw SQL
that omits the column**, leaving `NULL` — the one shape that cannot exercise
the check. The test now writes both shapes an undeclared row can have.

**Fixed — `Atom.to_string(nil)` wrote the string `"nil"`.**
`EhSurveys.Store.Definition.t()` permits `nil` for the member, because the
column is nullable and absent means `:either`; the Postgres store then tripped
the column's own CHECK with a raw `Postgrex.Error` instead of storing an
absence.

**Answered, not fixed — CodeRabbit asked for `d1`, `d2` and `d3` serialisers
alongside `d4`, so that old definitions stay verifiable.** They are not
verified. `EhSurveys.Definition.checksum/1`'s own documentation says the
checksum is **not load-bearing**: a record carries its own question text
(`spec/canon-v1.md` §6.5.1) and is verifiable without the definition it was
made against, and the only comparison in the tree recomputes a definition
published in the same run. An old tag identifies what a checksum *was hashed
with*; it has never meant that a later release can reproduce it. `M14` and
`M36` made the same bump and neither added a legacy serialiser. And `M34` is
`publication outstanding`, so no `d1`, `d2` or `d3` checksum exists outside
this repository's history.

**Answered, not fixed — CodeRabbit asked `Store.Definition.to_rows/2` to
validate `subject_required` before the row reaches the database.** Measured on
2026-09-13 against PostgreSQL: a hand-built definition carrying
`signature_required: :maybe` and one carrying `subject_required: :maybe` both
raise `Postgrex.Error` on `put_definition/2`. This is a pre-existing property
of that write path shared by every enumerated member, not something this
milestone introduced. Validating one of them would imply its neighbours are
validated when they are not, which is worse than an inconsistency that is at
least uniform. It belongs to a change that validates all of them, and that is
not this one's.
