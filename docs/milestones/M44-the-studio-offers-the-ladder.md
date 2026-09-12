# M44 — The studio offers the ladder, including the rung it cannot climb

Phase: 8 · Estimate: 1d · Status: done · Depends on: M37 for the studio, M30
for the timestamp client, M21 for the signed tier

> This file is a **reservation**: a goal, the settled constraints, and no
> Definition of done. The criteria are written when the work starts and
> committed on their own first.
>
> It exists because the user asked whether the studio could offer a choice of
> level rather than only `:signed`. It can, and the interesting half turned out
> not to be the level it refuses: writing the criteria showed that `:qualified`
> **publishes**, given any module at all as its signer. Settled constraint 3
> carries the measurement and the correction.

## Goal

`examples/studio` lets a reader choose the assurance level a definition is
published at, and shows what each one costs — including `:qualified`, where
what this library will and will not do for you is the demonstration.

## What the studio does today

`Studio.Catalogue.create/0` hard-codes `"assurance" => "signed"`. So a reader
sees one rung of a five-rung ladder that `docs/design.md` §1 spends a table on,
and the two things that make the ladder interesting — that a level can demand
configuration, and that a level can be refused outright — are invisible.

`docs/design.md` §6 already says `:qualified` is **seam only** and §1's table
carries "non-zero, seam only" in its own row. Nothing executes either sentence,
which is the shape `docs/adr/0035` accepted this example to attack.

## What is already settled

**1. Three levels publish with no configuration at all** — `:plain`, `:sealed`
and `:signed` — and `:signed` additionally requires a `signature` question with
a `:blocking` gate, which `Studio.Catalogue` already declares. A definition
offered at `:plain` or `:sealed` must not silently keep that requirement.

**2. `:timestamped` needs the reader to supply an authority.**
`Studio.Timestamps` reads `STUDIO_TSA_URL` and `STUDIO_TSA_ANCHORS`, and with
neither set the demo already checks that publishing is refused and that the
refusal **names the timestamp client**. That check exists and is not to be
weakened; this milestone gives it a second reader — somebody choosing the level
on a screen rather than reading a demo.

**3. `:qualified` publishes, and *that* is the point — the reservation said
the opposite and was wrong.** Measured against the tree on 2026-09-11, by
publishing the conformance fixture at each of the five levels:

    plain        PUBLISHES, 1 warning
    sealed       PUBLISHES, clean
    signed       PUBLISHES, 1 warning
    timestamped  REFUSED — needs :timestamp_client configured
    qualified    REFUSED — needs :qualified_signer configured
    qualified    PUBLISHES, with an arbitrary module as :qualified_signer

`:qualified_signer` **names no behaviour**, and `EhSurveys.Config` says so
deliberately: *"there is nothing to check and this says so by answering the
same as `configured?/2` rather than by pretending."* So any module at all
satisfies it, nothing in `EhSurveys.Submission`, `Integrity` or `Evidence`
treats `:qualified` differently, and `spec/canon-v1.md` puts the level inside
the payload *"so that a record states its own level"*.

A host that sets that key therefore produces records **stating `qualified`**
with nothing qualified about them. That is the seam `docs/design.md` §6 means
by "No qualified seals in v1 — seam only", and it is a sharper thing to
demonstrate than a refusal: the boundary is not a locked door, it is an
unattended one.

**3a. Whether the library should refuse it is a finding, not this milestone.**
A record claiming more than was done is the defect class `CLAUDE.md` says this
project tracks, and the honest options — refuse `:qualified` at publish until a
behaviour exists, or name a behaviour — both change a package. Settled
constraint 4 already says what happens then: it is its own milestone, the shape
`M39`, `M40` and `M41` took. This milestone **raises** it in writing and does
not take it.

**4. No new library capability.** If offering a level turns out to need
something the library does not have, that is a finding and its own milestone —
the shape `M39`, `M40` and `M41` all took. This milestone is an example
choosing among things that already exist.

**5. No timestamp authority in the repository.** `M38`'s settled constraint 6
and `docs/adr/0030`: a TSA in compose would be a network dependency in disguise
or a certificate authority somebody has to maintain.

**6. What the record says does not change.** No vector, no payload, no schema
version. A level chosen at publication is already part of the definition.

## Scope

In: `examples/studio` — the catalogue, the builder screen, and whatever of
`Studio.Client` the choice needs; its README; `scripts/examples.sh`'s check
floor if the demo gains checks.

