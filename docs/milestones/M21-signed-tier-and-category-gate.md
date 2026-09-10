# M21 — The signed tier and the category gate

Phase: 4 · Estimate: 3d · Status: done · Depends on: M12 and M20

> This file was a **reservation** until the phase-4 boundary: one decision was
> noticed during `M20`'s closing discussion and would otherwise have been made
> by accident when the work started. That decision is under "The decision this
> milestone must not make by accident" and is unchanged. Everything else was
> written when the work began, for the reason `IMPLEMENTATION.md` gives.

## Goal

Complete `:signed` — a satisfied signature field, a `signer_role` and an
`identity_method`, per `docs/design.md` §1.2 — and enforce the **category
gate**, `signature_required`, which is what the document's governing rule
demands rather than what the library provides (§1.4, ADR 0007).

## Read first

`docs/design.md` §1 through §1.4; ADR 0007 (one legal gate enum, not a mode and
a flag); ADR 0018 (signing is core); ADR 0022 and `M20`'s decisions, for the
erasure policy the reserved decision below refers to; ADR 0026, for the reading
of `flow-v1` §9.2 that decides whether a finding is an error or a warning;
current `Assurance`, `Definition.publish/2`, `EhSurveys.Gate` and
`FieldType.Signature`.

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

## What `:signed` requires, and where each half is checked

`docs/design.md` §1.2 says `:signed` "additionally requires a satisfied
signature field, a `signer_role` and an `identity_method`". Three requirements
and two different checkpoints, and putting one at the wrong checkpoint is the
way to get this milestone wrong.

§1.2 already names the rule for choosing, in its own `:timestamped` bullet: a
configured timestamp client is "**checked at `publish/1`, never at
completion**", because "discovering a missing configuration while someone waits
at a desk is the wrong time". ADR 0007 applied the same rule to the legal gate.
So the test is: **is this a property of the form, or of the fill?** A property
of the form is checked while somebody is authoring it.

### The signature is a property of the form, and is checked at publication

"A satisfied signature field" is tempting to read as a completion-time rule —
*a `:signed` record must carry ink*. That reading is wrong, and it is wrong in
a way that destroys the record that matters most.

A form whose first question is a `:blocking` consent routes a declination
straight to a terminal, and never reaches the signature at the end. That record
— *this person was asked and said no* — is exactly the record a dispute turns
on, and a rule demanding ink would refuse to complete it. The library would be
unable to record a refusal at the level chosen because refusals matter.

The honest form of the requirement is therefore about the **form**, not the
fill:

> A definition at `:signed` or above must declare at least one `signature`
> question whose gate is `:blocking`.

`:blocking` is the load-bearing half, and it is not a new mechanism. `EhSurveys.Gate`
already says a `:blocking` node "must not carry the outcome `skipped` or
`refused`" (`flow-v1` §6.2.3), and `EhSurveys.Draft` already enforces it. So
the graph, not a second check, guarantees the thing `:signed` promises: **every
route that reaches the signature produces one, and a route that does not reach
it recorded why it did not.** An `:optional` or `:required` signature at
`:signed` is a promise the form cannot keep — the respondent may pass it — and
saying so at publication is the only time the author can still fix it.

This also settles pitfall 31 from `M20`, which is a real design question rather
than a fixture quirk. A form that must be able to record *"declined, and
therefore did not sign"* expresses that with the **graph**: the declination is
a `consent` or `boolean` question that guards past the signature. The refusal
stays in the record, and `:signed` keeps meaning what it says. What the form
may not do is offer the signature and let it be passed over.

Two failures, two messages, because they send the author to different places: a
definition declaring no `signature` question at all, and one whose signature
questions are all passable.

### `signer_role` is a property of the fill, and is checked at completion

`take_strings/2` accepts `signer_role` as `optional_string` at every level.
From `:signed` up it becomes required, for the same reason §1.1 gives for
`identity_method`: a library cannot supply the fact, but it can refuse to let
the field be forgotten.

It is required **whatever the route did**, including on the declination above,
and that is deliberate. `signer_role` is the capacity the respondent is acting
in — patient, guardian, witness — which is known when the fill opens rather
than when the pen touches the screen. A record saying *the guardian declined*
is more useful than one saying *somebody declined*, and a rule that dropped the
requirement on exactly the routes that end in a refusal would drop it where it
is most worth having.

