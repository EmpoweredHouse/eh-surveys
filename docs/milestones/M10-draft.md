# M10 — Draft

Phase: 1 · Estimate: 2d · Status: done · Depends on: M09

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

- [x] A draft is clearly not a submission: separate module, separate struct, and
      no function converts one to the other yet
- [x] `put_answer/3` casts and validates through the `M09` protocol
- [x] An answer on a branch later abandoned **survives in the draft** — the test
      changes a gating answer, changes it back, and finds the value still there
- [x] The four outcomes are represented and a `blocking` field cannot take
      `skipped` or `refused`, per `flow-v1` §6.2.3
- [x] `expires_at` is a field, not a key inside the state, because a sweep needs
      to query it
- [x] `progress/1` is documented as an **estimate**, with the reason: a branching
      graph has no fixed length

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates

## Decisions taken

- **A draft carries its questions; it does not own them.** `put_answer/4` casts
  through the field type, so it needs the question. Those questions are *not*
  part of `drafts.state`: they belong to the published definition, which cannot
  change, so a resumed draft reloads them rather than trusting a copy that
  could have been written by an older version of anything. `state` is exactly
  `answers` plus `outcomes` — the one whole-document `jsonb` the design permits
  (§2.4) — and everything a sweep queries is a column beside it.

- **The struct pins `slug` and `version`, where the table has
  `definition_id`.** Not a divergence from §2.2: the row's foreign key and the
  struct's pin identify the same immutable version, and `slug` plus `version`
  is precisely what the payload's `template` member is (`canon-v1` §6.9). The
  store maps one to the other in `M17`; the struct carries what the record will
  need.

- **A draft cannot be opened against an unpublished definition.** A fill is
  pinned to the version it was made against, and a version that can still
  change is nothing to pin to. Refusing at `new/1` is the cheapest place to say
  so.

- **A TTL is required, with no default.** In-progress answers that outlive
  their purpose are the clearest case of data nobody decided to keep, and a
  library-chosen default would be a decision made by whoever wrote the library
  about somebody else's retention. `:ttl` in minutes, hours or days — the same
  shape as a definition's `validity` — or an explicit `expires_at`; both, and
  it is refused, because two sources for one field is how they disagree.

- **Writing to an expired draft is refused, and `extend/3` is the way
  through.** A TTL that quietly accepts writes after it is not a TTL. The
  refusal names the moment it expired, and a host that means to continue
  extends first — which is exactly what a supervised device's activity refresh
  is.

- **`put_outcome/4` will not record `:answered`, and clears any value when it
  records anything else.** An answer arrives with a value and there is one
  function that puts one in. In the other direction, §6.4.3 forbids a value
  beside `skipped`, `refused` or `presented`, and a value left behind in the
  draft would be carried into the record — so recording a refusal deletes it
  rather than leaving the two to disagree.

- **`:presented` is narrower than it looks, and both halves are enforced.**
  §6.6.0 makes it the only outcome a `statement` may carry *and* the only
  outcome permitted for one, so a statement recorded as `skipped` is refused
  and so is a text question recorded as `presented`. Easy to implement in one
  direction only and wrong that way.

- **`EhSurveys.Outcome` owns the vocabulary, and `Gate` reads it at compile
  time** rather than keeping a second copy of the list. `Gate.permits_outcome?/2`
  was written in `M08` with the four spelled out inline; that is now
  `@outcomes EhSurveys.Outcome.outcomes()`, so the two modules cannot drift.

- **The `Inspect` implementation was written here rather than deferred.** It is
  not on this milestone's checklist, and a draft holding "penicillin, severe"
  is the exact case `docs/design.md` §5 has in mind: the likeliest leak of a
  respondent's answers is not an attacker, it is an error tracker printing a
  struct. Answer *counts* are printed; values are not, and a test asserts the
  value does not appear even when the draft is nested inside another structure.

- **`progress/1` returns four numbers and calls itself an estimate in its own
  documentation**, with a test that asserts the documentation says so. A
  branching graph has no fixed length: the denominator is every question the
  draft carries, and a form where one early answer bypasses half of them will
  understate progress and then jump. It is offered because respondents want a
  progress indication, and an honest estimate beats a fabricated precision. The
  function that actually decides whether a fill is finished needs the graph and
  is `outstanding/3` in `M27`.

- **Nothing here converts a draft into a record**, and the suite asserts the
  public surface to keep it that way — including `refute function_exported?`
  for `prune/1` and `complete/1,2`. Pruning and canonicalisation belong
  together in `M11`, because pruning is what makes the record truthful and
  canonicalisation is what makes it provable, and doing either without the
  other produces something worse than neither.

## Amendment — the first code review, and the nine defects it found

`CLAUDE.md` now requires `/code-review` over a milestone's changes **before the
commit**, with every finding either fixed or answered in writing. That rule
exists because of this review, which was run after `M08`–`M10` were already
committed and found nine real defects in code that had passed every gate:
green format, compile-with-warnings-as-errors, credo, dialyzer, and 100%
coverage. The gates prove the code compiles, is covered and type-checks. They
do not read it.

**One pattern accounts for six of the nine.** A function documented to return
`{:ok, _} | {:error, [error]}` had a silent third outcome — an exception —
always on the one attribute nobody validated, sitting beside attributes that
were all validated carefully. 100% coverage did not catch a single one, because
every test passed a value of the right type. Coverage measures which lines ran,
not which inputs reached them.

| Fixed | Was |
|---|---|
| `Number` refuses a large float | `abs(value) * 10_000` overflowed the float range, and Erlang raises `badarith` on float overflow rather than yielding infinity — so `cast/2` **raised** for exactly the values that clause exists to refuse, from about 1.8e304 upward. The bound is now a division. |
| `Draft.new/1` validates `started_at` | fed straight to `DateTime.add/3`, so a string — how a moment arrives from JSON — raised `FunctionClauseError`. |
| `Draft.new/1` validates a falsy reference | the check was a comprehension truthiness filter, so `subject_ref: false` read as *absent*, skipped validation, and was then copied into the struct by `Map.take/2`, where the declared type is `String.t() \| nil`. |
| `Draft.new/1` names a wrong `expires_at` type | a non-`DateTime` fell through to the both-given clause and was reported as a conflict with a `:ttl` the caller never passed. |
| `publish/2` refuses a draft as `:previous` | an unpublished predecessor could block a publish on the version rule, and silence or invent the assurance-lowered warning against a level that was never in force. |
| `publish/2` validates `:published_at` and `:published_by` | `published_at: "yesterday"` was written into the struct that is frozen forever. |
| `publish/2` refuses a non-`%Config{}` `:config` | raised `FunctionClauseError` from inside a function whose contract is an error tuple. |
| `SelectMany.from_config/1` bounds the counts by the option count | `min_selected: 5` with two options built happily and then refused every possible answer. `Ranking` already guarded exactly this for `top_n`, so the two types disagreed about whether an impossible configuration is an error. |
| `Draft.progress/1` returns `0.0` for no questions | `recorded / questions` raised `ArithmeticError`; `new/1` prevents an empty set, but the struct is public and `M17`'s store will hold one before its questions are loaded. |

Each fix carries a regression test that fails against the old code, and each
one says in a comment what the old behaviour was — a fix whose reason is not
written down is a fix somebody reinstates.

**What the review did not find is worth recording too.** No wrong condition, no
off-by-one, no dropped error, and nothing wrong in the parts that were argued
about in the decisions above. The defects were all at the edges, in the
handling of input nobody expected to be wrong — which is the argument for
running the review while the milestone is still open rather than after it.
