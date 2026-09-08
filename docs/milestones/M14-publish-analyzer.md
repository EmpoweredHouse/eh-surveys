# M14 — Publish analyzer and `mix eh_surveys.graph`

Phase: 2 · Estimate: 3d · Status: in-progress · Depends on: M13

## Goal

A definition cannot be published with a graph that is wrong, its author is
warned about the graphs that are merely suspicious, and can **see** what was
compiled. §9.4.2 is the clause that matters here: authoring a graph without
looking at it is how unreachable questions ship.

## Read first

`spec/flow-v1.md` §9 in full, and §3.2.4–§3.2.6 for what totality buys.
`docs/design.md` §2.2 (the tables the analysis runs over) and §5 for
`:persistent_term` and the compile-time validation of code-authored forms.

## Scope

In: `EhSurveys.Flow.Analysis` — the §9.1 errors run over a whole definition,
including the ones `M13` can only apply when a node's type is known; the §9.2
warnings; the §9.3 report. Wiring into `Definition.publish/2`. The
`mix eh_surveys.graph` task that renders a definition's graph as text.

Out: the surface syntaxes of §8, which §8.1 makes optional and which no vector
constrains. Shuffle groups (§7) and their two analysis rows — `M15`, which adds
them to this analyzer rather than to a second one. Storage — `M16`.

## Definition of done

- [ ] `Analysis.run/1` answers with errors, warnings and the report in one
      pass, and `Definition.publish/2` refuses on any error and on nothing else
- [ ] **Every row of the §9.1 table is an error**, with a test each. Two of them
      are new here rather than in `M13`: a node whose question type is not
      known is itself an error at publish, because §4.3.1 says compatibility is
      decidable from the definition, and a published definition that leaves it
      undecidable is the definition being wrong
- [ ] **Every row of the §9.2 table is a warning**, with a test each that
      publishes the definition anyway. A warning that blocked would be an error
      wearing the wrong label
- [ ] The first §9.2 row covers both ways a guard can be `unknown` at selection
      time: a referenced node that may be skipped or refused, **and** one that
      may not have been presented at all — see `M13`'s reading of §4.2.2
- [ ] §9.3's five numbers are reported without severity: nodes, edges,
      terminals, longest path, and an upper bound on distinct paths — and the
      bound is documented as a bound
- [ ] Whatever unsatisfiability detection exists is a **warning**, never an
      error (§9.4.1), and §9.4's soundness limit is stated where an author will
      read it rather than in a comment
- [ ] An edge that can never be selected because an earlier edge on the same
      node is unguarded is reported under §9.2, not silently compiled
- [ ] `mix eh_surveys.graph` renders a definition in a form a human can read,
      and the task has a test rather than being eyeballed once
- [ ] Warnings and errors are `{field, {message, opts}}` like everything else,
      so a host translates them in the host's own domain

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates
    ./scripts/conformance.sh

## Decisions taken
