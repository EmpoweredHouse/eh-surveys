# M39 — The descriptor carries `config`, because two field types cannot be drawn without it

Phase: 3 · Estimate: 1d · Status: done · Depends on: M09, M19, and M37 for the
reason it exists

> This file is a **reservation with its criteria**, written before any code, and
> it is unlike every reservation since `M21` in one way: the work is already
> fully specified by the defect. There is no design to reserve. What the
> criteria are protecting against is therefore not drift in the solution but
> drift in the **claim** — the temptation to fix two field types and describe it
> as completing a contract, or to fix the contract and not say what was wrong
> with it.
>
> It is a phase-3 milestone found in phase 8, and it sits in phase 3 because
> `IMPLEMENTATION.md` says a milestone added later sits in the phase it belongs
> to rather than at the end. The descriptor is `M19`'s.
>
> `M37` is where this came from and is paused on it. Its criteria are unchanged
> and stay meetable as written, which is the whole reason this is a separate
> milestone: ADR 0032 says an example does not change packages, and a milestone
> that rewrote its own scope after its criteria were closed would be the move
> the reservation existed to prevent.

## Goal

`EhSurveys.Descriptor.Field` gains `config`, and the JSON field carries it, so
that the frontend contract is sufficient to draw every field type the library
ships.

## The defect

`docs/design.md` §4 is explicit about what the contract is:

> `EhSurveys.Descriptor.for(draft, position)` is the frontend contract: current
> node or page, each field's type, label, hint, gate, options and value,
> validation errors keyed by field, a progress estimate, and what to submit
> next.

The code carries exactly that list, so the document and the code agree. Both
are wrong that the list is sufficient.

**`grid` cannot be drawn at all.** `EhSurveys.FieldType.Grid`'s own
implementation says why: *"The columns are what the respondent chose from; the
rows are what was asked. §6.5's `options` is the choice set, so it is the
columns."* The rows live in `config` and nowhere else, so a renderer reading
the descriptor has nothing to put down the left-hand side of the matrix.

**`scale` cannot be drawn at all.** `min`, `max`, `min_label` and `max_label`
are in `config`. A renderer cannot tell 1–5 from 0–10, or name the ends.

**`ranking` can be drawn wrongly.** With `top_n` set, `cast/2` wants exactly
that many entries and the screen, not knowing, offers all of them. A form that
refuses every answer it invites is worse than one that refuses to draw.

Nothing in `docs/`, `spec/` or any ADR argues that `config` was left out on
purpose, and §4 itself says the descriptor is *"presentation data under ordinary
semver"* — as against the payload, which is frozen forever. So the member is
both missing and cheap, which is the combination that makes this a defect rather
than a design.

**Why no test caught it.** Nothing in the tree renders a grid from a
descriptor. `KioskWeb.FillLive` has four type clauses and a fallback to
`<input type="text">`, and the nine types the four examples touch are all
drawable without `config`. This is `docs/adr/0032`'s closing paragraph a third
time: the suite proves the descriptor, only a renderer proves the contract.

## Read first

`docs/design.md` §4 in full, and §4.1 — it is the sentence being corrected, and
the correction has to keep what is true in it: no markup, no CSS classes, no
framework assumptions, and a versioning story that differs from the payload's.
Then `docs/adr/0035`, which justified `M37` on exactly this class of finding and
is the reason this milestone exists; `docs/adr/0011` (author-defined order
without shuffle, which is what `options` is for and why it is not being
replaced); `docs/adr/0026` (sections, the last member added to the descriptor,
and the precedent for how); and `docs/adr/0019` (the JSON API adds nothing to
the Elixir API and may take nothing away — so both change together or the
router has acquired a capability the library lacks).

`spec/canon-v1.md` §6.5 through §6.5.4, which is `options` in the **record**
and is not what this milestone touches. The distinction is the one thing here
that is easy to get wrong: `options` is the choice set the record carries;
`config` is the author's declaration as `questions.config` holds it.

Current `EhSurveys.Descriptor.Field`, `EhSurveys.Descriptor.fields/2`,
`EhSurveys.FieldType.config/1`, `EhSurveys.FieldType.Config`, and
`EhSurveys.Web.Json.field/1` beside `EhSurveys.Web.Json.question/1` — the
second already emits `config` from the same protocol function, which is what
makes this a one-line addition rather than a new accessor.

## What is already settled, and is not to be reopened

**1. The whole config, not a presentational subset.** A host field type's
`config` is opaque to this library: `FieldType.config/1` is the only thing it
knows about the shape, and it cannot tell which keys a host's renderer needs.
Filtering would mean the library deciding that for every type it has never
seen. All of it, or the defect stays for host types.

**2. `options` stays.** It is not redundant even where it overlaps.
`canon-v1` §6.5 makes the choice set part of the record, and the descriptor's
`options` is what the respondent saw, in the author's order, with no shuffle
(ADR 0011). `config` is the author's declaration. For `select_one` they carry
the same values in two spellings, and that is a small cost against removing a
member the record's vocabulary is built on.

**3. Both surfaces or neither.** ADR 0019: the JSON API adds nothing to the
Elixir API and may take nothing away. `Descriptor.Field` and
`EhSurveys.Web.Json.field/1` change in the same commit, or the router has
acquired a capability the library lacks.

**4. The payload does not change, and neither does the schema.** `config` is
**not** in the payload — `docs/design.md` §4 already says so, and it is why a
new version's field type does not rewrite a historical answer. The descriptor
is presentation data; nothing sealed is touched; no migration; the schema
version does not move.

**5. This is not a new `jsonb` location.** The five permitted places are
unchanged. A descriptor is built in memory and stored nowhere.

