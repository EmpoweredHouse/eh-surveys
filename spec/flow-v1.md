# flow-v1 — branching semantics and path recording

**Status: draft. Frozen on publication.**
Once published this document is never edited. A change is a new version
(`flow-v2`) with its own vector set. A record names the version it was produced
under, and that version's semantics apply to it forever. See §11.

Every clause is numbered so that a conformance vector can cite the clause it
exercises. Clause numbers are stable.

The key words **MUST**, **MUST NOT**, **SHOULD** and **MAY** are to be
interpreted as in RFC 2119.

This document is a companion to `canon-v1.md` and applies at **every** assurance
level, including forms whose bytes are never hashed. That is why it is separate:
branching is survey behaviour, not evidentiary machinery.

---

## 1. Purpose and scope

**1.1** This document defines how a form's questions are sequenced from the
answers given: the graph, the guard language, how guards are evaluated, and what
is recorded about the route taken.

**1.2** It defines the recorded route — the **path** — precisely enough that two
independent implementations produce the same path for the same answers, and that
a reader holding only the path and the definition can reconstruct what was
presented and in what order.

**1.3** Determinism is a requirement, not a quality goal. The same answers
**MUST** produce the same path in every implementation and at every point in
the future.

**1.4** Out of scope: the byte encoding of the path, which is `canon-v1.md` §6.6;
how many nodes a renderer displays at once, which is §10; storage; validation
rules that are not part of sequencing.

---

## 2. Terminology

**2.1** A **key** is a question identifier, matching `canon-v1.md` §5.1.

**2.2** An **answer set** maps keys to values. A key is *unanswered* if it is
absent from the answer set. A question that was presented and skipped or refused
is unanswered: those outcomes are recorded on the path (§6.2), not in the answer
set.

**2.3** A **definition version** is an immutable published form. All graph
structure below belongs to one definition version.

---

## 3. The graph

### 3.1 Nodes

**3.1.1** A node is **exactly one question**. There is no other kind of node.

**3.1.2** A definition version has one **entry node**.

**3.1.3** A node is identified by its key. A key appears at most once as a node.

### 3.2 Edges

**3.2.1** A node carries an **ordered list** of outgoing edges. The order is part
of the definition and is stable.

**3.2.2** An edge carries a target and an optional guard. The target is either a
node in the same definition version or a terminal (§3.3).

**3.2.3** Edge selection is **first match wins**: edges are evaluated in order
and the first whose guard evaluates to `true` is selected. Evaluation stops
there; later edges are not evaluated.

**3.2.4** Every node **MUST** be **total**: its last edge carries no guard and is
therefore always selected if reached. A node whose last edge carries a guard is
invalid (§9.1).

**3.2.5** Totality plus ordering is what makes evaluation deterministic **without
requiring guards to be mutually exclusive.** Authors cannot be relied upon to
produce provably disjoint conditions, and a specification that required it would
be one that real definitions violate silently.

**3.2.6** A guard that evaluates to `unknown` (§5) does **not** select its edge.
Evaluation continues with the next edge. See §5.5 for why, and §9.2 for the
warning this can raise at publish time.

### 3.3 Terminals

**3.3.1** A terminal ends the traversal. It carries no question and no outgoing
edges.

**3.3.2** A definition version **MAY** have more than one terminal. A screener
that stops early on an exclusion reaches a different ending from one that runs to
completion, and that difference is part of the record.

**3.3.3** Which terminal was reached is recoverable from the last path step's key
and edge ordinal (`canon-v1.md` §6.6.1.1). No separate member records it.

### 3.4 Acyclicity

**3.4.1** The graph **MUST** be acyclic. A node **MUST NOT** be reachable from
itself.

**3.4.2** Convergence is not a cycle and is fully permitted: many branches may
target one node, and a shared tail after a branch is the ordinary shape of a real
form.

**3.4.3** This version has no representation for presenting a node twice, which
is why `canon-v1.md` §6.6.5 forbids a repeated key on the path. Loops are
deliberately excluded; see §12.3.

### 3.5 What is not in the graph

**3.5.1** Sections, pages and groups are **presentation**, not structure. They do
not appear in the graph and have no edges.

