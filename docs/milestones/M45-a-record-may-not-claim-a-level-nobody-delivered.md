# M45 — A record may not claim a level nobody delivered

Phase: 3 · Estimate: ? · Status: todo · Depends on: M08 for the ladder, M21 for
the signed tier, M44 for the demonstration

> This file is a **reservation**: a goal, what is settled, and no Definition of
> done. `M44` raised it and deliberately did not take it, because both honest
> answers change a package and `docs/adr/0032` says an example does not.
>
> Do **not** start this by writing code. The shape of the answer is the whole
> question, and it is argued below rather than decided.

## The defect, measured

`EhSurveys.Assurance` gives `:qualified` the config key `:qualified_signer`.
`EhSurveys.Config.contract/1` answers `:none` for it — there is no behaviour to
implement — so `Config.usable?/2` and `Config.configured?/2` agree, and **any
module at all satisfies the level**. Measured on 2026-09-11 and executed by
`mix demo` in `examples/studio` since `M44`:

    qualified, nothing configured           REFUSED, naming :qualified_signer
    qualified, qualified_signer: Studio     PUBLISHES
    a fill against it, completed            SEALS, claiming :qualified

Nothing in `EhSurveys.Submission`, `Integrity` or `Evidence` treats the level
differently, and `spec/canon-v1.md` §6.2 puts it **inside the payload** "so
that a record states its own level". So the sealed bytes assert `qualified`
and no qualified electronic signature exists anywhere.

`docs/design.md` §6 says "No qualified seals in v1 — seam only" and §1's table
says "non-zero, seam only". Both are true and neither is a door.

## Why it is a milestone and not a bug fix

`CLAUDE.md`: *"A record that claims more than was checked is the defect class
this project tracks in its own code."* This is that, in the record format
rather than in a milestone report — and it is reachable by a host doing
something that looks reasonable.

Against that: `EhSurveys.Config` is **explicit** that it checks nothing here,
and says so rather than pretending. Whoever wrote it chose honesty at the API
and left the consequence to the host. That is a defensible position and it is
written down, which is why this is an argument and not an oversight.

## The shapes on the table, and what each costs

**1. Refuse `:qualified` at publish until a behaviour exists.** The strongest,
and it makes the ladder's top rung unreachable rather than unattended. Cost: it
breaks any host that configured the key — nobody, today, since nothing is
published (`M34`) — and it turns a documented seam into a documented wall,
which needs `docs/design.md` §6 to change its words.

**2. Name a behaviour and require it.** `EhSurveys.Qualified.Signer`, the way
`M30` named `EhSurveys.Timestamp.Client` for `:timestamped`, and
`Config.contract/1` starts answering for the key. Cost: a behaviour whose only
implementations live outside this repository, for a service nobody here has
talked to — which is the thing `docs/design.md` §4 refuses under "a behaviour
whose only implementations would live outside the library buys nothing over a
documented function to call". `M29`'s spike is the precedent for finding out
before naming.

**3. Leave it, and make the seam loud.** Say in `docs/design.md` §6, in
`EhSurveys.Assurance`'s moduledoc and in `Config`'s that a record at
`:qualified` claims a level this library does not produce, and that the host
owns the gap. Cost: nothing changes, and the record still over-claims — which
is the option this repository's own rules are least comfortable with.

**4. Something narrower.** A warning at publish, the way `:plain` already
warns; or `:qualified` permitted only when the host also passes something
naming what produced the seal. Neither is worked out.

## What is settled

**1. `spec/` is not edited.** The level is in the payload by `canon-v1` §6.2
and the specs are frozen. Whatever is decided here changes what may be
*published*, never what a published record says.

**2. Old records keep verifying.** Anything already sealed at `:qualified`
verifies under the version it was written with, forever.

**3. It gets an ADR.** Any of the four shapes contradicts or narrows
`docs/design.md`, so `CLAUDE.md`'s rule applies: an ADR **and** a correction to
that document, in the same commit.

## Read first

`EhSurveys.Config`'s moduledoc — in particular the paragraph beginning
"`:qualified_signer` names no behaviour yet", which is the decision being
argued with. Then `EhSurveys.Assurance`'s `@profiles`,
`EhSurveys.Definition.publish/2`'s `configured_key/3`, and `docs/design.md` §1
and §6. Then `docs/adr/0030` for how `:timestamped` reached a named behaviour,
and `docs/milestones/M29` for the spike that preceded it.

`examples/studio`'s `mix demo` step 4 walks the whole thing in about twenty
lines and is the fastest way to see it.

## Definition of done

To be written when the work starts, and after the shape is agreed.

## Decisions taken

None yet.
