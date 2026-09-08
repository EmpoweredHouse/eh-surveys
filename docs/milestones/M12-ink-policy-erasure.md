# M12 — Ink, Policy, Erasure tombstones

Phase: 1 · Estimate: 3d · Status: done · Depends on: M11

## Goal

Signature geometry, the lifecycle policy, and the erasure answer to the
retention-versus-erasure conflict. Phase 1 complete after this.

## Read first

`spec/canon-v1.md` §6.7 (ink) and §6.8. `docs/design.md` §1.3, §2.6.

## Scope

In: `EhSurveys.Ink` (struct, RDP simplification, SVG path, plausibility),
`EhSurveys.Policy` (validity, expiry, withdrawal, `on_abandon`),
`EhSurveys.Erasure` (tombstones, statutory refusal).

Out: signature *capture*, which is a host concern; timestamps (`M29`/`M30`).

## Definition of done

- [x] `Ink.simplify/2` is deterministic and **idempotent** — a property test
      applies it twice and compares
- [x] Simplification stays within its epsilon bound — a property test asserts
      maximum deviation
- [x] Coordinates are normalised `0..1`; out of range is rejected
- [x] No dynamic property is recorded, and the moduledoc says why plus how the
      extension would work (a new canon version, not a migration)
- [x] Round trip at a **different size**: store, read back, redraw at another
      dimension with no visible deformation. This is the test that justifies
      normalised coordinates
- [x] Validity is a field on the definition, counted from the fill; expiry
      **prompts and never blocks**, asserted with an injectable clock
- [x] Consent has no validity and holds until withdrawn; withdrawal is a **new
      record** at `:sealed`+ and a state change at `:plain`
- [x] `Erasure.erase/2` deletes and writes a tombstone carrying the digest
- [x] A definition with `retention: {:statutory, _}` makes `erase/2` **refuse
      with a reason** rather than comply
- [x] Retroactive sealing is impossible, and a test shows the attempt failing

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates

## Decisions taken

- **A consent is recognised by having no validity period, not by its `kind`.**
  The checklist says "consent has no validity and holds until withdrawn", and
  the obvious implementation reads `kind == :consent` — which `M08` had already
  ruled out: `kind` is a host-chosen atom this library never interprets. So a
  document with `validity: nil` has no expiry and holds until withdrawn, which
  is a property of the document rather than of a label somebody chose. A test
  asserts the same `kind` with a validity does expire.

- **Expiry prompts, and the surface is the proof.** `review/3` returns a state,
  a date and a prompt; there is no function in `Policy` that refuses anything
  because a record is old, and a test asserts the whole exported surface to keep
  it that way. The reasoning is worth keeping: a record does not stop being what
  happened, and whether it is still *operative* is the host's rule. A library
  that blocked would be deciding that for every consumer, including the ones
  whose answer is "ask again next visit and carry on". The prompt is a message
  plus its values, so the host says it in the host's own words.

- **Withdrawal has two shapes, and the sealed one is a new record.** At `:plain`
  it is a state change — `Submission.withdraw/1`, the only mutation any record
  permits, and it refuses from `:sealed` up. Above that the original row cannot
  be touched without breaking the digest that is its reason for existing, so
  `Policy.withdraw/2` produces a `Withdrawal` carrying the record's id, its
  digest and the ground. Both records stay readable and the original keeps
  verifying, which a test asserts rather than assumes.

- **A review has to be *told* about a sealed record's withdrawal, and the first
  version silently lied.** The review before this commit found it: a withdrawn
  `:sealed` consent reviewed as `:valid`, because the withdrawal is a separate
  record and `review/3` had no way to see it. That is the exact case this module
  exists for, answered backwards. `review/3` now takes `:withdrawal`, refuses
  one that references another record, and the documentation says the store
  supplies it in `M17`. The general shape of the mistake is worth naming: when
  a fact moves out of a row to satisfy an append-only invariant, every reader of
  that row has to be told where it went.

- **RDP is idempotent, and that is a requirement rather than a nicety.** §6.7.6
  forbids reducing a second time after the digest is taken, so a reduction that
  changed its own output would make "does this record match its bytes" depend on
  how many times somebody had run it. Four property tests over generated
  captures: idempotent, deterministic, within its epsilon bound, and never
  adding a point. `deviation/2` exposes the bound so an epsilon can be chosen by
  measurement instead of by feel.

- **The round-trip test compares shape, not numbers.** "No visible deformation"
  is not directly assertable, so the test redraws one capture at three sizes,
  normalises each drawing by its own bounding box, and requires the three to be
  identical. It also checks the letterboxing: an 800×200 target for a 480×240
  capture draws at 400 wide and centres it, because a stretched signature is a
  different signature to anybody comparing them.

- **`plausible?/2` says nothing about who signed, and the docs and a test both
  say so.** It catches an empty or accidental capture — a tap, a dot, a sleeve —
  which is a real failure at a desk. It cannot do more: no dynamic property is
  recorded and geometry does not identify a person. The three thresholds are
  the host's to disagree with, and `measure/1` exposes what the decision was
  made on.

- **A tombstone must identify something.** `erase/2` refuses a record carrying
  neither an id nor a digest, because the tombstone it would leave answers "a
  record existed and is gone" without saying which one. A sealed record needs no
  id — its digest names it — and a `:plain` one does. The same rule as `M11`'s
  `correct/3`, arrived at from the other direction.

- **Retention counts calendar years, not 365-day blocks.** Seven years from
  29 February 2024 is 28 February 2031: the day and month are kept and the
  leap day clamps to the end of the month, which is how an obligation written
  in years is read. A test asserts the 365-day approximation would have landed
  a day and a half early.

- **`Erasure` deletes nothing, and says so in its moduledoc.** It decides
  whether an erasure may proceed and produces what must be written; the delete
  and the tombstone write are one transaction in `M17`. Splitting it that way is
  what lets the decision be tested without a database, and the decision is the
  part that has to be right.

- **Dialyzer caught an opacity violation the tests could not.** `Policy` was
  pattern-matching `%Submission{}` to tell a record from a moment, and `t/0` is
  `@opaque` — so that match coupled `Policy` to another module's struct shape.
  `Submission.submission?/1` now answers the question from inside the module
  that owns the type, and both `Policy` and `Erasure` ask through it. Worth
  recording because it is the first finding in this project that only the type
  checker could have made.

- **The review before this commit found four defects**, all fixed with a
  regression test each: the withdrawn-sealed-record review above, a review
  against the wrong definition answering confidently, `valid_until/2` raising a
  `FunctionClauseError` two modules down for a wrong type, and a tombstone that
  could identify nothing. Three of the four are the same shape as the previous
  three milestones' — an input nobody validated — and the fourth is worse,
  because it was a wrong answer rather than a crash.
