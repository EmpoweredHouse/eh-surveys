# M36 — Section: grouping questions into pages the graph can honour

Phase: 3 · Estimate: 3d · Status: done · Depends on: M19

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

- [x] `EhSurveys.Section` is a member of a definition: an ordered list of
      title-and-description, whose ordinal is the section's identity, and a
      question declares which of them it belongs to or none. No `jsonb`, no
      sixth location, and no member of `EhSurveys.Question` reaches the
      payload that did not reach it before.
- [x] The definition checksum is `d3` and covers the sections and each
      question's membership. Earlier `d2` values keep their tag and stay
      valid; no vector and no stored record changes, and the suite asserts
      that a definition differing only in its sections has a different
      checksum.
- [x] A section is an **unguarded linear segment**, checked when the graph is
      compiled and therefore at publish: every member but the last has exactly
      one outgoing edge, unguarded, targeting the next member, and the members
      form one chain covering the whole section. Each failure is a separate,
      named error.
- [x] A section a route can enter other than at its head is a **warning**, and
      so is one holding fewer than two questions — the reading `flow-v1` §9.2
      already gives the same shape for a shuffle group.
- [x] A `question.section` naming no declared section is an error at publish
      and a validation error at the store, so both adapters refuse it rather
      than one relying on a foreign key.
- [x] `EhSurveys.Flow.advance/3` reports the whole page: an
      `EhSurveys.Flow.Position` carries `page`, the questions being asked
      together in traversal order — `[]` at a terminal, one key for an
      unsectioned node, and the segment's remaining run for a sectioned one,
      from wherever the route entered it. `traverse/3` is unchanged and the
      path is unchanged.
- [x] `EhSurveys.Descriptor` offers every question of the page, with an action
      for each, and carries the page's section — title and description —
      because a descriptor is version-pinned presentation data. Its
      documentation says, where a reader will look for it, that this text is
      **not** in the record and that text which must be provable is a
      `statement` node.
- [x] `EhSurveys.Runner.answer/4`, `outcome/4` and `sign/4` accept any
      question of the current page, in any order, and refuse one the route has
      not reached as they did before.
- [x] Sections and `questions.section_position` are written and read by
      `EhSurveys.Store.Definition`, by the PostgreSQL adapter and by the
      in-memory one. No migration: `v01.sql` already carries both, and the
      write goes through the same path as questions so the content trigger
      accepts it.
- [x] `EhSurveys.Store.Conformance` carries the contract checks, and they pass
      on `EhSurveys.Postgres.Store` and on the in-memory store: sections
      round-trip with their membership, an unsectioned question stays
      unsectioned, and a dangling membership is a validation error.
- [x] Sections are authorable as data (`EhSurveys.Authoring.Params`) and over
      HTTP, and a definition read back over HTTP carries what a `POST` sent —
      the round trip `EhSurveys.Web.Json` promises.
- [x] `mix eh_surveys.graph` shows each node's section, so an author can see
      the grouping that was compiled (`flow-v1` §9.4.2).
- [x] **The record does not change.** A test publishes two definitions
      identical but for their sections, fills both with the same answers — one
      page at a time and one question at a time — and asserts the canonical
      bytes and the digest are **identical**. That is the assertion that the
      section did not reach the payload, and it is stronger than any reading of
      `canon-v1`.
- [x] `docs/design.md` §2.2 no longer says the table stays empty, and neither
      do `EhSurveys.Store.Definition` or the PostgreSQL package's README.

## Verification

- `MIX_ENV=test mix gates` in all three packages: core 286 doctests, 4
  properties, 1350 tests, 99.8% coverage, credo clean, Dialyzer clean;
  `eh_surveys_postgres` 3 doctests and 148 tests; `eh_surveys_web` 8 doctests
  and 87 tests.
- `eh_surveys_postgres` green on PostgreSQL **16 and 18**, including the
  **76-point** contract suite (74 before, plus the section round trip and the
  dangling membership). The same 76 checks pass on the in-memory store.
