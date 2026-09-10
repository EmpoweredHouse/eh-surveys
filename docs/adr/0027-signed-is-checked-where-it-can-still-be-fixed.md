# 0027 — `:signed` is checked where it can still be fixed

Date: 2026-09-10 · Status: accepted · Amends `docs/design.md` §1.1, §1.2 and
§1.4 · Concerns `M21`

## Context

`docs/design.md` §1.2 says `:signed` "additionally requires a satisfied
signature field, a `signer_role` and an `identity_method`". Three requirements,
and until `M21` the library enforced one of them: `identity_method`. A
definition could declare `:signed` and hold no signature question at all, and a
record could complete at `:signed` with an empty `ink` and no `signer_role`.

The gap is not that the checks were missing. It is that "a satisfied signature
field" has two readings, they disagree about which records may exist, and
picking the wrong one silently destroys the record that matters most.

## The rule for choosing a checkpoint

§1.2 already states it, in its own `:timestamped` bullet: a configured
timestamp client is "**checked at `publish/1`, never at completion**", because
"discovering a missing configuration while someone waits at a desk is the wrong
time". ADR 0007 applied the same rule to the legal gate.

So the question for each requirement is: **is this a property of the form, or
of the fill?** A property of the form is checked while somebody is still
authoring it, because that is the last moment anybody can fix it.

## The signature is a property of the form

The tempting reading is a completion-time rule: *a `:signed` record must carry
ink*. It is wrong.

A form whose first question is a `:blocking` consent routes a declination
straight to a terminal and never reaches the signature at the end. That record
— **this person was asked and said no** — is exactly what a dispute turns on.
A rule demanding ink would refuse to complete it, so a library would be unable
to record a refusal at precisely the level chosen because refusals matter. Worse,
the failure would arrive at the end of a fill, with a respondent present and the
whole traversal already made.

The honest form of the requirement is therefore:

> A definition at `:signed` or above must declare at least one `signature`
> question whose gate is `:blocking`.

`:blocking` is the load-bearing half and it is not a new mechanism.
`EhSurveys.Gate` already says a `:blocking` node "must not carry the outcome
`skipped` or `refused`" (`flow-v1` §6.2.3), and `EhSurveys.Draft` already
enforces it. So the **graph** guarantees what `:signed` promises: every route
that reaches the signature produces one, and a route that does not reach it
recorded why. An `:optional` or `:required` signature at `:signed` is a promise
the respondent may decline to keep, and no second enforcement mechanism is
introduced to catch what the first one already catches.

A form that must record *"declined, and therefore did not sign"* expresses that
with the graph: the declination is a `consent` or `boolean` question that guards
past the signature. The refusal stays in the record, and `:signed` keeps meaning
what it says. What a form may not do is offer the signature and let it be
passed over.

**A second signature may still be passable.** The rule asks for *at least one*
blocking signature, so a witness signature a route may legitimately skip is a
form this library publishes.

## `signer_role` is a property of the fill

Required from `:signed` up, for the reason §1.1 gives for `identity_method`: a
library cannot supply the fact, but it can refuse to let the field be forgotten.

Required **whatever the route did**, including on the declination above. The
capacity somebody is acting in — patient, guardian, witness — is known when the
fill opens rather than when the pen touches the screen, and a rule that dropped
the requirement on exactly the routes ending in a refusal would drop it where it
is worth most: *the guardian declined* says more than *somebody declined*.

`EhSurveys.Grant` does not gain a `signer_role`. It would widen an
authorisation contract carried through three packages to hold a field one call
site reads, and the grant's own list is what attribution means (§3).

## `identity_method`: the document was wrong, not the code

§1.1 said `identity_method` is required "at `:signed` and above".
`EhSurveys.Submission` has required it at every level since `M11`, and that is
right: `canon-v1` §6.1 lists the member as `string` rather than `string | null`
and §6.1.1 makes all fifteen always present, so a `:sealed` record cannot omit
it either; the column is `NOT NULL`; `EhSurveys.Grant` enforces it through
`@enforce_keys`. §1.1 is corrected. The level is where the argument bites
hardest, not where the requirement stops.

