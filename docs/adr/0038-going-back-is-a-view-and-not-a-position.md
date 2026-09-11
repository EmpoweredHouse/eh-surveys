# 0038 — Going back is a view, and the draft does not move

Date: 2026-09-11 · Status: accepted · Records the read `M41` adds and the
position setter it rejects · Concerns `M41`, and `M37` for where it was found

## Context

`spec/flow-v1.md` §6.4.1 is a `MAY` with a stated purpose:

> A draft **MAY** retain answers to nodes that are not on the final path, so
> that a respondent who changes a gating answer and returns does not lose work.

*and returns.* The retention is there for a respondent who goes back, and
nothing in this library could take them there. `EhSurveys.Fill.descriptor/2`
answers for the position the draft is at; `EhSurveys.Runner` exposed ten
operations and not one of them built a descriptor anywhere but where the fill
had got to. A screen could draw the current page and no other, so a Back button
could not be written against this API at all.

The writing half was already correct and already tested by accident:
`answer/4` accepts a key that is on the path and the graph reroutes from it,
because there is no cursor (`docs/design.md` §4). Only the **read** was
missing — which page to draw.

**Why nothing caught it.** Every test drives a fill forwards, so no test ever
asks for a page it has already left. Only a screen with a Back button asks, and
until `examples/studio` there was no screen with more than one question on it.
`docs/adr/0032`'s closing paragraph, a fifth time.

## The decision

**Going back is a view. Nothing moves.**

`EhSurveys.Flow.page_at/3` recomputes `page` and `section` for a node already
on the path and returns the position it was given otherwise unchanged — same
`steps`, same `answers`, same everything a record is built from.
`EhSurveys.Runner.page_at/2` describes a draft from it and
`EhSurveys.Fill.page_at/3` is the same read against a stored one. The draft is
byte-identical before and after: no position is written, because there is no
position stored to write.

It asks `{:continue_draft, id}`. Looking at a page you have passed is
continuing a fill, on `descriptor/2`'s own argument — *a host that will not let
this actor continue will not let it look either* — so `EhSurveys.Access` still
has ten actions and the set is still closed.

## The alternative, and what it would have cost

The obvious implementation is a position setter — `Fill.rewind/3`, the draft's
position written back to an earlier node, the screen drawing "the current page"
as it always did. One field, no new read, and every existing caller unchanged.
It is wrong in a way that surfaces as a **bad record** rather than as a bug.

A draft that has moved backwards has a path that no longer describes what
happened, and there are only two things to do with the steps after the new
position:

- **Drop them.** Then §6.4.1's retained answers go with them — the loss of work
  the `MAY` exists to prevent, caused by the feature written to serve it.
- **Keep them.** Then the draft claims a position it has answers beyond, and
  `EhSurveys.Fill.complete/2` prunes to the path (§6.4.2). A half-rewound draft
  completes into a record missing answers the respondent gave and never took
  back — §6.4.3's "misstates the record", reached by storage rather than by
  analysis.

The cost of the view is that a host has to name the node it wants to see and
hold on to what it is showing; the setter would have let it forget. That is a
host holding one string against a record that can be quietly wrong, and it is
not a close call. It is written down because the next person to want Back will
reach for the setter first.

## A function of its own, not an option on `descriptor/2`

`M41` left this open too: `descriptor(id, at: key, …)` keeps one entry point
for "draw me a page", and a separate function makes the two reads impossible to
confuse.

**A function of its own**, because the two reads do not have the same contract.
`descriptor/2` cannot fail on which page it is asked for — there is only one —
while this one refuses a node that is not on the path. As an option, the errors
a caller must handle would depend on which options were passed, and a `case`
over the result would be correct or incorrect depending on a keyword list
several lines up. The route follows the same reasoning:
`GET /fills/:id/pages/:question` names the page in the path, where a query
parameter would change what `GET /fills/:id` means and when it can answer
`422`.

## What is refused, and why two of them are deliberate

`key` must be one of `position.steps`. Two nodes are therefore refused that a
reader might expect to be allowed:

- **The node being asked now.** It has no step yet, and `descriptor/2` already
  answers that page. Allowing it would make two functions answer one question.
- **A node a reroute has abandoned.** Its answer is still in the draft (§6.4.1)
  and `complete/2` will prune it (§6.4.2) — but it is not on this route, so
  there is no prefix of the current path to compute its page from. There is no
  honest answer, and inventing one would draw the respondent a page that is no
  longer part of their form. Answer the gating question back the way it was and
  the page is drawable again with the retained value still on it, which is
  §6.4.1 working rather than a gap.

## Consequences

The frontend contract in `docs/design.md` §4 gains a sentence: the descriptor
is built for a position, and a position can now be an earlier page as well as
the current one.

`spec/` is untouched. The path recorded, the payload and the pruning are what
they were, the corpus is green with no vector edited, and the schema version
does not move. A milestone that had needed a vector edited would have been a
milestone that changed what a record says.

Nothing here is about corrections. Changing an answer in a **sealed** record is
`EhSurveys.Delta` and `correct/3` and supersedes one record with another; this
is a draft that has not been sealed yet, where changing an answer is just an
answer.
