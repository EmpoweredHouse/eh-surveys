# M45 — A record may not claim a level nobody delivered

Phase: 3 · Estimate: 1d · Status: done · Depends on: M08 for the ladder, M21 for
the signed tier, M44 for the demonstration

> `M44` raised this and deliberately did not take it, because every honest
> answer changes a package and `docs/adr/0032` says an example does not.
>
> **The shape was agreed on 2026-09-12 and is shape 1 below: refuse.** The four
> shapes and their costs are left standing rather than trimmed to the winner,
> because the argument is the thing a reader will want when they ask why the
> top rung cannot be published.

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

## The shape, agreed

**Shape 1: `EhSurveys.Definition.publish/2` refuses `:qualified`.** Not "refuses
it unless configured" — refuses it, because configuring the key is not a remedy
for a seal the library does not produce.

Three reasons, in the order they carried the decision:

1. **The damage is permanent and lands in the record.** `spec/canon-v1.md` §6.2
   puts the level inside the signed payload and the specs are frozen, so a
   record sealed claiming `:qualified` verifies as `:qualified` for as long as
   it is kept. Every other defect in this repository is fixable afterwards.
   This one is not.
2. **The window costs nothing exactly once.** `M34` is `publication
   outstanding`; nothing is on hex, so nobody has configured the key. After the
   first publish the same change breaks a real host, and the argument for
   making it gets weaker every release.
3. **The document already says it.** `docs/design.md` §6: *"No qualified seals
   in v1 — seam only."* Today that describes an intention the code does not
   enforce. This makes the code agree with the sentence rather than the
   sentence describe a hope.

What the other three cost is below and does not change. Shape 4's precedent —
`Definition.unproven/1` warns rather than refusing — was the closest call, and
it does not transfer: that warning exists where the library *cannot know what a
form is for*, and its own comment says so. A satisfaction survey at `:plain`
asking for consent is a real form somebody meant. Nobody means "claim
`:qualified` and produce nothing".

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

Written after the shape was agreed and before any of the code, in a commit
touching this file alone.

**1. Publishing at `:qualified` is refused, configured or not.** Both halves
asserted separately, because today they differ: with nothing configured it is
already refused (for the wrong reason), and **with a module configured it
publishes** — which is the behaviour this milestone exists to remove.

**2. The refusal says what is true and does not offer a remedy that is not
one.** Today's message is *"level %{level} needs %{key} configured; configure
it or drop to %{drop_to}"*. After this, configuring the key is not a remedy, so
the message must not suggest it: it says this library does not produce a
qualified seal, and names what to drop to.

**3. A record already sealed at `:qualified` still loads and verifies.**
Settled constraint 2, and it has to be tested by a route that does not publish
— after this change there is no such route. `spec/` is untouched, the corpus is
green with no vector edited, and the schema version does not move.

**4. The five levels stay five.** `EhSurveys.Assurance.levels/0`,
`docs/design.md` §1's table and `spec/canon-v1.md` all describe a ladder of
five and this does not shorten it. The top rung is declared, described, and
refused at publication — a level that exists and cannot be reached is a
different thing from a level that does not exist.

**5. `:qualified_signer`'s fate is decided in writing.** If the key stays, it
is a seam that publication now refuses, and `EhSurveys.Config`'s moduledoc —
which currently explains at length why nothing is checked there — says so, or
the two documents disagree about the same key. If it goes, `Assurance`'s
`config_keys` for the level goes with it and `examples/studio`'s screen stops
naming it. Either is fine; leaving the question unanswered is not.

**6. An ADR, and `docs/design.md` corrected in the same commit.** §6's "No
qualified seals in v1 — seam only" becomes a sentence about what is enforced
rather than intended, and §1's row is checked for the same. `CLAUDE.md` requires
both together when a decision narrows that document.

**7. `examples/studio` follows, and `M44`'s record is not edited.** The demo's
step 4 currently walks through the open door and seals a record claiming
`:qualified`; after this it shows the refusal. `M44`'s file keeps its text —
**a closed record keeps its text**, and it is a true account of what was true
when it was written, the way `docs/adr/0021` and `0027` keep sentences
`docs/design.md` §1.1 has since corrected. This file is where the supersession
is recorded. `scripts/examples.sh`'s studio floor moves by however many checks
change, and by no more.

