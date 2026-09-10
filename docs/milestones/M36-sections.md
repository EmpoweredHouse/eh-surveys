# M36 — Section: grouping questions into pages the graph can honour

Phase: 3 · Estimate: 3d · Status: in-progress · Depends on: M19

## Goal

Let an author declare that a run of questions is asked **together**, so that a
renderer showing more than one at a time is describing the definition rather
than inventing a grouping of its own.

`flow-v1` §10.1 gives this library the sequence of nodes and leaves to the
renderer how many it shows at once. That is right, and it leaves a gap: with
nothing in the definition saying which questions belong together, two hosts of
the same form group it two ways and the grouping is versioned nowhere.

## Read first

`docs/design.md` §2.2 (the reserved `sections` table) and §4; `spec/flow-v1.md`
§10; `spec/canon-v1.md` §6.1.1 and §6.5; ADR 0010 (the `d2` checksum and what
joining the digest means), ADR 0011 (the unguarded linear chain, described
there for a feature that was removed).

## The decision this milestone must not make by accident

**A section is a page boundary, not a heading.**

`canon-v1` §6.5 is exhaustive about what the record holds for a question —
`gate`, `hint`, `label`, `options`, `type` — and §6.1.1 makes all fifteen
payload members always present. The payload is frozen forever, so **a section's
title cannot reach the record without `canon-v2`**.

That matters because §6.5.2 gives the reason `hint` *is* in the payload:
guidance text can be load-bearing in a dispute. A heading reading "the
following questions concern the person you care for, not you" is exactly that
kind of text, and a record that did not carry it would be the thing §6.5.1
exists to prevent.

The resolution is already in the library. **A `statement` is a node that
presents text and solicits nothing**, carries its label and hint in the
payload, and appears on the path with outcome `presented` — so "the respondent
read this before answering the next three" is already recordable and already
provable.

So the line is:

- anything the **respondent reads** is a `statement` node, in the record
- a **section** says only *these questions are asked together*, and is not in
  the record

Held that way, `canon-v1` is untouched, the payload does not change, and the
path keeps recording nodes in traversal order (§10.3). A section changes only
how many questions a descriptor offers at once.

## A page is an unguarded segment

In a branching graph a page is well defined only where **no edge inside it
carries a guard**: question 3 cannot be shown beside question 2 when question
2's answer decides whether 3 is reached at all.

So a section is a linear run of nodes with no guarded edge between them, and
that is checkable where every other structural rule is checked — at publish,
by `EhSurveys.Flow.Analysis`, which already walks the graph.

ADR 0011 described this same shape for shuffle groups: "a set of nodes that
form an unguarded linear chain". Shuffle was removed on a product decision;
the structure a page needs is the one that description named.

## Scope

In: the section as a member of a definition, its storage, the publish-time
check that it is an unguarded segment, and a descriptor that offers a whole
page. Out: layout, markup, column counts, anything about how a page looks, and
any section text in the payload — which is the decision above.

## What it costs, and what it does not

**No migration.** `v01.sql` already carries `sections` — `definition_id`,
`position`, `title`, `description` — and `questions.section_position`. Design
§2.2 says they stay empty "until an authoring milestone introduces sections".
This is that milestone.

**No canon change**, per the decision above.

**The definition checksum goes to `d3`.** A section is content, and ADR 0010's
rule is that content joins the digest; a new member means a new serialisation
tag. Earlier values keep their `d2` tag and stay valid, which is the mechanism
that ADR made additive on purpose.

`EhSurveys.Descriptor`'s `questions` is **already a list**, and says in its own
documentation that it is one so that a medium showing a page is describing the
same thing rather than a different one. This is what fills it.

## Definition of done

To be written when the work starts. The shape is: a section on the definition
and in the store, the unguarded-segment check at publish, `Flow.advance/3`
advancing to the end of a page, a descriptor carrying every question of it,
transitions accepting an answer for any question on the current page, contract
checks in `EhSurveys.Store.Conformance` for both adapters, and a record proved
identical to the one the same answers produce one question at a time.

## Decisions taken

None yet. The row and this file were written when the gap was noticed during
`M19`'s closing discussion, so that the payload boundary above is a decision
somebody made rather than one that happened.
