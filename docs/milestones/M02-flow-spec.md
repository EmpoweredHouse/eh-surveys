# M02 — Write `spec/flow-v1.md`

Phase: 0 · Estimate: 2d · Status: done · Depends on: M01

## Goal

The normative document defining branching: the graph model, guard grammar,
evaluation semantics and path recording. Separate from `canon-v1` because it
applies at every assurance level, including forms that are never hashed.

## Read first

The plan's §6 in full. It is the longest section for a reason.

## Scope

In: node and edge model, edge ordering and totality, the guard AST grammar,
three-valued evaluation, path record format, the pruning rule at completion, and
the publish-time analysis rules with their severities.

Out: the byte encoding (`M01`), any code, any vectors (`M03`).

## Deliverables

- `spec/flow-v1.md`, numbered clauses, frozen on publication

## Definition of done

- [x] The graph model is exhaustive: what a node is, what an edge carries,
      what a terminal is
- [x] **Edges are ordered and first match wins**, and every node is total via a
      mandatory default edge — stated as a requirement, not a suggestion
- [x] The guard AST grammar is given as a grammar: `eq ne lt lte gt gte`,
      `in not_in`, `contains`, `answered blank`, `all any not` — and nothing else
- [x] **Arithmetic is explicitly excluded**, with the float-drift reason
- [x] Three-valued evaluation has a truth table. An unanswered dependency is
      `unknown`, never false, and an `unknown` node is neither presented nor
      recorded as skipped
- [x] The path record format is specified: ordered, with the edge taken and an
      outcome of answered / skipped / refused
- [x] The pruning rule at completion is unambiguous: only on-path answers survive
- [x] Page-level and field-level branching are both covered
- [x] Publish-time analysis lists every check with its severity, matching §6.5
- [x] Two authoring syntaxes are described as compiling to **one** representation,
      so no reader thinks there are two evaluators

## Verify

Write three flows by hand against the document — a linear one, a two-branch
screener, and one with a converging tail — and confirm the document determines a
unique path for every answer set, including partial ones.

## Decisions taken

- **A node is exactly one question.** `canon-v1.md` §6.6 keys each path step by
  question, so the payload had already committed to question-level granularity;
  making pages nodes as well would have meant two structures. Pages are
  presentation and appear nowhere in the graph — page-level branching is an edge
  targeting the first node of the intended page (§3.5.2), which needs no new
  mechanism.

- **A cross-spec inconsistency was found and fixed in `canon-v1.md`.** Its
  §6.6.1 had `edge` as nullable, for "the final step where no edge was taken".
  Under totality (§3.2.4) an edge is *always* taken, including the one that
  reaches a terminal — and since a flow may have several terminals (§3.3.2), which
  terminal-targeting edge matched is real evidence. `edge` is now a non-nullable
  integer, the terminal is recoverable from the last step (§3.3.3), and one
  nullable field disappeared. Appendix A of `canon-v1.md` was regenerated and
  re-verified byte-exact: 633 bytes, down from 636. Clause count there is now 104.

- **`unknown` does not select an edge; evaluation falls through** (§5.5.2). The
  alternative — halting until the guard becomes determinable — deadlocks, because
  a guard referencing a skipped question never becomes determinable and the form
  would be permanently uncompletable. Falling through to the default says exactly
  the right thing: none of the stated conditions was established. `answered` and
  `blank` are total (§5.4) and are the author's explicit escape hatch.

- **A node never reached is absent from the path, not `skipped`.** `skipped` means
  shown and passed over. The three-way distinction absent / skipped / refused is
  the whole reason the path exists (§6.3.3).

- **Reachability analysis is graph-level, and the limit is stated in the
  specification** (§9.4). Deciding whether the guards along a route can all hold
  at once is a satisfiability problem; this language is decidable, but requiring
  a complete procedure would make conforming implementations disagree about what
  may be published. So graph reachability is an error, detected unsatisfiability
  is a warning, and §9.4.2 requires a human-readable rendering of the compiled
  graph instead — because authoring a graph without seeing it is how unreachable
  questions ship.

- **Shuffle needs one rule to be safe:** a guard may not reference a node in its
  own shuffle group (§7.5), or the path would depend on a permutation the author
  did not choose. The permutation itself needs no field — the path is already in
  presentation order, so it is recorded exactly (§7.3).

- **Loops and repeating groups are excluded** with the reason (§12.3): a repeated
  node needs an occurrence index, which changes the path format and therefore the
  byte encoding. That belongs to a version, not a patch.

## Verify — done, not asserted

A throwaway evaluator implementing §5 and §6 literally enumerated **every** answer
combination for the three Appendix A flows, including unanswered in each domain:

| Flow | Combinations | Distinct paths |
|---|---|---|
| A.1 linear | 4 | 1 |
| A.2 two-branch screener | 12 | 2 |
| A.3 converging tail, two terminals | 60 | 3 |

Every combination produced exactly one path, each traversal was run twice and
compared to confirm determinism, and the results match the Appendix A tables
row for row. Three §9.1 error conditions were then planted and all three fired:
a guarded last edge, a node with no outgoing edges, and a cycle.

The evaluator was deliberately not committed. Implementation is `M13`, and
keeping a private one invites writing the vectors to match it rather than the
specification.

## Amendment, 2026-09-07 — after an audit against a non-browser medium

Both specs were amended before the corpus was frozen; see `docs/adr/0004`.

- `canon-v1.md` gained a **`channel`** member (15 members now, 111 clauses), so a
  record states the medium it was presented through. Appendix A regenerated and
  re-verified byte-exact at 651 bytes, and `channel` sorts between `canon` and
  `device_ref` as byte order requires.
- `canon-v1.md` §9 was rewritten as §9.0–9.4 to name **two producer topologies**.
  It had assumed a client always builds the payload; for a medium hosting none of
  our code, server-side production is the only possibility.
- `flow-v1.md` gained §10.4–10.5 (101 clauses now): a medium presenting one node
  at a time is the *simplest* case, not a special one, and nothing requires the
  presenting medium to run our code.

Recorded here rather than only in the ADR because these are amendments to
documents this milestone declared done, and a milestone that quietly changes its
own deliverable afterwards is how a tracker starts lying.
