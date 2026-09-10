# 0024 — A read is scoped by the grant, and widening it is written by hand

Date: 2026-09-10 · Status: accepted · Amends `docs/design.md` §2.7 and §3
· Concerns `M35`

## Context

ADR 0015 left one thing for `M35` and named it precisely: "a grant carries a
scope and the record records it, but there is no read path to constrain yet, and
`Access` deliberately filters nothing. Cross-scope isolation is a filter on a
query, and the query arrives with the `Results` API."

The query has arrived. `EhSurveys.Store.Filters` is it, and the question it
forces is the one ADR 0015 deferred: **what does a read see when the grant that
authorised it carries no scope?**

Three answers were available, and the difference between them is not
ergonomics. It is whether a host that grants reads to an operator without
thinking about tenancy has granted a cross-tenant read.

`docs/design.md` §2.7 lists `scope` among the filters, which says a caller may
name one and says nothing about what happens when nobody does. §3 says
authorisation fails closed and `CLAUDE.md` says **never ship a permissive
default**. Those two sentences decide this, and this ADR is here because the
decision reads as inconvenient at the point of use and would otherwise be
argued back the first time somebody wants an org-wide report.

## The decision

**A grant's scope is the read's scope, and there are three cases.**

1. **A grant carrying a scope fixes it.** Every read under that grant is
   restricted to records whose scope equals it, over the whole map — the
   equality `EhSurveys.Store.Scope` already defines, compared as encoded bytes
   so that two equal maps are one scope. A `:scope` filter is then **refused**,
   including one that names the same scope: a caller cannot widen what the host
   narrowed, and a filter silently ignored is how a cross-tenant read happens
   in a codebase nobody has touched for a year.

2. **A grant carrying no scope reads the records that carry none.** `nil`
   matches `nil`, which is not a special case; what it is, is fail-closed. A
   grant that names no scope is a host saying *this actor is not scoped*, and
   that is not the same sentence as *this actor may read every scope*.

3. **`scope: :any` reads across every scope, and only an unscoped grant may
   ask.** This is the one widening in the design. It has to be typed by hand,
   it appears in the host's own diff, and a scoped grant passing it is refused.

`EhSurveys.Results.submission/2` names one record rather than a page, so it has
no filters to carry the rule; it reads `:scope` from its options and applies
the same three cases through the same function.

**A record outside the scope is `{:error, :not_found}`.** Not a refusal: "it
exists, but not for you" is the disclosure the isolation exists to prevent,
said politely. A page answers the same way by leaving the row out, which needs
no decision at all.

## Why not the convenient reading

**An unscoped grant reads everything.** This is what most libraries do and it
is a permissive default wearing the clothes of a sensible one. The failure is
specific and quiet: a host writes one `Access` adapter for filling in, where an
unscoped grant is correct because a respondent's own fill needs no tenancy;
later it adds `{:read, slug}` to the same clause for an operator dashboard; and
the dashboard shows every tenant's answers to whoever opens it. Nothing errors,
the page looks right, and the only symptom is a number that is too large.

Under the decision above, that host sees an empty page instead — which is
wrong in the direction that gets noticed and fixed, and which the two shipped
adapters make unreachable anyway by refusing `:read` outright.

**Refuse a read that names no scope at all.** Rejected: it makes the
single-tenant host — which is most of them, with no scope anywhere — write
`scope: nil` on every call to say the thing it has already said by never using
scopes.

## Two smaller corrections to §2.7, recorded here rather than in the milestone

**`{:read, slug}` is a read of a collection, and `{:read, id}` of one record.**
§2.7 says every read asks `{:read, id}`, and `EhSurveys.Access`'s own
documentation says the reference of a `:read` is "whatever the host stored the
thing under". A page, a tally and a stream are reads of a *definition's*
records and have no record to name, so they name the slug — the same way
`{:open_draft, slug}` names one while `{:continue_draft, id}` names a draft.
No eleventh action: ADR 0023 closed that set and this needs nothing from it.
The consequence a host must know is stated in `EhSurveys.Access`: a `:read`
reference is a slug for a collection and a host identifier for one record, so
an adapter that must tell them apart should not mint record ids that are also
valid slugs.

**`Results.stream/3` answers `{:ok, stream}` rather than an `Enumerable`.**
§2.7's sketch had it returning the enumerable directly, which leaves a refusal
nowhere to go: authorisation and the filters have to be settled before any row
is read, and an `Enumerable` that refuses on its first element is a refusal
nobody can pattern-match. So the refusal is a value, checked once and before
the stream exists — and the only failure left during enumeration is the
store's, which raises `EhSurveys.Results.Interrupted` carrying the cursor it
reached. That module documents why a refusal cannot be an element.

## Consequences

`docs/design.md` §2.7 gains the scope rule and the corrected signatures; §3's
action list gains a sentence about what a `:read` reference is. Neither is a
weakening: §2.7 listed `scope` as a filter and never said what an absent one
meant, and this is the sentence it was missing.

`EhSurveys.Access.Public` and `EhSurveys.Access.Invitation` need no change and
get none. They refuse `:read` by allow-list, so no shipped configuration reads
anybody's answers under any scope, and the first host to read results is a host
that wrote an adapter on purpose.

The conformance suite carries the rule as a check that runs against both
adapters, because "an unscoped grant sees the unscoped records" is a claim about
a filter and a filter only one implementation honours is not a contract.
