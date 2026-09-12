# 0039 — The top rung is refused at publication, not warned about

Date: 2026-09-12 · Status: accepted · Narrows `docs/design.md` §6 · Concerns
`M45`, and `M44` for the demonstration that found it

## Context

`EhSurveys.Assurance` gives `:qualified` the configuration key
`:qualified_signer`, and `EhSurveys.Config.contract/1` answers `:none` for it —
there is no behaviour to implement, and the module says so deliberately rather
than pretending otherwise. So `Config.usable?/2` and `Config.configured?/2`
agreed, and **any module at all satisfied the level**.

Measured while closing `M44`, and executed by `examples/studio`'s `mix demo`:

    qualified, nothing configured        REFUSED, naming :qualified_signer
    qualified, qualified_signer: Studio  PUBLISHES
    a fill against it, completed         SEALS, claiming :qualified

`Studio` implements nothing. Nothing in `EhSurveys.Submission`, `Integrity` or
`Evidence` treats the level differently, and `spec/canon-v1.md` §6.2 puts it
**inside the signed payload** "so that a record states its own level". So the
sealed bytes asserted `qualified` and no qualified electronic signature existed
anywhere.

`docs/design.md` §6 already said *"No qualified seals in v1 — seam only"*. It
was true as a statement of intent and the code did not enforce it.

## The decision

`EhSurveys.Definition.publish/2` **refuses** `:qualified`, whatever is
configured. `EhSurveys.Assurance.produced?/1` is where the fact lives, so the
ladder module is what knows which rungs this library delivers, and
`validate_configured/2` skips a level it answers `false` for — otherwise one
definition would collect two errors and one of them would tell the author to
configure their way out of something configuration does not reach.

The refusal's message says the seal is not produced and names what to drop to.
It deliberately does **not** name the key: a remedy that is not one is worse
than none.

Three reasons, in the order they carried the decision.

**The damage is permanent and lands in the record.** The specs are frozen and
old records must keep verifying under the version they were written with,
forever. Every other defect in this repository is fixable afterwards; a record
sealed claiming `:qualified` is not.

**The window cost nothing exactly once.** `M34` is `done, publication
outstanding` — nothing is on hex, so nobody has configured the key. After the
first publish this same change breaks a real host, and the argument for making
it weakens with every release.

**The document already said it.** This makes the code agree with a sentence
that was already written, rather than the sentence describe a hope.

## What the alternatives would have cost

**Naming a behaviour** — `EhSurveys.Qualified.Signer`, the way `M30` named
`EhSurveys.Timestamp.Client` — is refused for `docs/design.md` §4's reason: a
behaviour whose only implementations would live outside the library, for a
service nobody here has talked to, buys nothing over a documented function to
call. `M29` is the precedent that a spike comes before a name, and no spike has
happened. This ADR does not close that door; it declines to open it blind.

**Leaving it and documenting the seam loudly** is the status quo plus words,
and `CLAUDE.md` is explicit that a record claiming more than was checked is the
defect class this project tracks in its own code.

**Warning at publication** was the closest call, because the library already
does exactly that next door: `EhSurveys.Definition.unproven/1` warns when a
level proves less than the questions imply. It does not transfer, and the
reason is in that function's own comment — it warns because *the library cannot
know what a form is for*, and a satisfaction survey at `:plain` asking for
consent is a real form somebody meant. Nobody means "claim `:qualified` and
produce nothing". Where intent is knowable, a refusal is honest and a warning
is an invitation.

## What this does not do

The level stays in the ladder. `EhSurveys.Assurance.levels/0` still answers
five, `cost_profile/1` still describes what `:qualified` would need, and
`spec/canon-v1.md` is untouched — **a rung that is declared and cannot be
reached is a different thing from a rung that does not exist**, and the specs
describe five.

`:qualified_signer` stays in `EhSurveys.Config` for the same reason: it
describes what the level would need if somebody built one. It is a seam
publication declines to cross rather than a switch, and `Config`'s moduledoc
now says so beside the paragraph explaining why it checks nothing.

Nothing touches a record that already exists. Sealed rows are never updated,
and anything sealed at `:qualified` before this keeps verifying under the
version it was written with.