**3.5.2** Page-level branching is expressed as an edge whose target is the first
node of the intended page. "Skip this page" is an edge targeting the first node
after it. No separate mechanism exists, and none is needed.

---

## 4. Guards

### 4.1 Grammar

**4.1.1** A guard is a tagged list, serialisable without loss as JSON. This is
the complete grammar; nothing outside it is a guard.

```
guard        := comparison | membership | containment | presence | connective

comparison   := [ op2, ref, literal ]
                op2 ∈ { "eq", "ne", "lt", "lte", "gt", "gte" }

membership   := [ opset, ref, [ literal, ... ] ]
                opset ∈ { "in", "not_in" }

containment  := [ "contains", ref, literal ]

presence     := [ oppres, ref ]
                oppres ∈ { "answered", "blank" }

connective   := [ "all", [ guard, ... ] ]
              | [ "any", [ guard, ... ] ]
              | [ "not", guard ]

ref          := key
literal      := null | true | false | integer | decimal | string
```

**4.1.2** There are no other operators. There is no user-defined operator, and a
guard **MUST NOT** contain a reference to host code — a definition is data, and
must remain evaluable by a second implementation and by a future reader holding
only this document.

**4.1.3** A membership list **MUST** be non-empty. An empty `all` evaluates to
`true` and an empty `any` to `false` (§5.2.4), but an empty membership list is an
authoring error rather than a meaningful condition.

### 4.2 References

**4.2.1** A `ref` **MUST** be the key of a node in the same definition version.

**4.2.2** A guard on an edge out of node *N* **MUST NOT** reference a node that
is unreachable at or before *N*. Forward references are invalid (§9.1): a guard
that consults an answer not yet given can never be anything but `unknown`.

**4.2.3** A guard **MAY** reference *N* itself. This is the ordinary case — the
answer just given decides where to go next.

### 4.3 Literals and type compatibility

**4.3.1** A literal's type **MUST** be compatible with the referenced question's
type. Compatibility is decidable from the definition, so an incompatible guard is
rejected at publish (§9.1) and cannot arise during evaluation.

| Question type | `eq` `ne` | `lt` `lte` `gt` `gte` | `in` `not_in` | `contains` |
|---|---|---|---|---|
| `boolean`, `consent` | boolean | — | — | — |
| `text`, `long_text` | string | — | string | — |
| `number` | integer, decimal | integer, decimal | integer, decimal | — |
| `scale` | integer | integer | integer | — |
| `date` | string | string | string | — |
| `time` | string | string | string | — |
| `select_one` | string | — | string | — |
| `select_many` | — | — | — | string |
| `ranking` | — | — | — | string |
| `grid` | — | — | — | string |
| `attachment` | — | — | — | — |
| `signature`, `statement` | — | — | — | — |

**4.3.2** For `select_one`, `in` and `not_in`, and `contains`, a string literal
**MUST** be one of the referenced question's declared option values.

**4.3.3** Ordering comparisons on `date` and `time` are lexicographic over their
canonical text forms (`canon-v1.md` §6.4), which for those formats coincides with
chronological order.

**4.3.4** Ordering comparisons on `number` compare the values, not their text.

**4.3.5** A cell in the table marked `—` means the operator **MUST NOT** be used
with that question type.

### 4.4 No arithmetic

**4.4.1** There is no arithmetic in a guard. No addition, no comparison of one
answer against another, no computed threshold.

**4.4.2** This is a deliberate exclusion, not an omission. Arithmetic over
answers would pull number formatting into the decision path, and divergence in
number formatting between implementations is the precise failure mode that
`canon-v1.md` §3.3 exists to prevent. A guard that decided a branch differently
in two implementations would produce two different paths, and therefore two
different records, from the same answers.

**4.4.3** If computed guards are ever required, they belong to a later version,
restricted to integers and fixed-point decimals, and never to binary floating
point.

---

## 5. Evaluation

### 5.1 Three values

**5.1.1** A guard evaluates to `true`, `false`, or `unknown`.

**5.1.2** `unknown` means **not yet determinable**, and arises when a guard
depends on an answer that has not been given.

**5.1.3** An implementation **MUST NOT** collapse `unknown` to `false`. Doing so
makes a form silently advance past a question whose condition has merely not
been reached yet, and the defect surfaces as missing data rather than as an
error. This is the single most common way an implementation of this document
would be wrong.

### 5.2 Truth tables

**5.2.1** `not`:

| operand | result |
|---|---|
| `true` | `false` |
| `false` | `true` |
| `unknown` | `unknown` |

**5.2.2** `all` — `false` if any operand is `false`; otherwise `unknown` if any
operand is `unknown`; otherwise `true`.

| | contains `false` | no `false`, contains `unknown` | all `true` |
|---|---|---|---|
| result | `false` | `unknown` | `true` |

**5.2.3** `any` — `true` if any operand is `true`; otherwise `unknown` if any
operand is `unknown`; otherwise `false`.

| | contains `true` | no `true`, contains `unknown` | all `false` |
|---|---|---|---|
| result | `true` | `unknown` | `false` |

**5.2.4** `all` of an empty list is `true`. `any` of an empty list is `false`.

**5.2.5** `all` and `any` **MAY** short-circuit only where doing so cannot change
the result: `all` may stop at the first `false`, and `any` at the first `true`.
Stopping at the first `unknown` is **NOT** permitted, because a later `false`
would change an `all` from `unknown` to `false`.

### 5.3 Comparisons and membership

**5.3.1** If the referenced key is unanswered, a `comparison`, `membership` or
`containment` guard evaluates to `unknown`.

**5.3.2** Otherwise it evaluates to `true` or `false` by comparing the answer with
the literal under §4.3.

**5.3.3** `contains` is `true` when the referenced multi-valued answer includes
the literal.

**5.3.4** A type incompatibility cannot arise at evaluation time because it is
rejected at publish (§4.3.1). An implementation that encounters one anyway
**MUST** raise an error and **MUST NOT** return `unknown` or `false`, because
either would silently produce a path.

### 5.4 Presence operators are total

**5.4.1** `answered` and `blank` **never** evaluate to `unknown`.

**5.4.2** `answered(k)` is `true` if `k` is answered and `false` otherwise.
`blank(k)` is its exact negation.

**5.4.3** These two operators are the means by which an author writes a guard
that is total by construction — for example distinguishing "declined" from
"not yet reached" without relying on the traversal order.

### 5.5 Edge selection

**5.5.1** To leave a node, evaluate its edges' guards in order and select the
first that evaluates to `true`. A guard-less edge evaluates to `true`.

**5.5.2** A guard evaluating to `unknown` does not select its edge; evaluation
continues with the next edge.

**5.5.3** This rule is chosen over halting the traversal because it is total and
cannot deadlock. A guard referencing a question that was skipped will never
become determinable, and a specification that halted there would leave such a
form permanently uncompletable. Falling through to the default edge expresses
exactly the right thing: *none of the stated conditions was established.*

**5.5.4** Because §4.2.2 forbids forward references, a guard is `unknown` at
selection time only when it references a question that was reached but left
unanswered — skipped or refused. That is a legitimate situation and an author
should handle it explicitly with §5.4; the publish-time analysis warns where it
is possible (§9.2).

---

## 6. Traversal and the path

### 6.1 The algorithm

**6.1.1** Traversal is:

```
current := entry node
repeat
    present(current)
    await an outcome for current            (§6.2)
    e := select_edge(current)               (§5.5)
    append { question: key(current), outcome: o, edge: ordinal(e) } to path
    if target(e) is a terminal then stop
    current := target(e)
```

**6.1.2** The outcome is determined **before** the outgoing edges are evaluated.
A node's own answer is therefore available to its own outgoing guards, which is
what makes §4.2.3 useful.

**6.1.3** The path is ordered by presentation. Its order is the order the nodes
were shown.

### 6.2 Outcomes

**6.2.1** The four outcomes are those of `canon-v1.md` §6.6.0: `answered`,
`skipped`, `refused`, `presented`. They are exhaustive and mutually exclusive.

**6.2.2** `presented` is the only permitted outcome for a `statement`, and a
`statement` may carry no other.

**6.2.3** A node whose gate is `blocking` (`canon-v1.md` §6.5) **MUST NOT**
receive `skipped` or `refused`. A blocking node is one the fill cannot advance
past unanswered, and recording it as skipped would contradict that.

