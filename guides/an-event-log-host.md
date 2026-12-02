# An event-log host

For a host whose source of truth is an append-only log of facts: what a fill
becomes in that log, where a withdrawal lives, and what erasure asks of a log
that cannot forget either.

Every `elixir` block below is executed in CI against `eh_surveys` alone.

## Two records, and which one is which

A host built on an event log keeps every business fact as an event and derives
everything else from them. Adding this library gives it a second store of
truth: the record — canonical bytes, a digest, the answers, any ink — lives in
the store, and nowhere else.

Keep it that way. The log records **what the host decided on the strength of a
record**, and points at the record; it does not hold a copy of it. Three
reasons, each already settled elsewhere in this tree:

- **A copy is a second source of truth that nobody verifies.** `docs/adr/0028`
  refuses to let even the evidence bundle become one: the bytes are the
  record, and everything else is a projection of them. Answers copied into
  events are a projection with no digest over it.
- **The log cannot forget, and answers are personal data.** The ordinary answer
  to an erasure request against a sealed record is to *unlink* it
  (`docs/adr/0022`), which only works if nothing tying a person to the answers
  sits in storage that cannot delete. An event carrying the answers is exactly
  such storage.
- **The store already answers the questions a log would be asked.** Reading a
  record, its answers and a tally back is `EhSurveys.Results`, over the same
  tables (`docs/adr/0014`), and authorised per read (`docs/adr/0024`).

The one exception is an answer a later decision of the host's own reads — a
yes or a no that something else waits on. Recording that as the host's fact is
legitimate, and it is then the host's personal data in the host's log, under
the host's own erasure rules. Decide it per question, on purpose, and record
the value rather than the question's text.

## What a completed fill becomes

```elixir
alias EhSurveys.{Definition, FieldType, Grant, Policy, Question, Runner, Submission}

{:ok, draft} =
  Definition.new(
    slug: "contact_consent",
    kind: :consent,
    assurance: :sealed,
    signature_required: :none
  )

{:ok, form, _warnings} =
  Definition.publish(%{
    draft
    | questions: [
        %Question{
          key: "contact",
          label: "May we email you about changes to the service?",
          gate: :blocking,
          type: %FieldType.Consent{}
        }
      ],
      entry: "contact",
      edges: %{"contact" => [%{target: {:terminal, "done"}}]}
  })

{:ok, grant} = Grant.new(identity_method: "staff_witnessed", subject_ref: "subject_7f3a")
{:ok, _descriptor, state} = Runner.start(form, grant, channel: "desk", ttl: {:hours, 1})
{:ok, _descriptor, state} = Runner.answer(state, "contact", true)
{:ok, record} = Runner.complete(state, id: "fill_0001")
```

The fact the host appends is a handful of identifiers, every one read through
`EhSurveys.Submission`, because the struct is opaque:

```elixir
completed = %{
  record_id: Submission.id(record),
  definition_slug: Submission.definition_slug(record),
  definition_version: Submission.definition_version(record),
  assurance: Submission.assurance(record),
  digest: Submission.digest(record),
  subject_ref: Submission.context(record).subject_ref,
  supersedes: Submission.supersedes(record)
}

"fill_0001" = completed.record_id
{"contact_consent", 1} = {completed.definition_slug, completed.definition_version}
"sha256:" <> _ = completed.digest
nil = completed.supersedes
```

**The id is the host's**, chosen before the store is called, so the event can
name the record before the record exists. **The digest** is `nil` at `:plain`
and present from `:sealed` up. **The definition** is a slug and a version, and
both matter: a fill is pinned to the version it was made against, and a
version is never edited. **The subject** is whatever opaque reference the host
put on the grant — see the last section for what that reference may be.
**`supersedes`** is `nil` for a first record and `{id, reason}` for a
correction, which is a new record and therefore a new fact; the old record and
the old fact both stay.

### Store first, then the fact

`EhSurveys.Store.put_submission/2` is idempotent on the host's id: the same id
with the same content is `{:ok, stored}` and writes nothing a second time, and
the same id with different content is `{:error, {:conflict, :content_differs}}`.
So the order that survives a crash between the two writes is the store, then
the log. A retry after a failed append stores again harmlessly and appends.

The other order leaves a fact naming a record the store never received, and
nothing in either system notices.

## The digest in the log is a check, not a copy

A digest kept in the host's own fact is the host's independent statement of
which bytes it decided on. Checked against the store's bytes, it says whether
the store still holds them:

```elixir
alias EhSurveys.Verification
alias EhSurveys.Verification.Seal

seal = %Seal{
  id: completed.record_id,
  assurance: completed.assurance,
  canon_version: "canon-v1",
  digest: completed.digest,
  bytes: Submission.bytes(record)
}

:ok = Verification.check(seal)
:digest_mismatch = Verification.check(%{seal | bytes: "bytes somebody replaced"})
```

`guides/running-verification.md` has the five answers and the sweep. What the
log adds is a digest the store cannot rewrite.

A digest is **pseudonymous, not anonymous**: `docs/adr/0022` corrects the
claim that it is not usefully personal data, because a holder of a candidate
record can confirm a guess against it. It is what ties the fact to the record,
and that tie is what unlinking leaves intact on purpose.

## A sealed withdrawal is the host's to keep