**6. `M37`'s criteria do not move.** They were closed before this defect was
found, and the finding is an argument for the milestone rather than against its
criteria. If this milestone changes what `M37` must do, that is recorded here
and in `M37`'s "Decisions taken" when it closes — not by editing `M37`'s
criteria.

## What the milestone must show

**1. A grid renders from the descriptor alone, and the rows are the ones the
author declared.** Not "config is present" — a renderer built from
`Descriptor.Field` draws the row labels, in order. The other half: a grid whose
rows are reordered in the definition renders in the new order, so the test is
reading the config rather than a fixture it also wrote.

**2. A scale renders its own range.** A `0..10` scale offers eleven choices and
a `1..5` offers five, with `min_label` and `max_label` where the author put
them. The other half is the same shape: changing the range changes what is
drawn.

**3. `ranking` with `top_n` set is drawable correctly**, which means the
renderer can know how many entries `cast/2` will accept. Demonstrated by a
`top_n` of two over four options: the answer the screen can now build is
accepted, and the answer it would have built before — all four — is refused by
`cast/2`. Both halves, because the second is the defect.

**4. The Elixir and JSON surfaces carry the same thing.** `config` on the
struct and `"config"` in `EhSurveys.Web.Json.field/1`, asserted against each
other rather than separately, so the two cannot drift.

**5. A host field type's config arrives whole.** A type registered only through
`:loaders`, with a config key the library has never heard of, reaches a renderer
intact. This is criterion 1 of "already settled" made executable, and it is the
one that would fail if somebody later added a filter.

**6. The payload is unchanged, byte for byte.** The conformance corpus is green
without a single vector edited, and a record completed before this change
verifies after it. `spec/` is frozen and this milestone must be invisible to it.

**7. `docs/design.md` §4's sentence lists what the contract actually is**, and
says what was wrong with the old list rather than quietly gaining a word. The
ADR carries the argument; §4 carries the corrected claim.

## Scope

In: `EhSurveys.Descriptor.Field`'s struct, type and `for/3`;
`EhSurveys.Web.Json.field/1`; doctests on both; tests including the host-type
case; `docs/design.md` §4; an ADR; a `docs/traps.md` entry if this cost a day.

Out: the payload, the schema, `spec/`, any change to `options`, any change to
`EhSurveys.FieldType`'s protocol, and any renderer — `M37` is the renderer and
is paused, not merged into this.

## Definition of done

**1. The criteria were written before the code**, in a commit touching this file
and `IMPLEMENTATION.md` and nothing else. A criterion the work wanted changed is
named under "Decisions taken" with what it was and why it moved.

**2. Every criterion above is a test**, and the four that carry an "other half"
have both halves as separate assertions — a renderer that reads nothing passes
the first half of criteria 1, 2 and 3.

**3. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list --branch main --limit 3` and
`gh run view <id> --json jobs`. `examples.sh` matters more than usual here: a
descriptor member added wrongly breaks four running examples.

**4. `/code-review` over the changes before committing**, every finding fixed or
answered in writing under "Decisions taken".

**5. An ADR, and a correction to `docs/design.md` §4 in the same commit.** The
document is contradicted by this work, so `CLAUDE.md`'s rule applies: an ADR
**and** the correction, never a note in a milestone file.

**6. `M39` is marked done and `→ current` returns to `M37`**, whose file goes
back to `in-progress` and whose criteria are untouched.

## Decisions taken

ADR 0036 records the three that were settled before the code and two the work
took. `docs/design.md` §4's enumeration is corrected there rather than here.

- **The whole config travels, and `options` stays.** Both were reserved above
  and neither moved. The argument that decided the first is that a host field
  type's config is *opaque to this library*: there is no callback that says
  which keys a renderer needs, so a filter would mean the library deciding that
  for types it has never seen — failing exactly where extensibility is supposed
  to hold.

- **`config` defaults to `%{}`, and this was the review's finding.** The first
  version added `:config` to `defstruct` with no default and did not add it to
  `@enforce_keys`, so `%Field{key: …, type: …, label: …, gate: …}` — which is
  legal, those four being the only enforced keys — produced `config: nil` while
  the new `t/0` declared `config: map()`. A renderer indexing `field.config`
  would then raise on `nil.Access`, and over HTTP `jsonable(nil)` emits
  `"config": null`. Dialyzer could not see it because nothing inside the
  packages builds a field by hand; only hosts and tests do, which is the
  population the descriptor exists for. A type with no parameters has an empty
  declaration rather than a missing one, so the default is the empty map and
  the member is written with one while `options` is not — `canon-v1` §6.5.4
  makes `options` null for a type that has none, and nothing says that about a
  config.

- **A criterion's evidence was weaker than the criterion.** The parity test
  that is criterion 4's whole proof passed `%{}` as the config for every type
  without options, and `Config.pack/1` drops a nil bound — so for `number`,
  `text`, `long_text` and `date` the cross-surface assertion was `%{} == %{}`.
  A `Json.field/1` emitting only some config keys would have passed it. The
  fixture now carries real bounds for all five bounded types, which is the
  whole fix and is worth recording because the criterion was written to prevent
  exactly this and did not.

- **The reservation's expected miss, and it was in the criteria rather than in
  the design.** Every reservation since `M21` has missed one argument that
  mattered. This file predicted the miss would be in the **claim** rather than
  in the solution, and both findings above are that: one made the contract's
  own typespec untrue, the other made a criterion unable to fail. Neither was
  about what to build.

### What the reviews changed

`/code-review high` over the diff found two, both above, and both in code
written in the same session. Neither was found by a gate: `mix gates` was green
on all three packages, `examples.sh` green on four renderers, and the
conformance corpus green with no vector edited, while a hand-built field
carried a `nil` where the type said `map()`.
