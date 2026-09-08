# 0010 — Publish the content that was analyzed

Date: 2026-09-08 · Status: accepted · Concerns `M14`

## Context

M08's definition carried metadata only. M14 must validate a whole definition:
checking a separately supplied graph would let its type or gate disagree with
what a respondent sees. An empty draft is useful; publishing one violates
flow-v1 §3.1.2.

## Decision

A definition now carries `questions`, `entry` and `edges`. Questions are
Question structs; edges map their keys to ordered edge-attribute lists. The
analyzer derives node types, option values and gates from questions through
Graph.nodes/2. There must be exactly one question for each graph node. A
question without outgoing edges is an error, including a disconnected question
that an author forgot to add to the edge map. Published content is retained by
all version-copying operations.

The checksum tag changes from d1 to d2, because content joins the digest. d2
encodes an explicit set of definition members using deterministic Erlang
external term format. It is an internal change detector, not canon-v1 or a
cross-language evidence format. Earlier d1 values remain identified by their
old tag; sealed submissions and their canonical bytes are untouched.

Analysis is pure and publication does not write persistent_term. Cache ownership
and loading remain an integration concern: M14 has no store or host supervisor
in which to define lifetime or namespace. The design's cache recommendation
still applies to immutable published versions once that integration exists.
Likewise the optional defform syntax is not introduced here: the Mix task reads
a trusted project module's definition/0 function, and every such definition goes
through the same analyzer as a data-authored definition.

## Warnings and limits

Reachability is structural. The analyzer propagates small sets of possible
truth values; it recognizes constant-false guards and earlier always-true
edges, but makes no claim of complete satisfiability analysis. Unknown warnings
consider skipped/refused questions and non-dominating questions that can be
absent on a sibling route. Presence checks can mask unknown explicitly.
Gate warnings conservatively ignore guard satisfiability.

The path report counts edge-distinct routes, so two edges with the same target
still contribute two possible recorded paths. It ignores answers, guards and
outcomes. Longest path counts questions, not the terminal. Shared suffixes are
memoized; neither metric enumerates routes.

The statement-outcome row of §9.1 concerns a vector's traversal, not a
field in a definition. It remains enforced by Flow.traverse/3 and is tested
using the graph produced by the publish analyzer. The two shuffle analysis rows
remain assigned to M15, as its work order already requires.

## Consequences

Metadata-only construction is still valid for a draft. Publication now requires
content. Earlier milestone fixtures explicitly supply content; there is no
permissive production fallback. API authoring can eventually populate the same
three fields without introducing another graph or analyzer.

The existing low-level Draft and Submission APIs still receive questions and
paths from their caller. M19 owns driving a fill from the published graph and
binding those inputs in the Runner; M14 does not claim that end-to-end API
boundary already exists. The integration regression does publish the actual
questions and traverses the analyzer's graph before completing the draft.
