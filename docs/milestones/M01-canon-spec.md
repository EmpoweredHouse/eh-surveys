# M01 — Write `spec/canon-v1.md`

Phase: 0 · Estimate: 2d · Status: done · Depends on: M00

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

- [x] Every rule is a numbered clause that a vector can cite
- [x] The payload shape is exhaustive: no field described as "and so on"
- [x] Key ordering, NFC normalisation, integer and non-integer number formatting,
      coordinate precision and timestamp format each have a clause and an example
- [x] It states that `questions` carries option and gate text, not only labels,
      and says why
- [x] It states that the traversed path is part of the payload, and why blank
      would otherwise be ambiguous between not-shown, skipped and refused
- [x] It states that the hash is algorithm-tagged from the first record
- [x] It states that `assurance` is inside the payload
- [x] The server rule is unambiguous: verify the hash over received bytes,
      independently re-canonicalise as a conformance check, and log divergence
      **without rejecting**
- [x] `jsonb` is named as forbidden for canonical bytes, with the reason
- [x] Why not RFC 8785 is answered in one paragraph
- [x] A reviewer who is not an Elixir developer can follow it

## Verify

Hand it to someone who has not read the plan and ask them what bytes a given
answer set produces. If they have to ask a question that the document should have
answered, it is not done.

## Decisions taken

- **102 numbered clauses**, indexed by area in Appendix B so a vector can cite
  one. A clause with no vector citing it is a corpus gap; a vector citing no
  clause has either found something or is testing a non-requirement.

- **Three defects in the reference routine were found by measuring it**, not by
  reading it, and all three are now pinned normatively. Recorded with their
  evidence in `docs/adr/0003`. The consequential one: the two runtimes' default
  rounding functions disagree on negative halves, which is reachable through any
  negative numeric answer. The spec rounds the magnitude and reapplies the sign.

- **Decimals never pass through a float formatter.** Scale 4, carried as a scaled
  integer, rendered by integer arithmetic. The two platforms' formatters agreed
  on every value tested and the rule stands anyway, because agreement today is
  not a guarantee and the integer path costs nothing.

- **The payload shape is total.** All fourteen members are always present and an
  unset value is explicitly null, so "absent" and "null" cannot be two encodings
  of one state.

- **Two gaps in my own draft were found while walking this checklist**, which is
  the argument for the checklist. A `statement` node had no defined outcome, so a
  fourth outcome `presented` was added; and a signature occupied a redundant null
  slot in `answers`. Membership of `answers` and of `ink` is now stated as a
  biconditional against the path rather than left to be inferred.

- **The forbidden-column rule is written generically** ("structured-JSON column
  type") rather than naming one database, because the spec must be implementable
  outside any particular one.

- Appendix A was verified **byte-exact** against a throwaway encoder — 636 bytes
  from both. A wrong worked example in a frozen document is a defect, so it was
  checked rather than eyeballed. The throwaway encoder was deliberately not
  committed: the implementation is M04, and keeping a private one around would
  invite writing the vectors to match it instead of the spec.
