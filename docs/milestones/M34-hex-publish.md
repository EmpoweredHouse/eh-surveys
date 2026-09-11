# M34 — Hex publish, and the adoption test

Phase: 8 · Estimate: 1d · Status: in-progress · Depends on: M31, M32, M33

> This file is a **reservation**, not a work order, and it is written the way
> every one since `M21` has been: the constraints that are already settled are
> recorded, so that the work order written when the work starts inherits them
> rather than rediscovering them. Whoever starts `M34` writes the rest, and
> `CLAUDE.md`'s rule applies — if these reads are not enough to begin, fixing
> this file is the first task. The Definition of done is written **before** any
> of the milestone's content, in its own commit.
>
> Every reservation so far has missed one argument that turned out to matter.
> `M22` missed which action an export asks, `M26` its second carry gate, `M29`
> where the request bytes are posted, `M30` that a gate resting on a missing
> contract checks nothing, `M31` that the invariant it was most likely to break
> was enforced by nobody, `M32` that the package file list it was about to edit
> was already wrong, `M33` that the path checker it was writing could be
> demonstrated rather than argued. Expect one here too.
>
> This is the last milestone in the plan, which introduces a failure mode none
> of the others had: there is no `M35` to hand a finding to.

## Goal

Publish the four packages, and find out — before anybody else does — what a
consumer who has only what hex gives them actually gets.

## Read first

`packages/eh_surveys/mix.exs`'s `package` and `docs` blocks, and the same in the
three optional packages. Then `docs/adr/0002`, which reserved the package names
and which `docs/adr/0016` partly superseded: `eh_surveys_render`,
`eh_surveys_oban` and `eh_surveys_phoenix` are names **no package will be
published under**, and a name claimed on hex is claimed forever.

Then `docs/adr/0032` for what `examples/` is, because the adoption test is the
question that directory exists to answer, and `M32`'s "Decisions taken" for why
the guides are `ex_doc` extras rather than package files.

## What is already settled, and is not to be reopened

**Four packages, and the names are `docs/adr/0002`'s.** `eh_surveys`,
`eh_surveys_postgres`, `eh_surveys_web`, `eh_surveys_tsa`. Nothing is published
under the three names ADR 0016 retired.

**Nothing under `examples/` is published**, and `scripts/examples.sh` refuses a
`package:` key there. That is ADR 0032's first rule and publication is exactly
when somebody would be tempted.

**The core has zero runtime dependencies and so does `eh_surveys_tsa`.** A
published package is where that claim is finally checkable by somebody who does
not trust us: `mix hex.info` lists the dependencies, and they are the gates'
subject rather than a README's.

**A published specification is frozen, and so is a published version.** Hex
retirement exists and un-publication mostly does not. A version published with
the wrong files in it is a version that stays published.

## What this milestone already knows is wrong

`M32` found it while editing the same list and left it deliberately, because
`M34` is the milestone that runs `mix hex.build` and finds out what else is
there:

**`packages/eh_surveys/mix.exs` lists `CHANGELOG.md` and `LICENSE` in its
`package` files, and neither is at that path.** The licence is at the repository
root; there is no changelog at all. Both options are open — add the files, or
narrow the list — and they are different decisions: a published package with no
licence file in the tarball is a real problem, and a published package with no
changelog is a choice.

The other three packages' lists have not been examined at all.

## The decisions this milestone must not make by accident

**What the adoption test actually is.** The milestone's name promises one and
nothing says what it does. The version worth doing is the one nothing else in
this repository can do: take **only what hex gives a consumer** — the tarball,
not the working copy — and build something with it. Every gate here runs against
the repository, where `path:` dependencies resolve to sibling directories and
`test/support` is one `MIX_ENV` away. A consumer has none of that. The cheapest
honest form is to copy an example out of the tree, point its dependency at the
published version, and run its `mix demo`; the fact that an example is *already*
a standalone Mix project is what makes that a five-minute test rather than a
milestone of its own.

**Whether the adoption test is a gate or an event.** It cannot run in CI before
a version exists, and a gate that only runs after publication is an event with a
script. Deciding it is an event is legitimate; deciding it by writing a script
nothing calls is not.

**Version numbers, and what `0.1.0` promises.** Everything is `0.1.0-dev`.
`README.md` says pre-alpha. A `0.x` version promises nothing under semver, which
is true and is also the sentence every consumer skips — and the four packages
version **together or separately** is a decision that outlives this milestone,
because the optional packages depend on the core by version once they are
published rather than by path.

**What a changelog is for, if there is one.** The repository has thirty-three
milestone files and thirty-two ADRs, and none of them is addressed to somebody
upgrading. That is what a changelog is, and it is why "we have git log" is not
an answer. Whether it starts now or at `1.0` is a decision.

**Whether `mix hex.publish docs` is run, and from where.** `M32` made the four
guides `ex_doc` extras read from the repository root. That works in a working
copy. It has never been run from an unpacked tarball, and nobody has checked
whether it needs to be.

## Definition of done

To be written when the work starts, in its own commit, before anything is
published. Whatever else it contains: **publication is not reversible**, which
is a property no other milestone in this plan has had, and the adoption test is
the thing that has to happen *before* it rather than after.
