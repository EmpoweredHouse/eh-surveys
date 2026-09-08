# 0011 — Author-defined order without shuffle

Date: 2026-09-08 · Status: accepted · Concerns `M15`

## Context

M15 originally included shuffle groups. The initial uncommitted sketch rewired
an unguarded chain for each fill. For `a -> b -> done`, presenting `[b, a]`
would end at `a`, while `(a, 0)` in the definition still targets `b`. This needs
an interpretation of canon-v1 §6.6.1–§6.6.1.1 beyond ordinary edge lookup.
Keeping the original tail last would restrict useful permutations rather than
remove the added model and reconstruction rules.

The product decision is to remove shuffle altogether: random presentation is
not valuable enough to justify the extra authoring, traversal, validation,
record reconstruction and storage concerns. Limiting it to a subset or moving
it to another milestone would preserve an unwanted feature commitment.

## Decision

Remove the shuffle module sketch and graph field. Do not add shuffle groups to
Definition, per-fill permutation APIs, a random source, descriptor fields or
persistence tables. Do not provide option randomization either. Questions follow
the definition's edges and guards; options keep the order supplied by the
author. Existing branching and recording of presentation order remain intact.

The graph compiler accepts only its documented top-level attributes (`entry`
and `nodes`). Unsupported attributes, including shuffle declarations, return
an error even when empty or malformed. Definition already rejects unknown
struct attributes. A request for unsupported behavior must not silently compile
as an ordinary unshuffled graph.

The frozen specifications and existing vectors are unchanged. flow-v1 §7.1
makes shuffle optional. The library implements the subset without this optional
feature; it does not claim shuffle conformance. The six corpus gaps §7.1–§7.6
remain visible as gaps with a scope explanation, not relabeled as untestable or
covered. No shuffle fixture extension is introduced just to test a feature the
library has removed. A future language-neutral corpus may still cover it.

M15 now covers guard declarations through FieldType, their validators and the
three canon gaps. Definition's checksum remains d2: no definition member has
been added for shuffle. This supersedes the future shuffle commitment in ADR
0010 and the former descriptor promise in design §4; historical decisions and
the frozen specifications are retained as history.

## Consequences

No terminal reconstruction exception or restricted permutation algorithm is
needed. There is no shuffle work scheduled for a later phase. Reintroducing
randomization would require a new product decision and a separate design.
Canonical option arrays and path arrays continue preserving order; that is
record fidelity, not a randomization feature.
