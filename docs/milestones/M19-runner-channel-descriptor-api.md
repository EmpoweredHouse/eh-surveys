# M19 — Runner, Channel, Descriptor and the JSON API

Phase: 3 · Estimate: 4d · Status: in-progress · Depends on: M18

## Goal

Connect definition authoring/publication and graph-driven filling through
one pure Runner and an optional HTTP surface. The API must support creating and
editing drafts, publishing definitions and collecting responses; results follow
in M35.

## Read first

`docs/design.md` §0, §3–§4.1; ADRs 0005, 0006, 0010, 0011, 0016 and 0019; `spec/flow-v1.md`
§5, §6 and §10; `spec/canon-v1.md` §6; current Flow, Draft, Submission and M17/M18
contracts.

## Scope

In: pure Runner state transitions, Channel normalization, Descriptor,
definition create/edit/publish and fill API adapters. Out: transport-specific
loops, randomization, identity, UI components, result queries (M35) and a
session process, which the library does not supply at all (ADR 0016).

## Definition of done

- [ ] Pin each fill to an immutable published version and derive questions/path from its analyzed graph, replacing caller-chosen sequencing at the orchestration boundary.
- [ ] Expose start, answer and explicit outcome transitions with reprompt versus completion results; a failed cast must not advance or append a path step.
- [ ] Use the existing evaluator and first-match/unknown semantics. Preserve retained draft answers where appropriate but prune the final record to the traversed path.
- [ ] Honor statement, signature, required and blocking outcomes, including changed branching answers and resumption. Define how already traversed steps are recomputed.
- [ ] Define Channel capabilities, normalize/2 and optional rendering without host session assumptions or new runtime dependencies in core.
- [ ] Produce a documented descriptor with current questions, author option order, errors, progress and next actions. There are no shuffle/permutation fields.
- [ ] Implement definition draft creation/editing and publication through validated domain operations. Published edits create a new version; malformed HTTP fields return explicit errors.
- [ ] Put HTTP/JSON dependencies in `eh_surveys_web`, a `Plug` router the host mounts (ADR 0019); the core acquires none of them. Use the same domain operations as Elixir callers and enforce Access for every create/edit/publish/fill/correct action; extend the action vocabulary explicitly.
- [ ] Complete and persist atomically with M17 semantics and M18 grants, including retries, expired drafts, denied operations and concurrent requests.
- [ ] Provide end-to-end tests for create, edit, publish, start, answer, reprompt, resume and complete, plus a host field type. Document routes, request/response shapes and error mapping.

## Verify

Run core and optional adapter gates, plus HTTP integration tests. Compare
Elixir and HTTP outcomes for the same scenario; validate canonical records and
prove denial does not mutate state.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

None yet. This work order was created at the phase-3 boundary; implementation
has not started.
