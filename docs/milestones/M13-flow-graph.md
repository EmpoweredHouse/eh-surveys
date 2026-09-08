# M13 — GATE: Flow graph, Expr, three-valued evaluator

Phase: 2 · Estimate: 4d · Status: done · Depends on: M12

## Goal

**The second gate milestone, and the last one on the corpus.** The graph, the
guard language and the evaluator satisfy every frozen `flow-v1` vector, so that
both halves of `spec/vectors` are green and red goes back to meaning what it
says.

Everything that sequences a fill depends on this holding: the path is what the
record is *about*, and two implementations that disagree about a route produce
two different records from the same answers.

## Read first

`spec/flow-v1.md` **in full** — this milestone implements it. `spec/canon-v1.md`
§6.4.2 (what survives pruning) and §6.6 (how the path reaches the record).
`docs/design.md` §2.2 for `flow_edges` and `flow_edge_deps`, and §2.4 for why a
guard is one of the five places `jsonb` is permitted.

## Scope

In: `EhSurveys.Flow` — `compile/1` and `traverse/3` — over `Flow.Graph`,
`Flow.Node`, `Flow.Edge`, `Flow.Expr` (grammar, references, literal types,
three-valued evaluation), and `Flow.Traversal`/`Flow.Step` as the result. The
§9.1 errors the corpus asserts. The conformance runner, `test_helper.exs`,
`scripts/conformance.sh` and the CI job all flip to two green halves.

Out: the §9.2 warnings, the §9.3 report, the §9.4 unsatisfiability detection,
the human-readable rendering and the wiring into `publish/2` — all `M14`.
Shuffle groups, §7 — `M15`. Driving a fill from the graph — `Runner`, `M19`.
Storing edges — `M16`. The surface syntaxes of §8, which §8.1 makes optional.

## Definition of done

- [x] **Every `flow` vector passes.** 30 of them. This is the gate.
- [x] `mix test` runs **both** halves of the corpus by default: the `:flow`
      exclusion in `test_helper.exs` is gone, `scripts/conformance.sh` asserts
      both halves green with nothing left in it that expects red, and the CI
      job's name stops advertising a red half
- [x] `unknown` is a third value and never collapses to `false` (§5.1.3):
      truth-table tests for `not`, `all` and `any` over all three values,
      including `all` of nothing and `any` of nothing
- [x] Short-circuiting only where §5.2.5 permits — a test asserts that a `false`
      arriving **after** an `unknown` still makes `all` false
- [x] `answered` and `blank` never return `unknown` (§5.4.1), asserted for a
      node that was never reached, one that was skipped and one that was refused
- [x] Edge selection is first-match-wins, and an `unknown` guard does not select
      its edge but continues to the next (§3.2.3, §3.2.6, §5.5.2)
- [x] A guard is evaluated against **answers as recorded**, not against the
      draft: a node whose outcome is not `answered` is unanswered for every
      guard (§2.2), asserted with a retained draft value present for a skipped
      node
- [x] Every §9.1 error the corpus asserts is refused at `compile/1`, each with
      its own test and each naming the node and the edge ordinal it is about:
      a cycle, an unreachable node, a guarded last edge, a node with no
      outgoing edges, a reference that is not a node, a forward reference, an
      incompatible literal type, a literal that is not a declared option, an
      empty membership list, an operator outside the grammar
- [x] The outcome rules are enforced at traversal, where the outcome is:
      a `blocking` node refuses `skipped` and `refused` (§6.2.3), and a
      `statement` carries only `presented` (§6.2.2)
- [x] The path holds only nodes that were presented, in presentation order, and
      a node never reached has **no entry at all** (§6.3.1–§6.3.2) — the vector
      that distinguishes absent from skipped is the one that proves it
- [x] `traverse/3` returns the answer set pruned to §6.4.2, and a draft answer
      on a branch not taken does not survive
- [x] §5.3.4 is honoured rather than softened: the case that cannot arise
      **raises**, the raise is documented on every function that can reach it,
      and a test provokes it. It is the one exception to this library's
      error-tuple contract and the documentation says why
