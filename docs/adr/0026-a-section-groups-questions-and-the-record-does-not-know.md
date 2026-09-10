# 0026 — A section groups questions, and the record does not know

Date: 2026-09-10 · Status: accepted · Amends `docs/design.md` §2.2
· Concerns `M36`

## Context

`spec/flow-v1.md` §10.1 gives this library the sequence of nodes and leaves how
many of them a renderer displays at once to the renderer. §10.2 goes further and
permits "a whole page of nodes whose presentation grouping matches" — but no
document said where that grouping comes from. With nothing in a definition
saying which questions belong together, two hosts of the same form group it two
ways, and the grouping is versioned nowhere.

`docs/design.md` §2.2 reserved the table for it in `M16` and said it would stay
empty "until an authoring milestone introduces sections". This is that
milestone, and filling the table is the small half of it. The decision is what a
section is allowed to be.

## The decision

**A section is a page boundary, not a heading.**

`spec/canon-v1.md` §6.5 is exhaustive about what a record holds for a question —
`gate`, `hint`, `label`, `options`, `type` — and §6.1.1 makes all fifteen
payload members always present. The payload is frozen forever, so a section's
title cannot reach a record without a `canon-v2` and its own vector set.

That is not a formality, because §6.5.2 gives the reason `hint` *is* in the
payload: guidance text can be load-bearing in a dispute. A heading reading "the
following questions concern the person you care for, not you" is exactly that
kind of text, and a record that did not carry it would be the thing §6.5.1
exists to prevent. So the tempting move — carry the title in the payload, since
it is text the respondent read — is the one that is closed, and the temptation
had to be answered rather than merely refused.

**It is answered, and the answer was already in the library.** A `statement` is
a node that presents text and solicits nothing. It carries its label and hint
into the payload like any other question, and appears on the path with the
outcome `presented` — so "the respondent read this before answering the next
three" is already recordable and already provable, under `canon-v1` as frozen.

The line, therefore:

- anything the respondent reads **and may later have to prove they read** is a
  `statement` node, and is in the record;
- a **section** says only *these questions are asked together*, and is not in
  the record at all.

`EhSurveys.Section` and `EhSurveys.Descriptor` both say this where a reader will
be standing when the question occurs to them, because a boundary documented only
in an ADR is one somebody re-crosses.

### The descriptor carries the title, and a read carries no label

These look contradictory and are not, so both halves are recorded here.

`M36` puts the section's title and description in `EhSurveys.Descriptor`. ADR
0024 and `M35` established that no page of results, answer row, tally question
or tally option carries a label. The difference is what the two are pinned to: a
descriptor describes one fill against **one immutable published version**, which
is why it already carries `label`, `hint` and every option's label; a page of
records spans versions, so any text on it would be one version's printed over
another's. A section's title is the same class of text as a label, and it goes
where labels already go.

Without it the title would be dead data — stored, versioned, and reachable by no
renderer that speaks JSON, which is every renderer on the far side of
`eh_surveys_web`. That would make the column pointless and §4's promise ("the
frontend contract: everything a form needs to be drawn is in it") false for
pages.

### A page is an unguarded segment, and that is this library's rule

A page is well defined only where **no edge inside it carries a guard**:
question 3 cannot be shown beside question 2 when question 2's answer decides
whether 3 is reached at all. So the questions of one section must form a single
linear chain — each of them but the last having exactly one outgoing edge,
unguarded, to the next.

That check lives in `EhSurveys.Flow.Graph.compile/1`, with the structural rules,
and therefore runs at publication through `EhSurveys.Flow.Analysis`. Two things
about it are worth stating:

**It is not in `flow-v1` §9.1, and it is an error anyway.** §9.1's table is the
specification's, sections are not in the specification, and §10.1 puts how many
nodes a screen shows outside it deliberately. But the rule describes a form that
can never behave correctly rather than an answer that happens to be wrong, which
is the test §9.1's own rows meet. `Flow.Graph`'s documentation says which of its
checks is the library's rather than the specification's, so the claim "every
check here is a §9.1 error" is corrected rather than quietly weakened.

**It is in `compile/1` rather than in the analyser alone.** `M36`'s work order
said the analyser, which already walks the graph. The check went one layer down
because `Flow.advance/3` reports the page from the compiled graph, and a graph
whose sections were not chains would make that report nonsense — the invariant
has to hold wherever the graph is used, not only where a definition is
published. `Analysis.run/1` calls `compile/1` and surfaces the errors, so the
check does happen at publication, which is what the work order was asking for.
The referential half — a question naming a section the definition does not
declare — stays in the analyser, because only the analyser can see how many
sections there are.

ADR 0011 described this same shape for shuffle groups: "a set of nodes that form
an unguarded linear chain". Shuffle was removed on a product decision; the
structure a page needs is the one that description named.

**Two of its failures are warnings**, in §9.2's reading — something an author may
legitimately intend. A section holding fewer than two questions is harmless and
almost certainly a mistake, which is word for word what §9.2 says about a
shuffle group of fewer than two nodes. A section a route can enter after its
first question is a shorter page on that route, which is what `advance/3`
reports and is not wrong: converging into the middle of a page is a real form.

### The checksum goes to `d3`

A section is content, and ADR 0010's rule is that content joins the digest, so
the internal serialisation gains `sections` and each question's membership and
the tag moves from `d2` to `d3`. Earlier values keep their own tags and stay
valid, which is the mechanism ADR 0010 made additive on purpose.

Nothing else moves with it. The definition checksum is internal and is not a
payload member, so no vector pins it, no stored record changes, and the corpus
is untouched. That is checked rather than asserted: `M36`'s central test
publishes two definitions identical but for their sections and compares the
**canonical bytes and the digest** of a record filled from each.

## What was rejected

**A section as a member of the payload.** Above: `canon-v1` is frozen, and the
class of text that motivates the request is what `statement` is for.

**A section carrying the keys it groups.** The section would then declare an
order for them, which the graph also declares — two sources of truth for one
fact, and §10.3 requires the path to be in traversal order rather than screen
order. So membership sits on the question, as `questions.section_position`
already had it, and a section carries text and nothing else. The consequence is
that a section's ordinal is its identity: `sections` has no key column, and
inventing one would have been a migration in a milestone that needed none.

**A section as a claim about order.** A section's position identifies it and
does not say when it is asked. Which question is asked when stays the graph's
answer, every time, because there is no cursor (§4).

**Requiring a route to enter a section at its first question.** Rejected as an
error and kept as a warning: converging into a shared tail that happens to be a
page is ordinary, and `advance/3` answers it correctly by reporting the run from
wherever the route came in.

## Consequences

`docs/design.md` §2.2 stops saying the table stays empty and says what a section
is instead; the PostgreSQL package's README does the same. `M17`'s work order
also says it stays empty and is left alone: a closed record keeps its text,
which is the treatment ADR 0016 gave the same situation.

`EhSurveys.Flow.Position` gains `page` and `section`, and
`EhSurveys.Descriptor` gains `section` — both presentation data under ordinary
semantic versioning, which is the whole reason the descriptor's versioning is
not the payload's (§4).

`EhSurveys.Runner`'s transitions accept any question of the current page, in any
order. The path is unaffected, because it comes from walking the graph and never
from the sequence of calls.

No migration, no new `jsonb` location, no new `EhSurveys.Store` callback: a
section is a member of a definition and travels through `put_definition/2` with
the rest of one. The conformance suite carries the round trip and the dangling
membership, because "a store keeps the grouping" is a claim about the contract
and one only PostgreSQL honoured would not be one.
