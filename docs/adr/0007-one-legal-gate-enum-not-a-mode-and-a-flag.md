# 0007 — The legal gate is one enum, not a mode plus a tablet flag

Date: 2026-09-07 · Status: accepted · Amends `docs/design.md` §1.4

## The disagreement inside the design reference

`docs/design.md` described the legal gate — what a document's governing rule
*demands*, as opposed to what this library *provides* — in two incompatible
ways. §1.4 named two fields, `signature_mode` plus `tablet_signature_allowed`.
The table set in §2.2 has one column, `definitions.signature_required`.

`M08` had to build one of them, so the disagreement had to be settled rather
than inherited.

## The decision

One field: `signature_required`, taking `:none`, `:electronic`, `:handwritten`
or `:wet_ink`.

| Value | What the rule demands |
|---|---|
| `:none` | no signature |
| `:electronic` | any electronic signature, a recorded consent included |
| `:handwritten` | drawn geometry; a tablet capture satisfies it |
| `:wet_ink` | a physical signature on paper |

The mode-plus-flag shape can express states that mean nothing: wet ink with
tablets allowed, or tablets forbidden on a document that requires no signature
at all. Every such pair had to be either validated away or given an invented
meaning. A single ordered enum has no unrepresentable-state problem to solve,
matches the column that §2.2 already specified, and keeps the publish-time check
to one comparison.

`:handwritten` is where the tablet flag went. The question the flag was really
asking — *may a signature be captured on a screen?* — is the difference between
`:handwritten` and `:wet_ink`, and it reads better as the strength of the
requirement than as a permission attached to it.

## What publishing now checks

Assurance and the legal gate stay two different questions; the single relation
between them is checked at `publish/1`:

- `:electronic` and `:handwritten` cannot be honoured below `:signed`, because
  nothing below `:signed` captures a signature at all.
- `:wet_ink` is satisfied by **no** level, and publishing refuses it with that
  as the stated reason. The requirement is physical; a library that accepted it
  would be implying it had met it.

Checking this at publish rather than only at completion follows the rule already
set for `:timestamped` in §1.2: a configuration or declaration that cannot work
should fail while somebody is authoring the form, not while a respondent waits.

## Why this is not one deployment's shape leaking in

The test from `docs/adr/0006` — *would this still be the right shape for the
third consumer, who has a good network and no tablet?* The consumer with no
tablet declares `:none` or `:electronic` and never encounters the distinction;
the four values carry no assumption about a device, a medium or a jurisdiction's
name. The flag, by contrast, was salient only because tablets were salient to
one engagement. That is the same drift `0006` records, in a smaller place.

## Consequences

- `docs/design.md` §1.4 is corrected to name one field. §2.2 is unchanged, and
  was right.
- `spec/` is untouched: neither specification mentions the legal gate. The
  payload records what *was* captured (`ink`, `signer_role`,
  `identity_method`), never what a rule demanded, so no frozen artifact moves.
- A jurisdiction needing a distinction these four values cannot draw adds a
  value, which is an additive change to a definition column with a defined
  "absent means" — not a new canon version.