- [x] `Expr.references/1` returns the keys a guard depends on, because that is
      what `flow_edge_deps` is built from in `M16` — a guard stays the tagged
      list of §4.1.1 and nothing else becomes structure
- [x] Zero runtime dependencies still: `./scripts/core-only.sh` passes

## If the corpus cannot be satisfied

**The specification is wrong and phase 0 is reopened** — the rule is `M11`'s and
has not changed. Do not adjust a vector to match the implementation. Raise an
ADR, correct `flow-v1` as a new version if it is already published, and
regenerate. A vector is never edited.

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates
    ./scripts/conformance.sh
    python3 scripts/vector-coverage.py --check

## Decisions taken

- **The gate held, and this time the corpus was not enough.** All 30 flow
  vectors passed on the first complete run — and three real defects were still
  in the code, each found by a unit test the corpus does not contain:

  | Defect | What the corpus could not see |
  |---|---|
  | `all` of `{true, unknown}` answered **`false`** | no vector produces an `all` that is `unknown`; the two that exercise `all` land on `true` and on `false` |
  | a `null` literal passed §4.3.1 unchecked | `Enum.find/2` answers `nil` both for "nothing is wrong" and for "the wrong literal is `null`", and §4.1.1 makes `null` a literal. No vector puts a `null` in a guard |
  | a `statement` recorded as `presented` was **rejected** | clause ordering: the "only a statement is presented" clause caught statements too. The one statement vector expects an error, so it passed for the wrong reason |

  The first is `flow-v1` §5.1.3 exactly — the collapse the document calls the
  single most common way an implementation of it would be wrong — and it
  survived a green corpus. Worth stating plainly, because `M11` closed with the
  corpus catching the implementation and it would be easy to read that as the
  corpus being sufficient: **83 vectors are a floor, not a suite.** The
  truth-table tests that found this exist because §5.2's tables were written
  out as tests rather than assumed to be covered by the vectors citing them.

- **§4.2.2 has two readings and the choice is `docs/adr/0009`.** A guard may
  reference a node on a *sibling branch* — one reached on some routes to this
  node and not on others — because §9.1's stated reason for the error, "it can
  only ever be `unknown`", is false about such a reference. The alternative
  reading would reject the commonest branching form there is, which §3.4.2
  blesses by name. The cost is that §5.5.4's summary of when `unknown` arises
  gains a second cause, and `M14`'s work order now requires its §9.2 warning to
  cover both.

- **§5.3.4 raises, and that is the one exception rather than a slip.** Every
  other refusal in this milestone is `{:error, errors}`. The clause is
  explicit — an implementation encountering an undefined comparison **MUST**
  raise and **MUST NOT** return `unknown` or `false` — and the condition is not
  caller data being wrong but a broken invariant: a compiled graph rejects
  every such guard whose question declares a type, so reaching it means the
  graph was compiled without one. `EhSurveys.Flow.Error` carries the reasoning,
  the raise is documented on `traverse/3` and on `Expr.evaluate/2`, and both are
  tested. This project's recurring defect is an *undocumented* exception out of
  a function promising an error tuple; a documented, tested, specification-
  mandated one is a different thing, and saying so here is what keeps the two
  apart.

- **A node knows three things about its question, and the type is a name.**
  `EhSurveys.Flow.Node` carries the field-type *name*, the declared option
  values and the gate — not the question and not the field-type struct. The
  corpus forced it: `err-empty-membership` declares a `select_one` with no
  options, which no `EhSurveys.FieldType.SelectOne` can be built from, so a
  runner constructing structs would have failed before compiling and asserted
  the vector's error for the wrong reason. The shape turns out to be the right
  one anyway — it is what `questions.type` and `question_options` hold, and it
  keeps `Flow` independent of the protocol.

- **An untyped node is a real state, not a default.** §4.3.1 says compatibility
  is decidable *from the definition*; a node whose type nothing has stated makes
  it undecidable, so the table is not consulted and the guard is checked for
  grammar and references only. That is honest rather than lenient, and it is
  bounded: `M14` makes an unstated type an error at publish, which is where a
  definition stops being a work in progress. A type the table has **no row**
  for — one a host registered — is refused outright, the fail-closed direction,
  and `M15` closes that by moving the question onto the field type.