Out: `packages/`; a TSA in `docker-compose.yml`; any change to what a level
means, which is `docs/design.md` §1 and frozen by the specs beneath it.

## Definition of done

Written before any of the work, in a commit touching this file alone —
`IMPLEMENTATION.md` already carries `→ current` here.

The sentence this file already committed to is the first of them.

**1. All five levels are offered, and each is published for real.** Not a
dropdown with three live options and two that explain themselves: the demo
publishes a definition at every one of `:plain`, `:sealed`, `:signed`,
`:timestamped` and `:qualified` and asserts what came back — three that publish
with no configuration, and two that are refused naming the key they want. The
measurements in settled constraint 3 are the expected values; if the tree has
changed by the time the work starts, the tree is right and that table is what
needs correcting.

**2. `:qualified` is shown publishing, not refusing.** With a module supplied,
it publishes, and the demo says so in a check whose label does not read like a
success. What must be asserted is the consequence and not the status code: the
record that fill produces **states `qualified`** in its payload while nothing
qualified has happened. `spec/canon-v1.md` puts the level there "so that a
record states its own level", so this is readable from the sealed bytes and the
assertion is on those.

**3. The studio configures no `:qualified_signer` of its own.** A host that
sets it gets the over-claim above, and an example that quietly sets it to
`__MODULE__` to make a screen work would be teaching the thing this milestone
exists to expose. If a check needs one, it is constructed inside that check and
named for what it is.

**4. The screen says what the level costs, in the library's own terms.** For
each level: whether it needs an external service, whether it costs per
document, and which configuration key it demands — all of which
`EhSurveys.Assurance.cost_profile/1` already returns, so the screen reads it
rather than restating it. A hard-coded table in the example would be a fourth
copy of `docs/design.md` §1 and would drift, which is `M38`'s lesson.

**5. `:plain` warns and it is not hidden.** Publication at `:plain` answers a
warning when the definition carries a `consent` or `signature` question —
trap 52 — and the studio's catalogue carries both. A screen that swallows it
would hide the one thing a reader choosing `:plain` most needs to see. The
existing `:signed` warning behaviour is untouched.

**6. The timestamp refusal keeps its teeth.** `Studio.Timestamps` already makes
the demo check that a `:timestamped` publish is refused and that the refusal
**names the timestamp client**, and `M37` recorded that this check could once
pass for the wrong reason. It is not weakened, not made conditional on the new
choice, and still runs with neither `STUDIO_TSA_URL` nor `STUDIO_TSA_ANCHORS`
set — which is how CI runs it.

**7. The library question is raised in writing and not taken.** A record
stating a level the library cannot deliver is the defect class `CLAUDE.md`
tracks, and both honest answers — refuse `:qualified` at publish until a
behaviour exists, or name one — change a package. Settled constraints 4 and 3a
already say this is its own milestone. So "Decisions taken" names it, says what
the options cost, and **reserves it with an id** rather than leaving it in this
file's prose where nothing will find it.

**8. Nothing about a record changes.** No vector, no payload, no schema
version, no change to what a level means. The corpus is green and
`conformance.sh` proves it.

**9. `scripts/examples.sh`'s studio floor moves only if checks were added**,
and by exactly that many. A floor that moves for any other reason is a check
that stopped comparing something.