`canon-v1` §6.1 already carries `signer_role` as `string | null` and the column
is already nullable. Nothing about the payload or the schema moves: this is a
validation, and the milestone proves that rather than asserting it.

### `identity_method`: the document is wrong, not the code

`docs/design.md` §1.1 says `identity_method` is "required with **no default** at
`:signed` and above". `Submission.take_strings/2` requires it at **every**
level, and has since `M11`.

The code is right and the document is corrected. `canon-v1` §6.1 lists
`identity_method` as `string`, not `string | null`, and §6.1.1 makes all fifteen
members always present — so a `:sealed` record cannot omit it either.
`submissions.identity_method` is `NOT NULL` and `EhSurveys.Grant` enforces it
through `@enforce_keys`. §1.1's sentence was written where the argument bites
hardest, not where the requirement stops.

## The warning's predicate, which the reservation did not fix

The reservation fixed the warning's **shape** and left its **predicate** open,
and the predicate decides both what the author is told and how much of the
suite moves. Two questions, decided here.

**Which level?** `:plain`, and only `:plain` — the predicate is `assurance ==
:plain`, written as `not Assurance.satisfies?(assurance, :sealed)`.

The reservation's own sentence names it: "stored at a level that proves nothing
about its content". `docs/design.md` §1's table says `:plain` adds *nothing* and
proves *an answer is stored*; `:sealed` proves the content has not changed since
it was recorded. A `:sealed` consent form is digested, immutable and refused
erasure — it is a good consent record, and warning about it would be the library
saying *a consent needs a signature*, which is the legal claim it must not make.
The line "below `:signed`" would say exactly that.

**Does `retention: nil` belong in it?** No. The two absences `M20` noticed are
genuinely two questions: retention decides whether the record is **kept**,
assurance decides whether it **means** anything. They do not compose into one
condition, and `Erasure` already treats them separately — a `:plain` record with
`{:statutory, 7}` is refused erasure with a date and is still mutable and
undigested, so it still earns the sentence the warning says.

Folding retention in would make the warning fire on a condition its own message
does not name, which is the defect `M36`'s review found in a different place.
The message says what the level does not prove; the predicate is the level.

The blast radius follows from that and is smaller than it looked: the
conformance fixture defaults to `:sealed` and `Conformance.published!/2` already
discards warnings, so the shared suite does not move at all. What moves is the
handful of core and web tests that publish a `:plain` definition holding a
`consent` or a `signature` question and assert an empty warning list.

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

## What it does not cost

**No migration, and the schema stays at version 4.** `submissions.signer_role`
is already nullable `text` and `identity_method` already `NOT NULL`, both since
`v01.sql`. Nothing here is stored that was not stored before.

**No change to `canon-v1`.** The payload already carries `identity_method`,
`signer_role` and `ink`. M21 requires them where a level requires them; it adds
no member, and the suite proves it (below).

**No new `EhSurveys.Store` callback**, and therefore no change to the three
packages' mock stores. Every check here is core validation in `Definition` and
`Submission`. The count stays at sixteen.

**No new `jsonb`, no new vectors, no `spec/` edit.**

## Scope

In: the three `:signed` requirements above and where each is checked; the
publish-time warning and whatever `warnings/2` needs in order to fire on a
first version; the correction to `docs/design.md` §1.1; the ADR recording the
checkpoint rule and the warning's predicate.

The **category gate** is in as a matter of verification rather than of new
code: `validate_gate_satisfiable/1` already refuses `:electronic` and
`:handwritten` below `:signed` and refuses `:wet_ink` at every level, which is
the whole of ADR 0007's rule. What M21 owes it is the check that the gate and
the new level rule compose — a definition failing both says both — and the
statement, in the Decisions, of what `:electronic`'s "a recorded consent
included" now means in practice.

Out: refusing anything in the unstated case; reading `kind`; anything that
asserts a legal conclusion; any change to `retention`'s meaning, which ADR 0022
settled; a completion-time ink rule, for the reason given above; a
`signer_role` on `EhSurveys.Grant`, which would widen an authorisation contract
in three packages to carry a field only one call site reads; and any second
signatory, which `docs/design.md` §1.2 already sends to `canon-v2`.

## Definition of done

