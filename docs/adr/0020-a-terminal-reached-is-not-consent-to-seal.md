# 0020 — A terminal reached is not consent to seal

Date: 2026-09-09 · Status: accepted · Corrects `docs/design.md` §4
· Concerns `M19`

## Context

`docs/design.md` §4 sketched the driver ADR 0005 decided on, and one line of
the sketch is a decision rather than a signature:

```elixir
Runner.answer(state, key, raw)    :: {:ok, descriptor, state}
                                   | {:reprompt, reason, descriptor, state}
                                   | {:done, submission}
```

`{:done, submission}` says that answering the last question of a fill produces
the record. Implementing `M19` is the first time anything had to be true about
that, and three things are wrong with it.

**A terminal reached is not consent to seal.** A review screen before
submitting is the ordinary shape of a form, and so is a confirmation step at a
desk. Under `{:done, …}` the record exists before either can happen, and a host
that wanted one has to throw a record away — which at `:sealed` and above means
canonicalising and digesting a document nobody submitted.

**It hides the expensive thing inside the cheap one.** `answer/3` is called
once per question and does almost nothing; `complete/2` prunes, canonicalises
and digests. Making the last `answer/3` silently the expensive one is the kind
of surprise that is found by a profiler rather than by reading.

**`submitted_at` would be the moment of the last answer.** `canon-v1` §6.8.1
makes it the moment of completion as observed by the producer, and under
`{:done, …}` the producer observes completion when the respondent stops typing
rather than when they submit. That is defensible for a chat line and wrong for
every screen with a button on it, and the library would be choosing for both.

There is also a smaller one. §4 writes `EhSurveys.Descriptor.for(draft)`, and a
draft does not know the graph: which question is being asked is derived from the
analysed graph and the answers recorded so far, so the descriptor needs both.

## The decision

**The transitions never return a record.** `EhSurveys.Runner.answer/4`,
`outcome/4` and `sign/4` answer with `{:ok, descriptor, state}`,
`{:reprompt, errors, descriptor, state}` or `{:error, errors}`. Reaching a
terminal makes a fill **completable**, and the descriptor says so: its `status`
becomes `:complete` and its only remaining action is `%{action: :complete}`.

`Runner.complete/2` is what completes it, and `Runner.correct/3` is the same
thing superseding a record that already exists. Both refuse a fill that has not
reached a terminal, naming the question still being asked — which is the check
that a fill cannot be completed in the middle, and it lives in one place.

`EhSurveys.Descriptor.for/3` takes the draft **and** the position the graph put
it in, plus the channel and the errors from the last refused input. A host
holding those can build one without a runner; a host holding a runner calls
`EhSurveys.Runner.descriptor/1`.

## What does not change

`{:reprompt, …}` — the outcome ADR 0005 says makes conversational media work —
stays exactly as designed, and is the reason the transition list has three
shapes rather than two. Nothing is recorded for a reprompt: the draft does not
move, the path gains no step, and any number of them leaves the record
identical, because `flow-v1` §6.1.1 records a node's outcome and not the
attempts to obtain one.

The driver is still pure functions over an explicit state term, with no
processes, no I/O and no medium. Adding a medium is still writing a loop. What
changed is where in the loop the record is made.

## Consequences

A delivery loop is one line longer and says what it means:

```elixir
case Runner.answer(state, key, reply) do
  {:ok, descriptor, state} -> render(descriptor); {:cont, state}
  {:reprompt, _errors, descriptor, state} -> render(descriptor); {:cont, state}
  {:error, errors} -> refuse(errors)
end
```

and, when the descriptor's status is `:complete` and the host is ready:

```elixir
{:ok, record} = Runner.complete(state, id: MyApp.ids(), signer_role: "subject")
```

`docs/design.md` §4 is corrected rather than left to disagree, and `M19`'s
`EhSurveys.Fill` follows the same shape over a store: `complete/2` and
`correct/3` are their own operations, asked about separately by
`EhSurveys.Access` — which was already true of `{:correct, id}` and is now true
of the boundary the code draws as well.
