# 0005 — A pure driver, not a delivery plugin surface

Date: 2026-09-07 · Status: accepted

## Context

After the audit in `0004` established that a non-browser medium is a supported
case, the natural next step looked like a set of behaviours: a channel, a
renderer, a transport, an input parser, and a registry to wire them together.

## Decision

**Extensibility comes from a pure driver, plus one small behaviour.** Not from a
plugin surface.

`EhSurveys.Runner` is a medium-agnostic state machine of pure functions over an
explicit state term — `start/2`, `answer/3`, `outcome/3` — with no processes, no
I/O, no persistence and no knowledge of any medium. Every delivery mechanism is a
loop around it: receive something, call `answer/3`, render the descriptor it
returns, send it. **Adding a medium is writing a loop, not implementing an
interface.**

`EhSurveys.Channel` is one behaviour with three callbacks: `capabilities/0`
(static data), `normalize/2`, and an optional `render/2`.

## Why not the five behaviours

Because the cost of a plugin architecture is not the code that creates it — it is
that every future capability then has to be expressed through it. A driver you
can call from a test with no setup is worth more than an interface that must be
implemented before anything can be tried.

Two design details carry most of the value, and neither is a behaviour.

**`{:reprompt, reason, descriptor, state}` is a first-class outcome.** A reply of
"maybe" to a yes/no question over a messaging channel is neither an answer nor an
error, and the correct response is to ask again. Modelled as an error, every
adapter reinvents re-prompting; modelled as an answer, the record is corrupted.
It has no effect on the recorded path, because the path holds a node's outcome
rather than the attempts to obtain one — so any number of re-prompts leaves the
record unchanged.

**Input normalisation is split out per medium.** Turning a raw reply into a typed
answer is two-dimensional: every field type against every medium. A callback per
pair would be *N × M* implementations. With the `FieldType` protocol keeping one
`cast/2` per type and each medium supplying one normaliser, it is *N + M*.

## What stays out

Transport. No behaviour, no adapter, no socket. Receiving a webhook and posting a
message back is the host's, consistent with message delivery already being a
non-goal. A behaviour whose only implementations would live outside the library,
for services the library never talks to, buys nothing over a documented function
to call.

## Consequence

Three checks now compose without knowing about each other: what the document's
governing rule requires, what the medium can physically do, and whether this
actor may act now. A messaging channel fails the second for a handwriting field
and passes it for click-to-sign.