1. **`Definition.publish/2` refuses a definition at `:signed` or above that
   declares no `signature` question**, and refuses one whose `signature`
   questions are all passable, with two distinct messages naming the gate the
   promise needs. Both are keyed `:assurance` and both accumulate with the
   other publish errors rather than short-circuiting them.
2. **The new check is defensive about malformed content.** It runs beside
   `Flow.Analysis`, whose errors it does not depend on, so it must not raise on
   a `questions` list holding something that is not a `Question` — it matches
   the field-type structs rather than dispatching the protocol.
3. **`Submission.complete/2` requires `signer_role` from `:signed` up** and
   keeps accepting its absence below, with the existing `optional_string`
   shape's checks still applied to a value that is given.
4. **`Definition.warnings/2` fires on a first publication**, warning when a
   `:plain` definition holds a `consent` or a `signature` question. It warns,
   never refuses, reads no `kind`, asserts no legal conclusion, and its message
   is a template with its values.
5. **The two publish-time producers compose.** A `:plain` definition holding a
   consent, published over a `:sealed` predecessor, gets both the lowering
   warning and this one; a definition failing the legal gate and the level rule
   gets both errors.
6. **The record did not change meaning.** A test publishes two definitions
   identical but for their assurance — one `:sealed`, one `:signed` — fills
   both identically with the same `signer_role`, and asserts the canonical
   bytes differ in exactly the `assurance` member and in nothing else, and that
   both digests verify. That is the assertion that M21 added a requirement and
   not a payload member: `signer_role` is in a `:sealed` record's bytes already.
7. **A declination completes.** A test fills a `:signed` definition whose
   `:blocking` consent routes `false` to a terminal before the signature,
   completes it with `ink: %{}`, and asserts the record seals — with its
   `signer_role`, and with the refusal on the path.
8. `docs/design.md` §1.1 says where `identity_method` is required, and an ADR
   records the checkpoint rule, the `:blocking` decision and the warning's
   predicate.
9. All gates green in all three packages, both PostgreSQL versions, and the
   five scripts. `/code-review high` and CodeRabbit both answered in writing.
   No `TODO`/`FIXME`; every public function documented.

## Decisions taken

ADR 0027 records the two decisions this milestone existed to make — where each
of `:signed`'s three requirements is checked, and the warning's predicate — and
their consequences. The rest, including what the reviews changed:

- **"A satisfied signature field" is a property of the form, not of the
  record.** The completion-time reading — a `:signed` record must carry ink —
  was rejected because it refuses the declination: a blocking consent routes
  `false` to a terminal and never reaches the signature, and *asked, and said
  no* is the record a dispute turns on. So the rule is that a definition at
  `:signed` or above must declare a `signature` question whose gate is
  `:blocking`, checked at publication for the reason `docs/design.md` §1.2
  already gives for `:timestamped`.

- **No second enforcement mechanism was added.** `EhSurveys.Gate` already
  forbids `:skipped` and `:refused` on a blocking node (`flow-v1` §6.2.3) and
  `EhSurveys.Draft` already enforces it, so the graph guarantees what `:signed`
  promises. The publish-time rule only makes the author put the promise on a
  node that machinery covers. A form needing to record *"declined, therefore
  did not sign"* expresses it with a guard past the signature, which keeps the
  refusal in the record.

- **At least one blocking signature, not every one.** A witness signature a
  route may legitimately pass over is a real form, and the promise needs one
  node to rest on. `EhSurveys.SignedTest` publishes exactly that shape.

- **`signer_role` is required at `:signed` whatever the route did**, including
  on the declination. It is the capacity somebody acted in, known when the fill
  opens rather than when the pen touches the screen, and dropping it on the
  routes that end in a refusal would drop it where it is worth most.
  `EhSurveys.Grant` did **not** gain the field: widening an authorisation
  contract carried through three packages for one call site is the wrong trade,
  and the grant's own list is what attribution means (§3).

- **The warning's predicate is the level, and only `:plain`.** The reservation
  fixed the shape and left this open. `:sealed` proves the content has not
  changed, so a `:sealed` consent form is a good consent record and warning
  about it would amount to saying that a consent needs a signature — the legal
  claim the warning exists not to make. `retention` stays out: it decides
  whether the record is kept, the level decides whether it means anything, and
  a predicate the message does not name is the defect `M36`'s review found
  elsewhere.