### 6.3 Unreached nodes are absent

**6.3.1** The path contains **only** nodes that were presented.

**6.3.2** A node never reached has **no path entry at all**. Absence from the
path means never shown, and is distinct from a `skipped` entry, which means shown
and passed over.

**6.3.3** That three-way distinction — absent, `skipped`, `refused` — is the
reason the path is recorded. Collapsing any two of them destroys the information
the record exists to hold.

### 6.4 Pruning at completion

**6.4.1** A draft **MAY** retain answers to nodes that are not on the final path,
so that a respondent who changes a gating answer and returns does not lose work.

**6.4.2** On completion, the answer set **MUST** be pruned to exactly the keys
permitted by `canon-v1.md` §6.4.2 — those on the path with outcome `answered`
whose type solicits a value.

**6.4.3** Pruning is not an optimisation. Retaining an answer to a question the
respondent was not shown at completion misstates the record: for analysis it
inflates a denominator, and in a dispute it asserts that something was asked when
it was not.

---

## 7. Shuffle groups

**7.1** A definition **MAY** declare a **shuffle group**: a set of nodes that
form an unguarded linear chain, whose traversal order is permuted.

**7.2** The permutation is chosen per fill, by the implementation, and is **not**
part of the definition.

**7.3** The permutation is recorded implicitly and completely by the path, whose
order is presentation order (§6.1.3). No separate member records it.

**7.4** Recording it is not optional. An unrecorded randomised order is not
analysable: no later reader could establish whether an ordering effect exists.

**7.5** A guard **MUST NOT** reference a node in the same shuffle group as the
guard's own edge. Such a guard would make the path depend on the permutation in a
way the author did not choose, and it is rejected at publish (§9.1).

**7.6** Option order within a question is a separate matter and is recorded by
`canon-v1.md` §6.5.3.

---

## 8. Two authoring syntaxes, one graph

**8.1** An implementation **MAY** accept more than one surface syntax for
authoring. Every syntax **MUST** compile to the graph of §3, and the evaluator,
the analyser and the path **MUST** see only that graph.

**8.2** There is therefore exactly one evaluator. Two runtime models with two sets
of edge cases is the failure this clause exists to prevent.

**8.3** **Edge style** declares targets per answer, and compiles directly:

    node "contact_preference", options phone | email | none
      on "phone" → "phone_number"
      on "email" → "email_address"
      default    → "confirmation"

compiles to three ordered edges on `contact_preference`, the third unguarded.

**8.4** **Predicate style** declares a visibility condition on a question inside
an otherwise linear sequence:

    ... → "has_allergies" → "allergy_details" (visible when has_allergies = true)
        → "medications" → ...

compiles to a **conditional bypass**: the node *preceding* the conditional one
gains two ordered edges — the first guarded by the condition and targeting the
conditional node, the second unguarded and targeting the node *after* it — while
the conditional node's own outgoing edge targets that same following node.

    has_allergies:     [ { guard: [eq, has_allergies, true], → allergy_details },
                         { → medications } ]
    allergy_details:   [ { → medications } ]

**8.5** The compilation in **8.4** generalises to a run of consecutive
conditional nodes sharing one condition, and to nested conditions, by applying it
outward-in. An implementation **MUST** produce a graph whose paths are those the
predicate reading implies, and the conformance vectors are the arbiter.

---

## 9. Publish-time analysis

**9.1** These are **errors**. A definition version **MUST NOT** be publishable
while any holds.

| Check | Why |
|---|---|
| a cycle in the edges (§3.4.1) | this version cannot represent a node presented twice |
| a node not reachable from the entry by graph edges | it can never be presented; the author intended something else |
| a node whose last edge carries a guard (§3.2.4) | the node is not total and evaluation could fall off the end |
| a node with no outgoing edges, other than a terminal | the same defect |
| a guard referencing a key that is not a node (§4.2.1) | unresolvable |
| a guard referencing a node not reachable at or before its own edge (§4.2.2) | it can only ever be `unknown` |
| a guard whose literal type is incompatible with the question type (§4.3.1) | undefined comparison |
| a literal that is not a declared option value (§4.3.2) | a condition that can never hold |
| an empty membership list (§4.1.3) | not a meaningful condition |
| a guard referencing a node in the same shuffle group (§7.5) | the path would depend on the permutation |
| a `statement` with any outcome other than `presented` in a vector | contradicts §6.2.2 |

