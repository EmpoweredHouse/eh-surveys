# M44 — The studio offers the ladder, including the rung it cannot climb

Phase: 8 · Estimate: 1d · Status: todo · Depends on: M37 for the studio, M30
for the timestamp client, M21 for the signed tier

> This file is a **reservation**: a goal, the settled constraints, and no
> Definition of done. The criteria are written when the work starts and
> committed on their own first.
>
> It exists because the user asked whether the studio could offer a choice of
> level rather than only `:signed`. It can, and the interesting half is the
> level it must refuse.

## Goal

`examples/studio` lets a reader choose the assurance level a definition is
published at, and shows what each one costs — including `:qualified`, which
this library **cannot** publish and where the refusal is the demonstration.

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

**3. `:qualified` cannot be published and that is the point.** It is a seam,
not a gap: `docs/design.md` §6's "No qualified seals in v1 — seam only" and
§1's table row. The screen must make the refusal legible as a deliberate
boundary rather than as a broken button, or it teaches the opposite of what the
document says.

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

To be written when the work starts.

Whatever else it contains: a reader who picks `:qualified` is told, on the
screen, that this library does not publish it and why — and that sentence
agrees with `docs/design.md` §6 rather than paraphrasing it loosely.

## Decisions taken

None yet.