- **`Definition.warnings/2` is two producers now.** `lowered/2` needs a
  predecessor and `unproven/1` does not, which is the whole of "a first
  publication can warn". They compose rather than replace: a `:plain` consent
  form published over a `:sealed` predecessor gets both, which is asserted in
  the core and again over HTTP.

- **`docs/design.md` §1.1 was wrong and the code was right.** It said
  `identity_method` is required "at `:signed` and above";
  `EhSurveys.Submission` has required it at every level since `M11`, and
  `canon-v1` §6.1 lists it as `string` rather than `string | null`. The
  document is corrected rather than the code relaxed.

- **The category gate needed no new code, and that is the finding.**
  `validate_gate_satisfiable/1` already implements the whole of ADR 0007. What
  `M21` owed it was proof that it composes with the new level rule — a
  definition failing both is told both, keyed separately — and one honest
  note: since ADR 0007 already requires `:signed` for `:electronic`, and
  `:signed` now requires a blocking signature question, that ADR's phrase "any
  electronic signature, a recorded consent included" describes the legal
  category the value names rather than what this library will accept for it.
  ADR 0007 is left as written and ADR 0027 says so.

- **The conformance fixture's signature question is `:blocking` exactly when
  the level asks for it.** Making it blocking unconditionally would have moved
  every record the shared suite stores, because a gate is a payload member
  (`canon-v1` §6.5). At the fixture's default `:sealed` the bytes are
  unchanged, which is why the 76-point contract suite did not move.

- **An already-published `:signed` definition is not retroactively refused.**
  The check runs in `publish/2`; a stored published row is read back through
  `Store.Definition.from_rows/2` and never re-validated. What a host upgrading
  will meet is a **draft** at `:signed` that no longer publishes — which is the
  intended moment to be told, and the only one where it can still be fixed.

### What the reviews changed

`/code-review high` found three, and all three are fixed:

1. `signer_role_errors/2` answered "is required from signed up" for a value
   that was **given wrongly** — `123`, or `""` — rather than forgotten. Below
   `:signed` the same input correctly said "must be text", so the two levels
   disagreed about what the input's defect was. There are now two messages.
2. `Fixtures.definition/1` read `Keyword.get(opts, :assurance, :sealed)` twice,
   once for the struct and once to choose the signature gate. Changing one and
   missing the other would have broken every `published!/2` in the shared suite
   with a cause two lines from its symptom. It is read once.
3. The passable-signature message interpolated a list into a singular
   predicate — "every signature question here is [:optional, :required]" — which
   states that each question has both gates. It names the set of gates instead.

CodeRabbit found one, it did not overlap, and it was real:

4. The warning **said the record could be erased** — over a definition
   declaring `retention: {:statutory, years}`, which is precisely the case
   `EhSurveys.Erasure` refuses, and refuses with a date. The warning was
   contradicting the module that answers the question, in the one case this
   milestone had written a test for. There are now two messages: mutability
   and the impossibility of sealing later hold at `:plain` whatever else the
   definition says, erasability does not. The **predicate is unchanged** —
   which of the three consequences is said depends on retention, whether
   anything is said does not — and the test for it now asserts the absence of
   the claim rather than only the presence of the warning.

   The lesson is narrower than "check the messages": the argument for keeping
   retention out of the *predicate* was right, and it quietly licensed leaving
   it out of the *sentence* too, where it did not belong.

## Verification

- core: **286 doctests, 4 properties, 1368 tests**, 99.8% coverage, Dialyzer
  clean, credo clean, zero runtime dependencies
- `eh_surveys_postgres`: 3 doctests and 148 tests on PostgreSQL **16 and 18**,
  including the 76-point contract suite, unchanged
- `eh_surveys_web`: 8 doctests and 87 tests, Dialyzer clean
- 56 canon and 30 flow vectors; core-only, conformance, vector-coverage,
  scheme-only neutrality and web all green
- schema still at version **4**; `EhSurveys.Store` still has sixteen callbacks;
  the definition checksum is still `d3`
- the record's meaning is unchanged, and it is proved rather than asserted:
  `EhSurveys.SignedTest` fills two definitions identical but for their level and
  asserts the canonical bytes differ in the `assurance` member and nowhere else