**9.2** These are **warnings**. They are reported and do not prevent publication,
because each describes something an author may legitimately intend.

| Check | Why it is only a warning |
|---|---|
| a guard that can be `unknown` at selection time, because a referenced node may be skipped or refused on some path reaching it (§5.5.4) | the fall-through to default may be exactly what the author wants; §5.4 is the explicit alternative |
| a `blocking` node on a branch that can be bypassed | bypassing a blocking question may be intended for a branch where it does not apply |
| a path that can reach a terminal with a `required` node unanswered | a `required` node that was skipped is a policy question, not a structural defect |
| a node reachable only when a guard's condition is unsatisfiable, where unsatisfiability was detected | see §9.4 — detection is incomplete, so this cannot be an error |
| a shuffle group of fewer than two nodes | harmless, and almost certainly a mistake |

**9.3** These are **reported**, without severity: node count, edge count, number
of terminals, longest path length, and an upper bound on the number of distinct
paths.

**9.4** **The soundness limit, stated honestly.** Reachability in **9.1** is
*graph* reachability: it ignores whether the guards along a route can all hold at
once. Deciding that in general is a satisfiability problem, and although this
guard language is decidable — finite option sets, no arithmetic — a complete
decision procedure is not required by this document and **MUST NOT** be assumed
by an author.

**9.4.1** An implementation **MAY** detect some unsatisfiable routes and
**MUST** report them as warnings (§9.2), never as errors. Declaring an
incompletely-decidable property an error would make conforming implementations
disagree about whether a definition may be published.

**9.4.2** An implementation **MUST** provide a rendering of the graph, in a
format a human can read, so that an author can inspect what was compiled.
Authoring a graph without seeing it is how unreachable questions ship.

---

## 10. The presentation boundary

**10.1** This document determines the **sequence of nodes**. It does not
determine how many of them a renderer displays at one time.

**10.2** A renderer **MAY** display one node at a time, or a whole page of nodes
whose presentation grouping matches, or the entire form. This choice does not
change the path: the path records the nodes presented, in order, whatever the
screen showed.

**10.3** Where a renderer displays several nodes at once, it **MUST** still
obtain an outcome for each and **MUST** record them in traversal order, not in
screen order.

**10.4** A medium able to present only **one** node at a time — a chat
application, a messaging gateway, a voice line — is fully supported and requires
nothing of this document beyond what is already written. That is a consequence of
§3.1.1: because a node is exactly one question, a strictly sequential medium is
the *simplest* case rather than a special one, and a page-oriented screen is the
elaboration.

**10.5** Nothing in this document requires the presenting medium to run code
supplied by the implementation. Where it cannot — a third party's client — the
sequence is driven server-side and the path is recorded there, unchanged.
See `canon-v1.md` §9.0.2.

---

## 11. Change policy

**11.1** This document is frozen on publication and is never edited afterwards.

**11.2** A change is a new version — `flow-v2` — with its own vector set.

**11.3** An implementation **MUST** retain every published version for as long as
any record produced under it exists, and **MUST** apply the version named by the
record's own `flow` member (`canon-v1.md` §6.3).

**11.4** A conformance vector is never edited.

---

## 12. Rejected alternatives

**12.1 Visibility predicates as the runtime model, rather than a graph.** A
per-question predicate is a pleasant way to *author* a mostly-linear form and a
poor way to *execute* one: it has no natural notion of order, so the recorded
path has to be reconstructed from a set rather than observed, and page-level
jumps have no expression at all. Predicate style survives as a surface syntax
(§8.4) that compiles to the graph.

**12.2 Two-valued evaluation.** Treating an unanswered dependency as `false` is
simpler and wrong; see §5.1.3.

**12.3 Loops and repeating groups.** Genuinely useful and deliberately excluded
from this version. They interact with path recording in ways that need their own
design — a repeated node needs an occurrence index, which changes the path
format and therefore the byte encoding — and shipping a half-considered version
of that would be worse than not having it.