- `./scripts/core-only.sh`, `./scripts/conformance.sh` (56 canon + 30 flow
  vectors), `python3 scripts/vector-coverage.py --check`,
  `NEUTRALITY_NAMES_UNCHECKED=1 ./scripts/neutrality.sh`, `./scripts/web.sh` —
  all clean. No migration and no vector changed.
- `/code-review high` over the whole change: seven findings, all fixed.
  CodeRabbit over the same change: three findings, all fixed. Both lists are
  under "Decisions taken" below.

## Decisions taken

ADR 0026 records the decision this milestone existed to make, and its
consequences. The rest, including what the review changed:

- **A section is a page boundary, not a heading** (ADR 0026). `canon-v1` §6.5
  is exhaustive and §6.1.1 freezes the fifteen members, so a section's title
  cannot reach a record without a `canon-v2`. The temptation had to be answered
  rather than refused, and the answer was already in the library: a `statement`
  presents text, solicits nothing, carries label and hint into the payload and
  appears on the path as `presented`. So anything a respondent must be able to
  prove they read is a statement; a section says only *these are asked
  together*. `EhSurveys.Section` and `EhSurveys.Descriptor` both say so where a
  reader will be standing when the question occurs to them.

- **The proof is a comparison of bytes, not a reading of the spec.**
  `EhSurveys.SectionTest` publishes two definitions identical but for their
  sections — same slug, same version, so the same `template` — fills both with
  the same answers, and asserts the canonical bytes and the digest are
  identical. That works because the definition checksum is internal and is not
  a payload member, which is also why no vector pins it and the corpus is
  untouched. A second test asserts the same bytes for a page filled in reverse
  order, and a third that every `questions` entry carries exactly the five
  members §6.5 lists.

- **Membership is on the question; a section carries text and nothing else.**
  A section holding its own key list would declare an order the graph also
  declares, and §10.3 requires the path to be in traversal order rather than
  screen order. So `questions.section_position` stays where M16 put it, and a
  section's **ordinal is its identity** — `sections` has no key column and
  inventing one would have been a migration in a milestone that needed none.
  The ordinal is not a claim about order either: which question is asked when
  stays the graph's answer.

- **The segment check went into `Flow.Graph.compile/1`, not only into
  `Flow.Analysis`.** The work order said the analyser. It moved one layer down
  because `Flow.advance/3` reports the page from the compiled graph, so the
  invariant has to hold wherever a graph is used and not only where a
  definition is published. `Analysis.run/1` calls `compile/1` and surfaces the
  errors, so the check still runs at publication — which is what the work order
  was asking for. The referential half stays in the analyser, because only it
  can see how many sections are declared. `Flow.Graph`'s own documentation now
  says which of its checks is the library's rather than `flow-v1` §9.1's,
  rather than leaving the claim quietly false.

- **Two failures are errors and two are warnings.** Reaching a question of your
  own section by anything but one unguarded edge, and a section split into two
  runs, are errors — a form that can never behave correctly. A section holding
  fewer than two questions, and one a route can enter after its first question,
  are warnings: §9.2's reading, and ADR 0011 had already used the first
  wording for shuffle groups. The first error is reported alone when it fires,
  because a section split by a guarded edge would otherwise also be reported as
  two runs and the second sentence would send the author to the wrong node.

- **A single node that nothing in the section leads to is the whole of the
  second check.** With every member having at most one successor and the graph
  already known to be acyclic, exactly one head implies a path covering the
  whole section. That is why `split_runs/2` is four lines rather than a
  traversal.

- **The descriptor carries the section's title, and a read still carries no
  label.** These look contradictory and are not: a descriptor is pinned to one
  immutable version, which is why it already carries `label`, `hint` and every
  option's label, and a page of records spans versions (ADR 0024, `M35`).
  Without it the title would be unreachable by every renderer on the far side
  of `eh_surveys_web`, which would make §4's promise false for pages.