## The case nobody declared

Everything above is the case an author **stated**. `M21` also closes the one
they did not, and the shape of that answer was reserved during `M20`'s closing
discussion: **a form that asks somebody to consent or to sign, and is stored at
a level that proves nothing about it, is worth a warning — and only a warning.**

The reservation fixed three lines and they are unchanged: it warns and never
refuses, because the library cannot know what a form is for and a satisfaction
survey asking for consent to be contacted is a real and correct `:plain` form;
it reads the **questions** and never `kind`, which is a host classification
nothing here interprets; and it says what is observable and asserts no legal
conclusion, because `retention: {:statutory, years}` is the controller's
declaration and stays so (ADR 0022).

What the reservation left open was the **predicate**, and it decides both what
the author is told and how much of the suite moves.

**The level is `:plain`, and only `:plain`.** `docs/design.md` §1's table has
`:plain` proving that an answer is stored and `:sealed` proving the content has
not changed since it was recorded. A `:sealed` consent form is digested,
immutable and refused erasure — it is a good consent record, and warning about
it would amount to saying *a consent needs a signature*, which is the legal
claim this warning exists not to make. "Below `:signed`" would say exactly that.

**`retention: nil` is not in the predicate.** The two absences `M20` noticed are
two questions: retention decides whether the record is **kept**, the level
decides whether it **means** anything, and `EhSurveys.Erasure` already treats
them separately — a `:plain` record with `{:statutory, 7}` is refused erasure
with a date and is still mutable and undigested. Folding retention in would make
the warning fire on a condition its own message does not name. The message names
the level; the predicate is the level.

This is the one place where a definition-level warning fires on a **first**
publication. `EhSurveys.Definition.warnings/2` answered `[]` with no previous
version, so it is now two producers: `lowered/2`, which needs a predecessor,
and `unproven/1`, which does not.

## What was rejected

**A completion-time ink rule.** Above: it refuses the declination, and it fails
late.

**Requiring every signature question to be `:blocking`.** A witness signature a
route may pass is a real form, and the promise only needs one node to rest on.

**Reading `kind`.** Settled by `M19` and restated here because a warning is
exactly where the temptation returns: `kind == :consent` is the library reading
meaning into a host's string, and it misses every host that names the same
thing differently.

**A `signer_role` on `EhSurveys.Grant`.** Above.

**Folding `retention` into the warning.** Above.

## Consequences

`docs/design.md` §1.1, §1.2 and §1.4 are corrected. `spec/` is untouched: the
payload already carries `identity_method`, `signer_role` and `ink`, so `M21`
adds no member and no vector moves — which `EhSurveys.SignedTest` proves by
filling two definitions identical but for their level and asserting the
canonical bytes differ in `assurance` and in nothing else.

No migration and no schema version: `submissions.signer_role` has been nullable
`text` and `identity_method` `NOT NULL` since `v01.sql`. No new
`EhSurveys.Store` callback, so the mock stores in three packages are untouched.
No new `jsonb` location.

`EhSurveys.Store.Conformance.Fixtures` makes its signature question `:blocking`
exactly when the requested level requires it, so the shared suite's default
`:sealed` fixture keeps the bytes it had — a gate is a payload member
(`canon-v1` §6.5) and changing it unconditionally would have moved every stored
record in the suite.

One phrase in ADR 0007 is now narrower in practice than it reads: `:electronic`
is described as satisfied by "any electronic signature, a recorded consent
included", and since that ADR already requires `:signed` for it, a definition
declaring `:electronic` now also needs a blocking signature question. The
phrase describes the legal category the value names, not what this library will
accept for it, and ADR 0007's own rule is what makes the difference. It is left
as written.