**12.4 Requiring guards to be provably disjoint.** Rejected in favour of ordered
edges with a mandatory default; see §3.2.5.

**12.5 Halting traversal on an `unknown` guard.** Rejected because it can
deadlock; see §5.5.3.

**12.6 Recording the shuffle permutation as a separate member.** Unnecessary: the
path is already in presentation order, so the permutation is implied exactly
(§7.3).

---

## Appendix A — three worked flows

Informative. The conformance vectors are authoritative.

Each flow below is followed by every distinct path it can produce. These were
enumerated mechanically over all answer combinations, including partial ones, to
confirm the document determines a unique path in each case.

### A.1 Linear

    entry: name
    name  → [ → age ]
    age   → [ → done ]        (done is a terminal)

| Answers | Path |
|---|---|
| any | `name` e0 · `age` e0 |

Two nodes, one path, whatever the answers are. The outcome recorded for each node
varies with what the respondent did; the route does not.

### A.2 Two-branch screener

    entry: is_adult
    is_adult   → [ {eq is_adult false} → guardian, → consent ]
    guardian   → [ → consent ]
    consent    → [ → done ]

| `is_adult` | Path |
|---|---|
| `true` | `is_adult` e1 · `consent` e0 |
| `false` | `is_adult` e0 · `guardian` e0 · `consent` e0 |
| unanswered — skipped or refused | `is_adult` e1 · `consent` e0 |

The third row is §5.5.2 at work: the guard is `unknown`, so it does not select,
and the default edge is taken. `guardian` is absent from that path, not skipped
(§6.3.2). An author who wanted a skipped `is_adult` to route to `guardian`
instead would write `[any, [[eq, is_adult, false], [blank, is_adult]]]` — which
is total by §5.4.1.

### A.3 Converging tail with an early terminal

    entry: has_symptoms
    has_symptoms → [ {eq has_symptoms true} → severity, → declined ]
    severity     → [ {gte severity 8} → urgent, → notes ]
    urgent       → [ → notes ]
    notes        → [ → completed ]
                    (declined and completed are distinct terminals)

| `has_symptoms` | `severity` | Path |
|---|---|---|
| `false` | — | `has_symptoms` e1 → terminal `declined` |
| unanswered | — | `has_symptoms` e1 → terminal `declined` |
| `true` | `3` | `has_symptoms` e0 · `severity` e1 · `notes` e0 |
| `true` | `8` | `has_symptoms` e0 · `severity` e0 · `urgent` e0 · `notes` e0 |
| `true` | unanswered | `has_symptoms` e0 · `severity` e1 · `notes` e0 |

`notes` is the converging tail: three routes reach it and it is not a cycle
(§3.4.2). The first two rows end at a *different terminal* from the rest, and
§3.3.3 is why that is recoverable — the last step is `has_symptoms` with edge
ordinal 1, which identifies the `declined` ending.

---

## Appendix B — clause index for vectors

| Area | Clauses |
|---|---|
| Nodes | 3.1.1–3.1.3 |
| Edge ordering and totality | 3.2.1–3.2.6 |
| Terminals | 3.3.1–3.3.3 |
| Acyclicity and convergence | 3.4.1–3.4.3 |
| Presentation is not structure | 3.5.1–3.5.2 |
| Guard grammar | 4.1.1–4.1.3 |
| References | 4.2.1–4.2.3 |
| Types and literals | 4.3.1–4.3.5 |
| No arithmetic | 4.4.1–4.4.3 |
| Three values | 5.1.1–5.1.3 |
| Truth tables | 5.2.1–5.2.5 |
| Comparisons | 5.3.1–5.3.4 |
| Presence operators | 5.4.1–5.4.3 |
| Edge selection | 5.5.1–5.5.4 |
| Traversal | 6.1.1–6.1.3 |
| Outcomes | 6.2.1–6.2.3 |
| Absence from the path | 6.3.1–6.3.3 |
| Pruning | 6.4.1–6.4.3 |
| Shuffle groups | 7.1–7.6 |
| Syntax compilation | 8.1–8.5 |
| Publish analysis | 9.1–9.4.2 |
| Presentation boundary | 10.1–10.5 |