- **`Descriptor.asking/1` is the first question of the page the path has not
  passed, derived rather than stored.** The first version returned the head of
  the page, which would have made a chat loop re-ask an answered question
  forever. `advance/3` appends a step for every node it walked past, so the
  page's passed questions are exactly the ones the path carries and the two
  cannot disagree.

- **`Position.page` is computed while walking, from where the route entered the
  section.** A page must not shrink as it is filled, and the only record of
  where a route came into a section is the path — so the members already behind
  come off the steps and the members ahead come off the chain, which a compiled
  graph makes unguarded and therefore answer-independent.

- **`Store.Definition.from_rows/2` requires a `sections` member.** A store
  written before this milestone raises `KeyError` rather than reading a
  definition with no sections. That is deliberate and is the same reading the
  module already gives every other row member: reading an absent member as "no
  sections" is the silent-drop failure the module refuses by name, and the
  conformance suite is what tells a host whether its store succeeded.

- **The one keying divergence is the one that already existed.** A dangling
  membership is keyed by the question at the store (`Store.Definition`) and by
  `:sections` at publication (`Flow.Analysis`), which is exactly how a dangling
  edge has been keyed since `M17`: each module keys the way its own layer keys
  everything else, and the input at fault at the store is that question's own
  `section`.

- **Superseded rather than edited:** `M17`'s work order still says `sections`
  stays empty. A closed record keeps its text — the treatment ADR 0016 gave the
  same situation. `docs/design.md` §2.2 and §4 and the PostgreSQL package's
  README are live documentation and were corrected.

### What the reviews changed

`/code-review high` found seven, and all seven are fixed:

1. A section a definition **declares** but no question is in got no warning at
   all, because the warnings were derived from the graph's nodes. The declared
   count now reaches them from `Analysis.run/1`.
2. `length(List.wrap(definition.sections))` counted a non-list `sections` as
   one declared section. The shape is now checked in `content_shape/1` beside
   `questions` and `edges`.
3. The refusal for an unpresented question put a **pre-formatted sentence**
   inside an error option — against the rule the library states about its own
   errors. It is now two messages, `%{page}` carrying the key list and
   `%{terminal}` carrying the terminal's name.
4. `segments/1` sorted and deduplicated the section list twice.
5. `sections_from_rows/1` used a `cond` with one condition.
6. `EhSurveys.Section` was written in full where the file aliases everything.
7. Nothing asserted that **membership alone** moves the checksum — only that
   declaring a section does. A regression dropping `question.section` from the
   serialisation would have passed. There is now a test for it.

CodeRabbit found three more, none of which overlapped the seven, and all three
were real:

8. **`section_references/2` refused only an ordinal that was too large.** A
   negative or non-integer membership passed the store's own check and reached
   the row — where PostgreSQL would answer with a foreign-key violation or a
   type error rather than with one of the contract's four outcomes, which is
   precisely what this module exists to prevent. It now refuses anything that
   is not `nil` or an ordinal the definition declares. `Question.new/1` cannot
   produce those values; a hand-built struct and a host store's rows can.

9. **`from_rows/2` did not check the membership it rebuilt.** `to_rows/2`
   refused a dangling one and its inverse accepted it, so a store handing back
   such rows produced a `%Definition{}` that no later step re-analyses — a
   published version is analysed once — and the symptom would have been a
   respondent unable to open a fill rather than a store told its rows are
   wrong. The check now runs in both directions, which is also what makes the
   two adapters agree.

10. **One section's broken link suppressed every other section's split.** The
    two-phase report was decided once for the whole graph, so an author with a
    guarded edge in section 1 and a split section 2 would have been told about
    the first, republished, and only then heard about the second. The choice is
    now made per section, which is what `Flow.Graph`'s own promise — every
    error of one kind at once — actually says.
