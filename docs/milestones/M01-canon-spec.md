# M01 — Write `spec/canon-v1.md`

Phase: 0 · Estimate: 2d · Status: todo · Depends on: M00

## Goal

The normative document defining the canonical byte encoding, complete enough
that two people could implement it independently and agree byte for byte. It is
frozen the moment it is published, so it is worth the whole two days.

## Read first

The plan's §13 (spec contents), §3.5 (what the encoding does and does not prove),
§8.5 (why bytes are `bytea` and never `jsonb`).

## Scope

In: the payload shape, key ordering, string normalisation, number formatting,
coordinate precision, timestamp format, hash tagging, and the verification
procedure. Numbered clauses, because implementations and vectors will cite them.

Out: the branching semantics (`M02`), any code, any vectors (`M03`).

## Deliverables

- `spec/canon-v1.md`, with numbered clauses and a changelog section that says
  "frozen — changes are a new version"

## Definition of done

- [ ] Every rule is a numbered clause that a vector can cite
- [ ] The payload shape is exhaustive: no field described as "and so on"
- [ ] Key ordering, NFC normalisation, integer and non-integer number formatting,
      coordinate precision and timestamp format each have a clause and an example
- [ ] It states that `questions` carries option and gate text, not only labels,
      and says why
- [ ] It states that the traversed path is part of the payload, and why blank
      would otherwise be ambiguous between not-shown, skipped and refused
- [ ] It states that the hash is algorithm-tagged from the first record
- [ ] It states that `assurance` is inside the payload
- [ ] The server rule is unambiguous: verify the hash over received bytes,
      independently re-canonicalise as a conformance check, and log divergence
      **without rejecting**
- [ ] `jsonb` is named as forbidden for canonical bytes, with the reason
- [ ] Why not RFC 8785 is answered in one paragraph
- [ ] A reviewer who is not an Elixir developer can follow it

## Verify

Hand it to someone who has not read the plan and ask them what bytes a given
answer set produces. If they have to ask a question that the document should have
answered, it is not done.
