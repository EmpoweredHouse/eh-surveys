# 0008 — A question's description is its hint, and "required" is its gate

Date: 2026-09-07 · Status: accepted · Concerns `M09`

## The request

Two fields to add to every question: a `description`, and a `required` option.
Both are reasonable things to want from a form library, and neither is added.
This records why, because both will be asked for again.

## `required` is the gate, and a second spelling of it would be worse

`spec/canon-v1.md` §6.5 already carries `gate` on every question, with three
values:

| Gate | Meaning |
|---|---|
| `optional` | the fill advances whether or not a value is given |
| `required` | a value is expected; a respondent who declines is **recorded as having declined** |
| `blocking` | the fill cannot advance unanswered, and `skipped`/`refused` are forbidden outcomes (`flow-v1` §6.2.3) |

A boolean beside that gate would permit `gate: :optional, required: true` and
`gate: :blocking, required: false` — states that mean nothing and would have to
be either validated away or given an invented meaning. That is exactly the
shape `docs/adr/0007` removed from the legal gate two hours earlier, and the
answer is the same: say it once, in the field that already says it.

The three-value gate is also strictly more expressive than a boolean, and the
extra value is the one that matters in a record: `required` without `blocking`
is what makes a **refusal** recordable. A form that cannot express "asked, and
declined" either loses that fact or lies about it.

## `description` is the hint, because §6.5 is frozen at five members

The `questions` map in a payload has exactly five members — `gate`, `hint`,
`label`, `options`, `type` — and `canon-v1` is frozen. A sixth member is a new
canon version with its own module and its own vector set, not an edit.

Three paths were available, and the middle one is the trap:

1. **The hint is it.** `hint` is already the secondary text beside a question,
   it is already in the record, and §6.5.2 says why it is carried: guidance
   text can be load-bearing in a dispute. Zero cost, nothing frozen is touched.
2. **A presentation-only `description` column, never in the payload.** This is
   the tempting one and it is an evidentiary hole: the respondent reads text
   that the record does not carry, which is the precise opposite of §6.5.1's
   purpose. Tolerable at `:plain`; at `:sealed` and above it means the digest
   secures a document that is not the document the respondent saw.
3. **`canon-v2` with a sixth member.** The correct route if a long description
   and a short hint ever genuinely need to coexist. Expensive today, and
   nothing is lost by waiting: a new canon version can add a member, while a
   record written under v1 keeps verifying under v1 forever.

Path 1 was taken. A host whose interface calls this text a "description" is
free to label it that way — `EhSurveys.Descriptor` is presentation data under
ordinary semver, and renaming a field for a frontend costs nothing. What does
not happen is a second text field on the question that the record does not
carry.

## Consequences

- `EhSurveys.Question` has `key`, `label`, `hint`, `gate` and `type`, and a
  test asserts that list, so a sixth field cannot be added inattentively.
- No `required` field exists, and a test asserts that too.
- Neither `spec/` nor `docs/design.md` changes: both were already consistent
  with this: §2.2's `questions` table names `label`, `hint`, `gate` and
  `config`, and §4's descriptor lists "type, label, hint, gate, options and
  value".
- If the distinction is genuinely needed later, the route is `canon-v2`, and
  this ADR is the record of what it would be for.
