# M02 — Write `spec/flow-v1.md`

Phase: 0 · Estimate: 2d · Status: todo · Depends on: M01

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

- [ ] The graph model is exhaustive: what a node is, what an edge carries,
      what a terminal is
- [ ] **Edges are ordered and first match wins**, and every node is total via a
      mandatory default edge — stated as a requirement, not a suggestion
- [ ] The guard AST grammar is given as a grammar: `eq ne lt lte gt gte`,
      `in not_in`, `contains`, `answered blank`, `all any not` — and nothing else
- [ ] **Arithmetic is explicitly excluded**, with the float-drift reason
- [ ] Three-valued evaluation has a truth table. An unanswered dependency is
      `unknown`, never false, and an `unknown` node is neither presented nor
      recorded as skipped
- [ ] The path record format is specified: ordered, with the edge taken and an
      outcome of answered / skipped / refused
- [ ] The pruning rule at completion is unambiguous: only on-path answers survive
- [ ] Page-level and field-level branching are both covered
- [ ] Publish-time analysis lists every check with its severity, matching §6.5
- [ ] Two authoring syntaxes are described as compiling to **one** representation,
      so no reader thinks there are two evaluators

## Verify

Write three flows by hand against the document — a linear one, a two-branch
screener, and one with a converging tail — and confirm the document determines a
unique path for every answer set, including partial ones.
