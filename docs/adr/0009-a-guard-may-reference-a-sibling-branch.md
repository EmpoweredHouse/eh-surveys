# 0009 — A guard may reference a node on a sibling branch

Date: 2026-09-08 · Status: accepted · Concerns `M13`

## The clause, and the two ways to read it

`spec/flow-v1.md` §4.2.2:

> A guard on an edge out of node *N* **MUST NOT** reference a node that is
> unreachable at or before *N*. Forward references are invalid (§9.1): a guard
> that consults an answer not yet given can never be anything but `unknown`.

"Unreachable at or before *N*" has two readings, and they agree everywhere
except one case — a reference to a node that lies on **some** routes to *N* and
not on others. Call it a sibling-branch reference.

**The reachability reading.** The reference is valid if it is *N* itself
(§4.2.3) or a node from which *N* can be reached. A sibling-branch reference is
valid, and is `unknown` on the routes that did not pass through it.

**The dominance reading.** The reference is valid only if it lies on *every*
route from the entry to *N*. A sibling-branch reference is a publish error.

The specification is frozen, so this is a reading, not an amendment. Both
readings satisfy all 30 flow vectors: the corpus's one forward-reference vector
puts the referenced node strictly *after* the referring one, which both
readings reject.

## The reading taken, and why

The reachability reading.

**§9.1 states the error's own reason, and it does not hold for a sibling
branch.** The table's entry is "a guard referencing a node not reachable at or
before its own edge (§4.2.2) | it can only ever be `unknown`". A true forward
reference can never be determinable, whatever the respondent does. A
sibling-branch reference is determinable on every route that passes through the
referenced node — which is why the author wrote it. Making it an error would
reject a guard on grounds that are false about it.

**The dominance reading rejects the commonest branching form there is.** Ask a
question on one branch, converge, and consult the answer later. §3.4.2 blesses
convergence explicitly — "many branches may target one node, and a shared tail
after a branch is the ordinary shape of a real form" — and Appendix A.3 is
built out of exactly that shape. A rule that made the natural guard on that
tail unpublishable would put the document in tension with its own worked
example.

**§5.5.3 already describes what should happen instead.** An `unknown` guard
falls through to the default edge, and the clause says that expresses precisely
the right thing: *none of the stated conditions was established.* A branch that
was not taken is a condition that was not established. The specification has an
answer for this case; it does not need it prohibited.

## What it costs, honestly

§5.5.4 says:

> Because §4.2.2 forbids forward references, a guard is `unknown` at selection
> time only when it references a question that was reached but left
> unanswered — skipped or refused.

Under the reachability reading that sentence is **incomplete**: there is a
second cause, a question that was never presented at all. Under the dominance
reading it would be exactly true.

That is the whole cost, and it is a cost to a summary sentence rather than to a
normative rule. §5.5.4's own conclusion — that this is a legitimate situation,
that an author should handle it explicitly with the total operators of §5.4, and
that publish-time analysis should warn where it is possible — applies verbatim
to the second cause. Nothing about the evaluation of such a guard changes: it
is `unknown`, it does not select, and the traversal continues.

The alternative was worse in kind. Accepting the dominance reading would have
made the specification's summary sentence true at the price of making real forms
unpublishable, and the reader who noticed would have concluded that the tool was
wrong rather than that the sentence was loose.

## Consequences

- `EhSurveys.Flow.Graph` rejects a reference that is neither *N* nor a node
  from which *N* is reachable, and its moduledoc carries this reading and its
  justification where somebody arguing with it will find it.
- `M14`'s §9.2 warning for "a guard that can be `unknown` at selection time"
  covers **both** causes: a referenced node that may be skipped or refused, and
  one that may not have been presented. That requirement is written into
  `docs/milestones/M14-publish-analyzer.md` rather than left to be remembered.
- If a future version wants the stricter rule, it is `flow-v2` with its own
  vectors, and the sibling-branch case gets a vector of its own so that the two
  versions cannot be confused.
- Neither `spec/` nor `docs/design.md` changes. `flow-v1` is frozen and this
  contradicts nothing in the design reference, which does not discuss guard
  references at all.