**10. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list` and `gh run view <id> --json jobs`,
read job by job. Kill anything on 4041 and 4042 first — `M38`'s closing note.

**11. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing under "Decisions taken".

**12. Seen, not only asserted.** The builder screen is opened in a browser and
the level actually chosen there, because `M43` is the milestone that just
demonstrated what a green test suite over an unusable screen looks like. Open
`127.0.0.1`, not `localhost` — trap 111.

**13. `M44` is marked done here and in `IMPLEMENTATION.md`, and the pointer
moves** — to the milestone criterion 7 reserves, or to `M42` if its shape has
by then been agreed.

## What these criteria deliberately do not require

**A qualified signer.** Not a real one, not a mock that pretends, and no
behaviour named for one. That is criterion 7's milestone and naming a behaviour
here would settle by accident the decision this file is careful not to take.

**A timestamp authority.** Settled constraint 5, `M38`'s settled constraint 6,
and `docs/adr/0030`.

**A change to what any level means.** `docs/design.md` §1 and the frozen specs
beneath it. This milestone makes the ladder visible; it does not move a rung.

## Decisions taken

**The criteria were wrong about `:plain`, and the tree corrected them.**
Criterion 1 expected three levels to publish with nothing configured, measured
against the **conformance fixture**. Against *this* form they did not:
`Studio.Catalogue` promises `"signature_required" => "handwritten"`, and
publication refuses that below `:signed` — *"`:plain` cannot capture a
signature; `:handwritten` needs at least `:signed`"*.

So `create/1` moves the promise with the level: `"none"` below `:signed`,
`"handwritten"` at and above it, and the `signature` question stays `:blocking`
throughout. That is a better thing to demonstrate than the criteria asked for:
**lowering a level is not a setting, it is a different promise**, and a form
that asks for a signature keeps asking whether or not the record can prove one.
The screen says so when `:plain` or `:sealed` is chosen.

**`:qualified` is shown publishing, which is what the reservation's own
correction predicted.** With `Studio` itself as the signer — a module that
implements nothing — the definition publishes and a two-question fill seals
claiming `qualified`. The check reads the claim out of `Submission.bytes/1` as
well as `Submission.assurance/1`, because `canon-v1` puts the level inside the
signed bytes and a member read beside them would prove less.

**`M45` is reserved and not taken.** Criterion 7 asked for exactly that. Its
file argues four shapes — refuse at publish, name a behaviour, leave it and say
so loudly, or something narrower — and picks none, because all four change a
package and `docs/adr/0032` says an example does not. It also records what
makes this an argument rather than an oversight: `EhSurveys.Config` is explicit
that it checks nothing there, and chose honesty at the API over a check.

**The screen reads `cost_profile/1` rather than restating §1.** A hard-coded
table would be the fourth copy of `docs/design.md` §1, and `M38` is a milestone
about what copies do.

**`/code-review high` found the example contradicting its own lesson.** The
level arrives from a `phx-value-level` — from a browser — and reached
`String.to_existing_atom/1`, which raises for a string that is not already an
atom. Executed: `Studio.Catalogue.create("nonsense_level")` raised
`ArgumentError`, so a page one deploy old would have killed the builder.
`StudioWeb.FillLive` carries the warning against this exact call two files
away, citing trap 90. The comparison now converts the library's atoms **to**
strings and never the reverse, `handle_event/3` refuses an unknown level, and
`profile/1` is total — an unknown value must not move the crash into
`render/1`, where it takes the page with it and is harder to see.

### The second review, and the qualifier it cost

**CodeRabbit failed three times before it ran.** Each attempt over
`60d6d07..fd6bf5b` on 2026-09-12 ended the same way — twice during `setup`,
once during `reviewing`:

    {"type":"error","errorType":"connection",
     "message":"Connection failed: WebSocket closed"}

The milestone was therefore closed `done, second review outstanding` rather
than claiming a clean review, because **a run that dies in transport reports
zero findings** and zero findings from a review that did not happen looks
exactly like a clean one. That is this repository's own defect class arriving
in its tooling, and it is worth keeping in the record: the fourth attempt
succeeded and found two things, so the three failures had been hiding a real
result rather than an empty one.

**Fixed — the level buttons stayed live after a draft was posted.** Step 1
posts the body at whatever `@assurance` holds, and nothing then stopped the
level being changed: `@posted` still carried the old draft while step 3's text
said *"this form is `{@assurance}`"*. The screen would have named a level the
posted draft does not carry, which is a lie about what Publish is about to do.
The buttons are now disabled once a draft exists, with a line saying why, and
publishing reopens the choice for the next version — `reset/1` already clears
`posted`. Confirmed in a browser: before posting only the selected level is
disabled, after posting all five are.

**Declined — isolating the `qualified_seam` record in a rollback-only store.**
The finding reads the seam's record as pollution of "the normal shared demo
database". Two reasons it is not:

  - `Studio.Schema.install/0` is the first thing `run/0` calls and it does
    `DROP SCHEMA ... CASCADE` before `CREATE SCHEMA`. The whole database is
    rebuilt on every run, which is what `scripts/postgres.sh` means by asking
    for "a disposable PostgreSQL test database". Nothing accumulates.
  - More importantly it would **weaken the demonstration**. The claim being
    made is that a real record, written through the real store by the ordinary
    path, seals asserting a level nothing produced. A write that is rolled back
    does not show that; it shows a rehearsal of it. The record is meant to
    exist and to be readable, and `mix demo` says what it is as it makes it.

The qualifier is lifted in the same commit.
