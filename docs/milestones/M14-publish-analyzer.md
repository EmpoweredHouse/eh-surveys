# M14 — Publish analyzer and `mix eh_surveys.graph`

Phase: 2 · Estimate: 3d · Status: done · Depends on: M13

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

- [x] `Analysis.run/1` answers with errors, warnings and the report in one
      pass, and `Definition.publish/2` refuses on any error and on nothing else
- [x] **Every row of the §9.1 table is an error**, with a test each. Two of them
      are new here rather than in `M13`: a node whose question type is not
      known is itself an error at publish, because §4.3.1 says compatibility is
      decidable from the definition, and a published definition that leaves it
      undecidable is the definition being wrong
- [x] **Every row of the §9.2 table is a warning**, with a test each that
      publishes the definition anyway. A warning that blocked would be an error
      wearing the wrong label
- [x] The first §9.2 row covers both ways a guard can be `unknown` at selection
      time: a referenced node that may be skipped or refused, **and** one that
      may not have been presented at all — see `M13`'s reading of §4.2.2
- [x] §9.3's five numbers are reported without severity: nodes, edges,
      terminals, longest path, and an upper bound on distinct paths — and the
      bound is documented as a bound
- [x] Whatever unsatisfiability detection exists is a **warning**, never an
      error (§9.4.1), and §9.4's soundness limit is stated where an author will
      read it rather than in a comment
- [x] An edge that can never be selected because an earlier edge on the same
      node is unguarded is reported under §9.2, not silently compiled
- [x] `mix eh_surveys.graph` renders a definition in a form a human can read,
      and the task has a test rather than being eyeballed once
- [x] Warnings and errors are `{field, {message, opts}}` like everything else,
      so a host translates them in the host's own domain

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates
    ./scripts/conformance.sh

## Decisions taken

- ADR 0010 joins questions and ordered edges to definitions. Publication checks
  the same content it freezes; empty drafts remain editable but cannot publish.
  The checksum is now d2 and covers question text, configuration and graph.
- Analysis returns one result containing errors, warnings, report and graph.
  Structural failure leaves report and graph absent rather than inventing zero
  counts. Question metadata is derived once, never accepted from edge callers.
- The §9.1 statement-outcome row stays at traversal, where outcomes exist; a
  regression traverses the analyzer's graph with every invalid statement outcome.
  Shuffle errors and warnings remain M15, as the scope explicitly says.
- Reachability ignores guard feasibility. Abstract truth sets detect constants
  and shadowing and mask unknown through presence operators; incomplete checks
  remain warnings. Longest path counts questions, and the edge-distinct path
  bound ignores guards/outcomes. A 60-node test counts 2^60 routes without
  enumerating them. These limits appear in module docs and every graph rendering.
- `mix eh_surveys.graph Module` invokes a trusted project's `definition/0` after
  compilation, renders diagnostics and fails only on errors. No optional DSL,
  database or runtime JSON dependency is required. Cache integration remains
  outside the pure analyzer; ADR 0010 explains ownership and lifetime.
- Verification of M13 found additional defects despite its green gates:
  equality and membership could hide incompatible runtime types; containment
  could stop before an incompatible element; malformed options and top-level
  graph attributes could raise; a value-bearing node could claim `answered`
  without a value. Each now has a regression. The signature exception remains,
  since its value lives in ink. Two earlier tests asserted incorrect behavior
  and were corrected against flow-v1 §5.3.4 and canon-v1 §6.4.2.
- CodeRabbit's review of M13 identified raw answer values in invariant exception
  messages. Messages now contain categories, operators and question keys only;
  a regression checks that private answer text cannot appear.

- Final CodeRabbit review (`review --agent -t uncommitted`) reported zero
  findings after the M13 review finding was fixed. Final gates: 154 doctests,
  4 properties, 585 tests, zero failures; 99.7% overall coverage (the configured
  minimum remains 95%, unchanged); Dialyzer clean. Conformance remains 53 canon
  and 30 flow vectors, both green; core-only, vector-coverage and neutrality
  pass. Neutrality was run with NEUTRALITY_NAMES_UNCHECKED=1, so client names
  were explicitly not checked locally.
