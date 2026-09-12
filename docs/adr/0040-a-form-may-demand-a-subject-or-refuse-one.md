# 0040 — A form may demand a subject, or refuse one, and the check is presence

Date: 2026-09-13 · Status: accepted · Extends `docs/design.md` §3 · Concerns
`M42`

## Context

`EhSurveys.Grant`'s `subject_ref` is `String.t() | nil` and `docs/design.md` §3
says `nil = anonymous, and that is legal`. Both answers work and always have:
a public satisfaction survey carries no subject, and an authenticated host puts
whatever its own records call the person on the grant when the fill opens.

What no definition could say is which of the two its form **demands**. The
consequences are three, and the first is not recoverable:

- A form whose whole value is anonymity — a whistleblowing channel, a staff
  survey nobody may be traced through — could be filled with a `subject_ref` by
  a host that simply passed one. The record then names somebody the form
  promised not to, and a sealed record is never corrected, only superseded.
- A form that must name a respondent, below the levels that already insist on
  one, could be filled anonymously. The omission surfaces when somebody tries
  to use the record as evidence, which is the worst moment to find out.
- Two hosts running the same published version could disagree about which it
  was, and the definition's checksum would not tell them apart, because a
  convention that is not in the definition is not in the checksum.

`:signed` and above already refuse an anonymous grant (`EhSurveys.Grant.check/2`),
so the gap is narrower than it looks: it is the declaration, not the mechanism.

## The decision

**One definition member with three states**, beside `signature_required` and
meaning the same kind of thing — not what the library can prove about who
answered, but what the form's own rule insists on:

```elixir
subject_required :: :required | :forbidden | :either
```

`:either` is the default. It is a real answer rather than a missing one — the
author did not constrain the respondent's identity and the host decides per
fill — and it is what every definition written before the member existed meant.
It is therefore **not** in `@enforce_keys`, unlike the four members that are
there because none of them has a defensible default.

`EhSurveys.Definition.publish/2` refuses the one combination that contradicts
itself: `:forbidden` at `:signed` or above, where the level already demands a
signatory the library can name. Refused at publication and not at fill time, by
ADR 0027's rule — a property of the form is checked while the author can still
fix it, not with a respondent waiting at a desk. The message names both halves
and prescribes neither, because lowering the level and dropping the demand are
both legitimate and the library does not know which was meant.

The two fill-time rules are `EhSurveys.Grant.check/2`'s, where the ladder's own
refusal already lives and where `EhSurveys.Draft.new/1` and
`EhSurveys.Submission.complete/2` both already ask.

The member is inside the checksum serialisation, which moves from `d3` to `d4`.
Old tags keep verifying under themselves, as they have since `M14`.

## The check is presence, and that is the whole of the claim

This is the argument the milestone was held open for, because **the library
owns no identity** and `CLAUDE.md` makes that an invariant. The library can see
whether a `subject_ref` is present. It can see nothing whatever about whether
that string names a person, so `subject_ref: "anonymous"` satisfies `:required`
and a host determined to defeat the declaration will defeat it.

It is worth having anyway, on `signature_required`'s grounds and no stronger
ones. That member records a demand for wet ink, which no assurance level can
satisfy and no code can enforce, because a demand nobody wrote down is a demand
that gets forgotten. `subject_required` buys the same three things: the demand
travels with the published version, it sits inside the checksum, and two hosts
running one version cannot quietly disagree about what it asks for.

What it is **not** is a security control, and `EhSurveys.Definition`'s
documentation says so where a reader will meet it rather than only here. A
guarantee nobody can honour is worse than no guarantee, and this ADR exists so
that the next reader arguing for a stronger check finds the reason it was not
taken.

It governs `subject_ref` and nothing else. `operator_ref` and `device_ref` are
not the respondent — the staff member who unlocked a kiosk is not the person
answering — and `identity_method` stays required at every level, because a form
that admits anonymous respondents still records how it admitted them.

## What the alternatives would have cost

**Nothing, and a documented convention.** Cheapest, and it leaves the third
consequence above exactly where it was: outside the definition, outside the
checksum, and different in every host.

**Two booleans, one to demand and one to forbid.** Both can be set at once, so
it needs a rule to forbid a state the three-state member cannot express. A
shape that requires a rule against itself is the wrong shape.

**A check that reads the string.** Rejected on the invariant. Any rule about
what a `subject_ref` *means* is the library learning what a person is, which is
the host's and stays the host's.

**On the grant rather than the definition.** That is the convention this
decision replaces: the grant is what a host supplies per fill, and the point is
that the form says what it demands once and every fill is held to it.

## What this does not do

It does not touch `spec/`. `subject_ref` in the record is `string | null` and
frozen; a definition member is not a record member, and no vector moves.

It does not reach the descriptor. By the time a fill has one, the declaration
has been enforced at draft open and there is nothing left for it to decide. A
host that wants to tell a respondent the form is anonymous reads the definition
it published.

It does not change what `:signed` and above already refuse. That rule keeps its
own reason and its own message, and is asserted separately so that folding it
into this member cannot be mistaken for a simplification.