- **The guard sees the answers as recorded, and that same map is the record.**
  §2.2: a question presented and then skipped or refused is unanswered, whatever
  the draft retained for it — and §6.4.1 explicitly encourages a draft to retain
  it. Traversal therefore builds one map as it walks, adding a key only when the
  node's outcome is `:answered`, and evaluates every guard against it. Pruning
  is then not a second pass that could disagree with the first: the pruned
  answer set *is* the map the guards saw, minus the types that solicit no value.

- **Selection is total by construction rather than by a defensive branch.**
  `Enum.split(edges, -1)` separates the mandatory unguarded last edge (§3.2.4)
  from the rest, so "no edge matched" has no code path to be wrong in. The
  alternative — find, and raise if nothing is found — would have added a line
  no test can reach, and an unreachable line in a traversal is a line nobody
  will ever have checked.

- **`Loader.solicits_value?/1` is a name-keyed answer with a test holding it to
  the protocol.** Pruning needs to know whether a type contributes a value
  before anything has been loaded into a struct, and `Flow` works in names. Two
  answers to one question drift, so a test asserts they agree for all fifteen
  built-in types. That is cheaper than the abstraction that would have made
  drift impossible, and it fails loudly when a sixteenth type is added.

- **The conformance runner's translation is written out, and it decides
  nothing.** The vector shape and the library's structs are different, so
  something converts; all of it is in `flow_test.exs`, and a vector that
  declares no type produces a node with no type rather than a plausible
  default. The runner also asserts the *shape* of a refusal — a non-empty error
  list rather than an exception — which the corpus deliberately does not
  constrain, because a raise out of a function contracted to return an error
  list is this project's most-repeated defect and the corpus cannot see it.
  Writing the runner surfaced one more thing worth keeping:
  `String.to_existing_atom/1` on a vector's `"blocking"` depends on whether
  `EhSurveys.Gate` happens to be loaded, which is a property of the run rather
  than of the corpus. Both vocabularies are now compile-time reads from the
  modules that own them.

- **The red-for-the-right-reason scaffolding is gone with the thing it
  described.** `conformance.sh` asserted that the flow half was red *and* that
  its failure named the unimplemented function; there is nothing left for that
  to protect. Each half is now asserted green separately, which is stronger than
  one run of the whole suite for the reason the old script gave: `mix test
  --only` exits non-zero when it selects nothing, so a half that quietly stopped
  being executed fails the gate instead of passing vacuously. The per-half
  vector counts are asserted too, as minimums, because `M15` may add vectors and
  nothing may ever remove one.

- **A traversal's path completes a draft with no conversion.** An
  `EhSurveys.Flow.Step` is a `EhSurveys.Submission.step/0`, so `complete/2`
  takes `traversal.path` as it stands. A test asserts it end to end rather than
  leaving the two milestones to be joined by whoever writes `M19`, because a
  path that has to be reshaped on the way into the record is a path two pieces
  of code disagree about.

- **The review before the commit found six defects, and four are the same shape
  as every previous milestone's: an input nobody validated.** All six are fixed,
  each with a regression test:

  | Fixed | Was |
  |---|---|
  | a node given as a bare edge list is an error | `Map.new/1` **raised** `ArgumentError` — and the shape that triggers it is the *input* of `Graph.nodes/2` rather than its output, which is one forgotten call away |
  | an edge that is not a map or keyword list is an error | the same raise, one level down |
  | `Expr.check/2` on a declaration with no `:type` | raised `CaseClauseError` out of a function documented `:ok | {:error, error}`; the type is optional, so omitting the key rather than nulling it is the natural mistake |
  | edges that are not a list say so | reported "has no outgoing edges, so it is not total", sending an author to add an edge to a node that already had one written in the wrong shape |
  | an outcome error is keyed `:outcomes` | keyed `:answers`, so a host rendering errors beside their inputs — the only reason this library uses the changeset shape — would have shown it against the wrong one. A test asserted the wrong behaviour and was rewritten |
  | the gate refusal names the gate it read | asserted "is blocking" from a general predicate, so it would have lied the day `EhSurveys.Gate` refused any other pair |
