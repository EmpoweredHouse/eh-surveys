# 0006 — The library is Elixir; only the specification is language-neutral

Date: 2026-09-07 · Status: accepted · Supersedes part of the plan's phase 1

## The correction

The plan had a JavaScript package as the **first** thing built, on the grounds
that canonical bytes must be produced where the screen is. That reasoning leaned
on one prospective consumer's measured network conditions, which is not a
property of a library that may end up in many projects.

Worse, the technical argument does not survive examination.

**Client-side canonicalisation adds no evidentiary strength.** The claim was
what-you-see-is-what-you-sign: bytes built in the browser prove what was on the
screen. They do not. A modified client can canonicalise anything it likes, which
is exactly why §9.2 already forbids a server from trusting a client-supplied
digest. Meanwhile the record already carries the full text of every question
presented (§6.5.1), so a server-produced payload states what was shown just as
completely.

What client-side production actually buys is **offline operation**. That is a
per-deployment requirement, not a library-wide one, and it does not justify
maintaining a second implementation of the most safety-critical component in the
project for every consumer that will never need it.

## The decision

**The library is Elixir.** Bytes are produced server-side, which `canon-v1`
§9.0.2 already names as a legitimate and complete topology.

**The specification stays language-neutral, and that is the reusable artifact.**
`canon-v1`, `flow-v1` and the vector corpus are written so that an
implementation in any language can conform. A consumer who needs offline
operation can write one and has a 83-vector corpus to prove it correct. **We do
not write it.**

The JavaScript conformance runner built in `M03` is kept, demoted from "our
package's test suite" to a **reference runner living with the specification**. It
demonstrates that the corpus is genuinely executable by a second implementation,
which is a property worth being able to show rather than assert. It is not a
published package and there is no `@eh-surveys/client`.

## What this removes

- The plan's own largest stated risk: *"dual implementation of the canonicaliser
  and flow evaluator is the principal long-term risk."* It is gone, not mitigated.
- Roughly nine to twelve days of estimate.
- Four milestones, `M04` through `M07`, retired rather than renumbered — ids are
  stable and are never recycled.
- A signature pad and an offline queue as library concerns. Both are UI, and the
  plan already holds that the frontend contract is data rather than components.
  They belong in an example, where a host can copy them.

## What this does not change

The specifications, which were written to be language-neutral and are unaffected.
The corpus. The assurance ladder. And the `channel` member added earlier today,
which becomes *more* useful rather than less: with server-side production as the
primary topology, a record stating the medium it was presented through is how a
reader tells a supervised device from a chat window.

## The general lesson, which is the reason this ADR exists

The drift was not in an artifact — no specification names the engagement — it was
in the **reasoning**, where one deployment's conditions were promoted to a
library-wide architectural cost. That is harder to catch than a stray name,
because it looks like diligence: measured evidence, honestly cited, applied at
the wrong scope.

The test that should have been applied, and is worth applying to every future
decision here: **would this still be the right shape for the third consumer, who
has a good network and no tablet?**