**8. Trap 110's neighbour is considered.** Nothing here is about
`phx-value-value`, but `docs/traps.md` gains an entry if this costs a day —
and the likeliest candidate is a reader asking why a level in the ladder cannot
be published, which is exactly what criterion 2's message exists to answer in
place of a trap.

**9. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list` and `gh run view <id> --json jobs`,
read job by job. Kill anything on 4041 and 4042 first.

**10. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing under "Decisions taken". CodeRabbit
failed three times during `M44` before succeeding on the fourth and finding
two things — so a transport error is retried rather than recorded as a clean
review.

**11. `M45` is marked done here and in `IMPLEMENTATION.md`, and the pointer
moves to `M42`** — the last reservation, whose shape must be agreed before any
of its code, the same way this one's was.

## What this milestone deliberately does not do

**Build a qualified signer.** That is shape 2 and it stays refused for the
reason `docs/design.md` §4 gives: a behaviour whose only implementations would
live outside the library, for a service nobody here has talked to. `M29` is the
precedent for spiking before naming one, and no spike has happened.

**Touch a record that already exists.** Sealed rows are never updated, and
anything sealed at `:qualified` keeps verifying under the version it was
written with.

**Remove the level.** Criterion 4.

## Decisions taken

**Criterion 3 could not be met, and the reason is the milestone succeeding.**
It asked that a record already sealed at `:qualified` still load and verify,
"by a route that does not publish". There is no such route, and after this
change there is no route at all: `EhSurveys.Draft.new/1` refuses a definition
whose status is not `:published`, `freeze/2` is private, and publication now
refuses the level. The state is unreachable by construction.

Three things were tried before accepting that. `Fixtures.record/2` needs a
published definition and got `"must be published before it can be filled"`. The
frozen corpus was checked for a vector at that level — there is none. And a
real record *was* produced, by turning the refusal off for one run and
capturing its canonical bytes, which then could not be loaded back because
`Submission.load/1` takes a stored **row** rather than a payload, and freezing a
whole row as a golden file is a second corpus nobody asked for.

So the criterion is recorded as unmeetable rather than quietly satisfied by
something weaker wearing its name. What is asserted instead is what it was
protecting: the refusal lives in `publish/2`, `EhSurveys.Submission` and
`EhSurveys.Integrity` are untouched, the frozen corpus passes unchanged, and a
record at the highest level this library **does** produce still seals and
verifies.

**Criterion 5: the key stays.** `:qualified_signer` still describes what the
level would need if somebody built one, so it is a seam publication declines to
cross rather than a switch. `EhSurveys.Config`'s moduledoc — which explains at
length why it checks nothing there — now carries the other half, so the two
documents do not disagree about the same key.

**`/code-review high` found the fix wearing the defect's own shape.**
`produced?/1` was written as `level != :qualified`, which would have granted
every rung added later without anybody deciding to — exactly as `:qualified`
published because nothing had to opt it in. It is an allow-list now, the way
`EhSurveys.Access` refuses an action it does not know (trap 54), and three
tests pin the direction, the distinction from `free?/1`, and that an unknown
term raises rather than answering `true`.

**CodeRabbit found nothing**, over `1857a95..1f7690a`, and the run is recorded
as `review_completed` rather than by its finding count — `M44` closed with a
qualifier because three runs had died in transport, and a transport error
reports zero findings exactly as a clean review does.

**`M44` keeps its text.** Its demonstration — `:qualified` publishing and
sealing a record — is superseded rather than wrong: it was true when written
and is why this milestone exists. A closed record keeps its text, the way
`docs/adr/0021` and `0027` keep sentences `docs/design.md` §1.1 has since
corrected. The supersession is here, and `examples/studio` now shows the
refusal holding against a configured signer.

## What the next milestone inherits

`M42` is the last reservation, and its shape has to be agreed before any of its
code — the same way this one's was, and for the same reason: it is an argument
rather than an oversight.
