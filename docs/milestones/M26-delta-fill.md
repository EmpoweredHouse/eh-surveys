# M26 — `Delta`, graph-aware

Phase: 6 · Estimate: 3d · Status: in-progress · Depends on: M13, M19 and M35

> This file is a **reservation**, not a work order, and it is written the way
> `M21`'s and `M22`'s were: the constraints that are already settled are
> recorded, so that the work order written when the work starts inherits them
> rather than rediscovering them. Whoever starts `M26` writes the rest, and
> `CLAUDE.md`'s rule applies — if these reads are not enough to begin, fixing
> this file is the first task.
>
> `M22` found the limit of this pattern and it is worth repeating here: a
> reservation records the arguments somebody has already had, and it is not a
> survey of the ones still waiting. `M22`'s first decision turned out to be one
> its reservation never mentioned.

## Goal

Let a returning respondent answer only what actually needs answering, without
the record ever claiming they answered something they did not see.

## Read first

`docs/design.md` §2.2 (`questions.key` as cross-version question identity, which
is what makes this possible at all), §2.7's cross-version paragraph (the same
key rule, read the other way), §4 (**there is no cursor**, and every delivery
mechanism is a loop around pure functions) and §4.1 (author-defined order);
`spec/canon-v1.md` §6.4.2, §6.5, §6.5.1 and §6.5.2 (what a record holds for a
question, and why the text is in it at all); `spec/flow-v1.md` §6.4.1 to §6.4.3
(a draft may retain an answer off the path, and completion prunes — "pruning is
not an optimisation"); ADR 0016 (why `M26` survived the retirement and what it
must not become), ADR 0020 (a transition returns no record, and which question
is being asked is the graph's answer rather than a stored cursor); current
`EhSurveys.Draft`, `EhSurveys.Runner`, `EhSurveys.Flow`, `EhSurveys.Definition`
and `EhSurveys.Policy`.

## What is already settled, and is not to be reopened

**It keys on `questions.key`, never on a surrogate.** That is what the stable
key is for (§2.2), it is what `EhSurveys.Results` already does across versions,
and it is the single dependency ADR 0016 named when it kept this milestone.

**It is pure, and it adds nothing external.** ADR 0016 kept `M26` because
"graph-aware delta is pure, needs nothing external". No `EhSurveys.Store`
callback, no scheduler, no process. A host reads the previous record through
`EhSurveys.Results.submission/2` — which is `{:read, id}`, already authorised —
and hands it in.

**There is no cursor, and this must not introduce one.** §4 is explicit: which
question is being asked is derived from the published version's analysed graph
and the answers recorded so far, recomputed every time, "so a respondent who
changes a branching answer reroutes without anything having to be invalidated".
A delta that produced a stored list of *questions still to ask* would be a
cursor with a new name, and the first branching answer would invalidate it.
Whatever `Delta` answers with, the Runner has to be able to take it from there
and recompute.

**It is graph-aware, and that is not a decoration.** A carried-forward answer
can change the route, so the questions that need asking are not a set
difference of keys: a node nobody ever reached may now be reachable, and one
that was answered may now be unreachable. The library already owns the function
that answers this — the traversal — and `Delta` composes with it rather than
reimplementing the reasoning.

**It is not an obligation schedule.** ADR 0016 retired `M27` for being one, and
this is the milestone most likely to grow into it by accident. `Delta` takes a
record the host selected; *which* record, for whom, and whether anybody owes a
new one needs the host's calendar and its notion of a subject, none of which is
here. `EhSurveys.Policy.review/3` already answers *is this record stale* for a
record somebody chose.

**A completed record is pinned and immutable.** A delta reads the old record
and writes nothing to it; the new fill is a **new** record against whichever
version it names. Nothing here is a correction — `EhSurveys.Submission.correct/3`
is what supersedes a record, and a returning respondent answering again is not
correcting the last answer they gave.

**Author order stands** (§4.1): nothing is reordered, and options keep the
order the author declared.

## The decision this milestone must not make by accident

**Whether a carried-forward answer is an answer or a default.**

The convenient implementation puts the previous answers into the new draft and
lets the respondent submit. If they submit without touching a carried node,
that node's outcome is `answered` and the new record's `questions` snapshot
carries the **new** version's text — so the record asserts that this person
answered *this* label, with *these* options and *this* hint, when what they
actually answered was a different version's. `canon-v1` §6.5.1 puts the text in
the payload precisely so that a record does not depend on a definition table
being unaltered; a delta that carried answers across changed text would
manufacture, inside that guarantee, the exact statement it exists to prevent.
And §6.5.2 says why it is not a technicality: option labels and guidance text
can be load-bearing in a dispute.

The distinction is checkable rather than a matter of judgement, and `canon-v1`
§6.5 is what makes it so: a record holds exactly `gate`, `hint`, `label`,
`options` and `type` for a question. So **the same question** has a precise
meaning — those five members, equal — and the two cases separate:

- where a key's five members are unchanged between the two versions, the text
  the respondent saw is the same text, and carrying the answer forward asserts
  nothing false;
- where any of them changed, it does, and the node has to be **presented**
  again with the old value offered as a default rather than recorded as an
  answer.

Three things follow, and each is a way to get this wrong. The gate is one of
the five, so a question promoted from `:optional` to `:blocking` is a changed
question even though its words did not move. A `select_one` whose option
**labels** changed is a changed question even though the stored `value` still
resolves. And a question that is new in the newer version has no previous
answer at all, which is the easy case and the one the tests will all cover.

What this milestone must not do is decide the question by writing whichever
code was shorter. The reason it is reserved is that both readings produce a
working feature, and only one of them produces a record that is true.

## Definition of done

To be written when the work starts.

## Decisions taken

None yet.
