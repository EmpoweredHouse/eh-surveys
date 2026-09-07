# M10 — Draft

Phase: 1 · Estimate: 2d · Status: in-progress · Depends on: M09

## Goal

A mutable in-progress fill, distinct from a completed record, holding answers
including ones on branches later abandoned.

## Read first

`docs/design.md` §2.4 (why a draft is the one whole-document exception) and
`spec/flow-v1.md` §6.4 (pruning at completion).

## Scope

In: the `Draft` struct, `put_answer/3`, `progress/1`, TTL, retained
abandoned-branch answers, and the outcome vocabulary.

Out: traversal (`M13`) — a draft here holds answers without deciding what comes
next. Persistence (`M16`).

## Definition of done

- [ ] A draft is clearly not a submission: separate module, separate struct, and
      no function converts one to the other yet
- [ ] `put_answer/3` casts and validates through the `M09` protocol
- [ ] An answer on a branch later abandoned **survives in the draft** — the test
      changes a gating answer, changes it back, and finds the value still there
- [ ] The four outcomes are represented and a `blocking` field cannot take
      `skipped` or `refused`, per `flow-v1` §6.2.3
- [ ] `expires_at` is a field, not a key inside the state, because a sweep needs
      to query it
- [ ] `progress/1` is documented as an **estimate**, with the reason: a branching
      graph has no fixed length

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates
