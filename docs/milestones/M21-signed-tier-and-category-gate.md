# M21 — The signed tier and the category gate

Phase: 4 · Estimate: 3d · Status: in-progress · Depends on: M12 and M20

> This file is a **reservation**, not a work order. It exists because one
> decision was noticed during `M20`'s closing discussion and would otherwise be
> made by accident when the work starts. The rest of the milestone is written at
> the phase-4 boundary, for the reason `IMPLEMENTATION.md` gives: a detailed
> work order three months out commits us to being wrong in a specific way.

## Goal

Complete `:signed` — a satisfied signature field, a `signer_role` and an
`identity_method`, per `docs/design.md` §1.2 — and enforce the **category
gate**, `signature_required`, which is what the document's governing rule
demands rather than what the library provides (§1.4, ADR 0007).

## Read first

`docs/design.md` §1 through §1.4; ADR 0007 (one legal gate enum, not a mode and
a flag); ADR 0018 (signing is core); ADR 0022 and `M20`'s decisions, for the
erasure policy the reserved decision below refers to; current `Assurance`,
`Definition.publish/2` and `FieldType.Signature`.

## The decision this milestone must not make by accident

**A form that asks somebody to consent or to sign, and is stored at a level
that proves nothing about it, is worth a warning — and only a warning.**

`M20` resolved that a sealed record is never erased and that `retention:
{:statutory, years}` is what makes a refusal carry a date. Both of those
protect a record only if somebody chose them while authoring, and today
**neither absence says anything**: `assurance: :plain` is legal and silent, and
`retention: nil` is legal and silent. So a medical questionnaire authored at
`:plain` with no retention is erasable, and §1.3's "retroactive sealing is
impossible" means the moment anybody notices is the moment it cannot be
repaired.

That is this milestone's business because this is where the library already
asks *what does the governing rule require?* The gate answers it when the
author stated a requirement. The warning is the same question asked of a form
whose requirement nobody declared.

Three lines, and each of them is a way to get this wrong.

**It warns; it never refuses.** `Assurance.satisfies?/2` already *refuses* the
stated case — a document declaring `signature_required: :electronic` cannot be
honoured below `:signed`, and a `:wet_ink` one fails at every level. This is the
unstated case, and there the library must not decide: it cannot know what a form
is for, and refusing would make it the arbiter of which forms are evidential on
the author's behalf. A satisfaction survey asking for consent to be contacted is
a real and correct `:plain` form.

**It reads the questions, never `kind`.** `kind` is a host classification this
library does not interpret — `M19` settled that, and `EhSurveys.Store.Normalize.kind/1`
is why a host authoring over JSON can only name a classification its own code
already mentions. A warning keyed on `kind == :consent` would be the library
reading meaning into a host's string, and it would miss every host that calls
the same thing something else. The signal is **structural**: a definition
holding a `consent` or a `signature` question is one that asks somebody to agree
or to sign, and that is a fact about the form rather than a name for it.

**It says what the library can see, and makes no legal claim.** "This form asks
for a consent and is stored at a level that proves nothing about its content" is
observable here. "You are not compliant" is not, and never will be:
`retention: {:statutory, years}` is the controller's declaration and stays so
(ADR 0022). The message is a template with its values, like every other, so a
host renders it in its own domain.

## What it costs

`Definition.publish/2` already returns warnings and already has a definition-level
producer — but `warnings/2` answers `[]` when there is no previous version, so
**a first version gets no definition-level warning at all today**. That function
is the one that has to change, and the change is the one place where "warns on a
first publication" becomes possible.

It will move existing assertions. Several tests assert `{:ok, published, []}`
over fixtures that would now warn — `M20`'s own erasure suite builds a `:plain`
consent form on purpose — which is `M19`'s pitfall about `:required` nodes
arriving again for a different reason. Expect to take `_warnings` in the places
where the warning is not the subject, and to say why in a comment.

## Scope

In, for the reserved part: the publish-time warning above, and whatever
`warnings/2` needs in order to fire on a first version. The rest of the
milestone — the `:signed` requirements and the category gate — is scoped when
the work order is written.

Out: refusing any of it; reading `kind`; anything that asserts a legal
conclusion; and any change to `retention`'s meaning, which ADR 0022 settled.

## Definition of done

To be written when the work starts.

## Decisions taken

None yet. This file was written during `M20`'s closing discussion, when the
question "so if a patient asks for erasure and later sues, do we still have the
form?" turned out to have a good answer — the library refuses to erase a sealed
record, and a declared statutory retention refuses with a date — and one bad
one: neither protection is chosen for you, and forgetting both is silent. The
decision recorded here is the shape of the reminder, so that it is a warning
somebody designed rather than a refusal somebody added under pressure.