From `:sealed` up a record cannot change, so a withdrawal is a new statement
about it rather than a state on it. `EhSurveys.Policy.withdraw/2` builds that
statement, and **no `EhSurveys.Store` callback persists it**:
`withdraw_submission/2` is the `:plain` half and answers
`{:error, {:conflict, :sealed_record}}` from `:sealed` up. For a host with a
log the withdrawal is simply its next fact.

```elixir
{:ok, {:new_record, withdrawal}} = Policy.withdraw(record, ground: "asked in writing")

withdrawn = %{
  record_id: withdrawal.submission_id,
  definition_slug: withdrawal.definition_slug,
  definition_version: withdrawal.definition_version,
  digest: withdrawal.digest,
  ground: withdrawal.ground,
  withdrawn_at: withdrawal.withdrawn_at
}

"fill_0001" = withdrawn.record_id
```

It carries no answers. `ground` is required, because a withdrawal with no
ground cannot be told from a mistake — and it is copied into a log that cannot
forget, so it is a reason of the host's own vocabulary ("asked in writing",
"asked at the desk"), never the person's words. `EhSurveys.Policy.withdraw/2`
accepts any non-empty string; what goes into the log is the host's call, and a
free-text explanation in it survives every unlinking below.

The part a host gets wrong by default is reading it back. **The record does not
know it was withdrawn**, so a review that is not told answers that the consent
still holds:

```elixir
%{state: :indefinite} = Policy.review(form, record)
```

The host rebuilds the withdrawal from its fact and hands it in:

```elixir
from_the_log = %EhSurveys.Policy.Withdrawal{
  submission_id: withdrawn.record_id,
  definition_slug: withdrawn.definition_slug,
  definition_version: withdrawn.definition_version,
  digest: withdrawn.digest,
  ground: withdrawn.ground,
  withdrawn_at: withdrawn.withdrawn_at
}

%{state: :withdrawn, prompt: {message, _}} =
  Policy.review(form, record, withdrawal: from_the_log)

true = message =~ "not operative"
```

`review/3` raises when the withdrawal matches the record by **neither** its id
nor its digest, so a fact attached to the wrong fill is a crash rather than a
confident wrong answer. Either one matching is enough: a fact whose id is wrong
and whose digest is right still reviews as `:withdrawn`. A host that wants the
two to agree checks both against its own fact before the review.

At `:plain` the store does change the row's state, and the host records the
same fact anyway: the log is where its own decisions read from, and a state
that exists only in the store is one the log cannot replay.

**For a withdrawal the order is the other way round: the fact first.** A
completed record has to exist before a fact can name it, which is why a fill is
stored first. A withdrawal is the opposite case: the fact carries everything —
the record it names, the ground, the moment — and the store, at `:plain`, keeps
only a state that follows from it. `withdraw_submission/2` changes that state
and nothing else, so a store written first and a log append that then fails
leaves a withdrawn row from which the ground and the moment cannot be
recovered.

So the host appends the withdrawal fact, and only then:

- **from `:sealed` up**, there is nothing more to do — the fact **is** the
  withdrawal;
- **at `:plain`**, it calls `withdraw_submission/2`, and repeats the call
  until it answers: a validation error saying the record is already withdrawn
  means an earlier attempt went through, which is success.

A withdrawal counts from the moment its fact is in the log: that is when the
host acknowledges it and stops acting on the consent, and a `:plain` row not
yet marked is reconciled from the fact rather than the other way round.

**An append that fails may still have happened.** A timeout or a dropped
connection says nothing about whether the log committed, and a withdrawal
appended twice is a log that says it twice. So the log itself has to refuse
the second one: key the fact by the record's id — a record is withdrawn at most
once — in a way the log enforces, or append with an atomic check, such as an
expected version of the record's stream. Reading the log first and appending
if nothing is there is not enough, because the first append may still be in
flight when the read finds nothing.

## Erasure: unlink, and keep the link out of the log

`docs/adr/0022` gives a host three moves against an erasure request for a
sealed record — unlink, wait with a date, or decide with an authority the
application does not hold — and the first is the ordinary one. It deletes the
mapping from `subject_ref` to the person, in the host's own tables, after
which the record and every fact about it name a token nobody can resolve.

A log changes one thing about that move: **the mapping must live somewhere the
host can delete.** So the `subject_ref` a host puts on the grant is a token of
its own, never a person's identifier, and the table or the erasable personal
data that resolves the token is the one the erasure deletes. A fact that
carries a name, an e-mail address or any identifier the person is known by
outside the host makes unlinking impossible, because the link is then in the
log.

The same holds for any answer the host chose to record as its own fact (the
first section's exception): it is personal data in the log, and it is erased
by whatever means the host's log already has for its personal data, not by
this library.

`mix eh_surveys.orphans` then reports the tokens the store still carries and
the host no longer resolves — through the host's own `EhSurveys.References`
implementation — so an unlinking is auditable rather than invisible.
`EhSurveys.Orphans` explains why it cannot tell an unlinking from a lost
person, and does not try.

Unlinking does not make the residue anonymous by itself. A free-text answer
may say who wrote it, and a small enough population can be singled out from
the answers alone; `docs/adr/0022` leaves that assessment to the controller,
and so does this guide.

## What to read next

- **`guides/choosing-a-level.md`** — which level a form needs, which decides
  whether there is a digest to keep at all.
- **`guides/running-verification.md`** — the sweep that the digest in the log
  can be checked against.
- **`docs/adr/0022`** — erasure, in full, with its sources.
- **`examples/headless`** — a store, an HTTP API and authorisation over a real
  database, which is the half of this guide a log does not replace.
