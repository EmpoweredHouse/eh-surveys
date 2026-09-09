# M19 — Runner, Channel, Descriptor and the JSON API

Phase: 3 · Estimate: 4d · Status: done · Depends on: M18

## Goal

Connect definition authoring/publication and graph-driven filling through
one pure Runner and an optional HTTP surface. The API must support creating and
editing drafts, publishing definitions and collecting responses; results follow
in M35.

## Read first

`docs/design.md` §0, §3–§4.1; ADRs 0005, 0006, 0010, 0011, 0016 and 0019; `spec/flow-v1.md`
§5, §6 and §10; `spec/canon-v1.md` §6; current Flow, Draft, Submission and M17/M18
contracts. This milestone added ADRs 0020 and 0021.

## Scope

In: pure Runner state transitions, Channel normalization, Descriptor,
definition create/edit/publish and fill API adapters. Out: transport-specific
loops, randomization, identity, UI components, result queries (M35) and a
session process, which the library does not supply at all (ADR 0016).

## Definition of done

- [x] Pin each fill to an immutable published version and derive questions/path from its analyzed graph, replacing caller-chosen sequencing at the orchestration boundary.
- [x] Expose start, answer and explicit outcome transitions with reprompt versus completion results; a failed cast must not advance or append a path step.
- [x] Use the existing evaluator and first-match/unknown semantics. Preserve retained draft answers where appropriate but prune the final record to the traversed path.
- [x] Honor statement, signature, required and blocking outcomes, including changed branching answers and resumption. Define how already traversed steps are recomputed.
- [x] Define Channel capabilities, normalize/2 and optional rendering without host session assumptions or new runtime dependencies in core.
- [x] Produce a documented descriptor with current questions, author option order, errors, progress and next actions. There are no shuffle/permutation fields.
- [x] Implement definition draft creation/editing and publication through validated domain operations. Published edits create a new version; malformed HTTP fields return explicit errors.
- [x] Put HTTP/JSON dependencies in `eh_surveys_web`, a `Plug` router the host mounts (ADR 0019); the core acquires none of them. Use the same domain operations as Elixir callers and enforce Access for every create/edit/publish/fill/correct action; extend the action vocabulary explicitly.
- [x] Complete and persist atomically with M17 semantics and M18 grants, including retries, expired drafts, denied operations and concurrent requests.
- [x] Provide end-to-end tests for create, edit, publish, start, answer, reprompt, resume and complete, plus a host field type. Document routes, request/response shapes and error mapping.

## Verify

Run core and optional adapter gates, plus HTTP integration tests. Compare
Elixir and HTTP outcomes for the same scenario; validate canonical records and
prove denial does not mutate state.

The closing gates and review in `CLAUDE.md` apply. Record actual commands and
results here at closure.

## Decisions taken

ADR 0020 and ADR 0021 record the two decisions that contradict what was
written. In outline, with the rest:

- **There is no cursor, and that is the whole answer to a changed answer.**
  `EhSurveys.Flow.advance/3` recomputes the route from the entry on every
  call, so which question is being asked is derived from the published
  version's analysed graph and the answers recorded so far. A respondent who
  changes a branching answer therefore needs nothing invalidated: the steps
  after the change are recomputed, a node the new route no longer reaches
  simply has no step, and one it does reach keeps the outcome already recorded
  for it — so going back and converging again costs the later work nothing. A
  stored cursor would have to be invalidated by hand at exactly that moment,
  and forgetting is silent: a path naming a node the answers no longer route
  through. That is the checklist's "define how already traversed steps are
  recomputed", and the answer is that they are not *re*computed, they are
  computed, every time.

- **`advance/3` and `traverse/3` are one walk with one difference.**
  `traverse/3` answers a question about a fill that is over and gives every
  reached node an outcome, so an unanswered one is `:skipped`. Halfway
  through that is wrong — the respondent has not passed it over, they have not
  reached it — so `advance/3` stops at the first reached node with no recorded
  outcome and says which. Everything else is shared: the same three-valued
  evaluator, the same first-match selection, the same refusal of a blocking
  node recorded as skipped. A test asserts the two agree once every node on
  the route has an explicit outcome, and `EhSurveys.Flow.Position.traversal/1`
  is the one place a position becomes the traversal a record is completed
  from. A statement is **not** presented automatically: it is a node the
  respondent has to be shown, so the fill stops at it until something records
  that it was.

- **A terminal reached is not consent to seal** (ADR 0020). `docs/design.md`
  §4 had `answer/3` returning `{:done, submission}`; it does not. A review
  screen before submitting is the ordinary shape of a form, `canon-v1` §6.8.1's
  `submitted_at` is the moment of completion rather than of the last answer,
  and hiding the canonicalise-and-digest inside the cheapest call in the loop
  is a surprise found by a profiler. `complete/2` is asked for, and refuses a
  fill that has not reached a terminal, naming the question still outstanding.

- **Reprompt, refusal and error are three different things.** A reprompt is
  the input being refused as an *answer* — the channel could not read it, the
  field type refused the value, the gate will not let a blocking question be
  passed over — and **nothing moves**: same draft, same path, same state, and
  the `lock_version` does not advance in the durable layer either. An error is
  the call not being a legitimate move: a question that has not been
  presented, an outcome that is not one, an expired draft. That is the
  checklist's "a failed cast must not advance or append a path step", and it
  is asserted by reprompting five times and completing to a record identical
  to the one with no reprompts in it.

- **A signature is signed, and the draft keeps the geometry.** A `signature`
  solicits no answer (`canon-v1` §6.4.2) and its type refuses every raw value,
  so a fill could not advance past one at all without somewhere to put the
  ink. `EhSurveys.Draft` gained `ink` and `put_ink/4`, which records the
  geometry **and** the `:answered` outcome, because §6.6.4 makes the two one
  fact and recording either half alone produces a record `load/1` refuses.
  `put_outcome/4` clears it, so signing and then declining leaves nothing
  behind. It lives in the draft rather than in the runner's memory for the
  reason answers do: a respondent who reloads a page has not withdrawn their
  signature. `drafts.state` carries `"ink"` as an **optional** member —
  absent means none — which is the additive rule the schema keeps everywhere,
  and needed no version bump and no SQL change.

- **The conformance suite gained a 53rd check.** `draft_ink` is separate from
  `draft_round_trip` because it is a separate way to get it wrong: the answers
  can survive a store perfectly while the geometry is dropped, and the fill
  then cannot be completed at all. Both adapters satisfy it.

- **Nine actions, and authoring is three of them** (ADR 0021). Creating,
  editing and publishing a definition are three authorities, separated for the
  reason `{:correct, id}` is separate from `{:complete, id}`. Both shipped
  adapters that grant anything refuse all three **by allow-list**, so an action
  added later is refused on the day it is added rather than on the day somebody
  remembers the file — and a test says so. There is no action for reading a
  definition back: reads are `M35`'s, with the filters, paging and scope
  isolation a read path needs.

- **`EhSurveys.Authoring` and `EhSurveys.Fill` are the domain operations, and
  both surfaces call them.** They answer with six outcomes: the store's four,
  plus `{:unauthorized, refusal}` and `{:reprompt, errors}`. Authorisation is
  asked **first**, so a denial cannot have written anything, and the suite
  counts rows on both sides of a refusal rather than assuming it.

- **Editing a published version creates the next one**, and returns the
  version that was written rather than the one that was asked for. It refuses
  when a draft of that version already exists: two authors editing one
  published form would otherwise silently replace each other.

- **One decoder, so one definition of a valid definition.**
  `EhSurveys.Authoring.Params` reads a definition from plain data with string
  or atom keys, and `Authoring` takes either that or the structs an Elixir
  caller already holds — so the two surfaces are literally the same function.
  A member the library does not know is an **error**, not something ignored: a
  caller who misspells `signature_required` has said something, and publishing
  with the default is how a legal gate ends up wrong. No atom is created from
  data anywhere in it; `kind` goes through the rule
  `EhSurveys.Store.Normalize.kind/1` already owned, which means a host
  authoring over JSON can only name a classification its own code already
  mentions. That is a real limit and it is the safe direction of one.

- **A channel is optional, and no channel module is shipped.** `:channel` is a
  module implementing `EhSurveys.Channel` or a plain medium name. A name
  normalises nothing and checks nothing, which is what a loop handing over
  typed values wants; a module buys normalisation and a definition refused
  before a respondent meets a question the medium cannot show. Nothing is
  shipped because a host needs to *name* its medium rather than borrow ours —
  and the one real implementation, a chat line that turns "yeah" into `true`
  and reprompts at "maybe", lives in the test support where ADR 0005's own
  example belongs.

- **`eh_surveys_web` is a router, not a server**, and every route is one call
  to `Authoring` or `Fill`. The parity test runs the same fill through both
  surfaces and compares the **records** — path, answers, questions, canonical
  bytes and digest — because comparing responses would only prove the two
  renderings agree. A second test records the actions a full run through the
  router asks about, so "the routes add no capability the Elixir API lacks" is
  measured rather than asserted.

- **A refusal over HTTP says only that it was refused.** The reason
  `EhSurveys.Access` carries is the *host's* own term, and it may be a struct,
  a changeset, or an internal explanation nobody meant a client to read. And a
  completion answers with the record's identity and its digest, not its
  answers: reading those is `{:read, id}`, a different authority and a
  different milestone.

- **An error message goes out as a template with its values.** `"is above
  %{max}"` and `{"max": 120}`, never interpolated — the convention that
  messages are not pre-formatted so a host translates them in its own domain
  would be worth nothing if this package rendered them into English on the way
  out.

- **The router mints nothing and reads nobody.** `:mint_id` is required at
  mount because the library mints no identifiers and a client-supplied one is
  worse than none: with `Access.Public` the draft id is the only thing between
  one respondent and another's answers. Every mount option is validated in
  `init/1`, so a misconfiguration is a boot failure naming what is missing
  rather than a 500 at the first request. The `Plug.Conn` reaches
  authorisation as the `context` nothing inspects, and a test drives the whole
  suite through an adapter that reads a header — with another that never sees
  a conn at all, because its host supplied `:context`.

- **The body is read and decoded by hand rather than by `Plug.Parsers`**,
  which raises on a body that is not JSON. Nothing in this library raises for
  data, and a request is data: a malformed body is 400 and an oversized one is
  413.

- **Two private helpers carry a specification, and that is not decoration.** A
  store is a module named at runtime, so nothing can know what it returns —
  and without a declared shape at that boundary the whole layer's return type
  becomes whatever a store might say, which Dialyzer reports as ten
  `missing_range` findings. `Authoring`'s three `unwrap` functions and `Fill`'s
  `transition/1` and `result/1` are where a host module's answer becomes one of
  the six outcomes.

### From the suite, before any reviewer

One defect, and the one worth recording: **`EhSurveys.Fill.complete/2` built a
record and never stored it.** It answered `{:ok, record}` from
`Runner.complete/2` and went straight to deleting the draft, so a caller was
handed a record that existed nowhere — and every assertion about the *response*
passed. The test that caught it read the store back. `finish/5` now writes
through `put_submission/2` first and returns the **stored** record, which is
ADR 0014's rule that a write returns what the next read returns.

### From the closing review

Five findings, all fixed:

- **A statement's own rule was reported as the gate's.**
  `EhSurveys.Runner`'s `classify/4` decided reprompt-versus-error by asking
  `Gate.permits_outcome?/2` alone, so a `:blocking` statement recorded as
  `:skipped` — refused by the statement rule, a caller's defect — came back
  `{:reprompt, "a statement carries only presented"}`, telling a conversational
  loop to ask a respondent again for something no respondent can fix. The same
  call on a `:required` statement was an error, so the classification turned on
  a gate that had nothing to do with the refusal. It now asks whether the gate
  is the *reason*, and a test runs all three gates.
- **A draft with stale questions raised out of `resume/4`.**
  `EhSurveys.Descriptor` fetches the question the position names with
  `Map.fetch!/2`, so a `DraftStore` that built the draft itself — rather than
  through `EhSurveys.Store.Draft.from_row/3`, which reloads them — produced a
  `KeyError` from a function documented to return an error list.
  `EhSurveys.Runner.resume/4` now checks that the draft carries the pinned
  version's questions, which is the other half of the rule that a draft carries
  them and does not own them.
- **A store answering with a fifth thing became a `FunctionClauseError` in the
  router.** `EhSurveys.Store.outcome?/1` exists because a host store will one
  day answer outside its own four, and nothing outside the conformance suite
  was asking it. `EhSurveys.Authoring.checked/1` now does, at the boundary the
  answer crossed, and raises naming the store and what it said — which is the
  reading `EhSurveys.Store`'s own documentation gives, since a caller can do
  nothing with an answer that does not say whether the write happened. It is
  the one thing in this layer that raises, and the router needs no clause for
  it: the exception reaches the host's error handling, where ADR 0019 leaves
  the logging and the tracker.
- **The router turned a member name into an atom to report it missing.**
  `String.to_existing_atom("question")` in the code path whose whole job is to
  answer `422` depended on `EhSurveys.Descriptor` having been loaded first. The
  member is named by its atom now and the body key derived from it.
- The `Runner` moduledoc said a reprompt returns "the same state"; it returns
  one carrying the reason, so the descriptor can be drawn with the errors on
  it. Corrected, since everything that matters — the draft, the path, the
  position — genuinely is unchanged.

### From CodeRabbit

Six findings over 49 changed and added files. Five were correct and are fixed;
one is answered here.

- **A malformed field-type configuration was read as no configuration.**
  `Params`' `config/1` returned `%{}` for anything that was not a map, so
  `{"type": "number", "config": "min 0"}` published a `number` with its bounds
  silently dropped — against the module's own stated rule that a member the
  library cannot read is an error rather than something ignored. A definition
  that quietly validates less than its author wrote is the worst shape this
  reader could produce. It refuses now; absent still means a type with no
  configuration, which eleven of the fifteen are. The test that had blessed the
  old behaviour is the one that had to change.
- **An explicit `context: nil` reached every request.** `EhSurveys.Web.Options`
  checked it with `Keyword.get/2`, so an explicit `nil` looked absent to the
  validation and then was **not** absent to `Keyword.put_new/3` — leaving
  `nil.(conn)` to fail on every request with a `BadFunctionError`. That is
  precisely the boot failure the module exists to turn into a sentence,
  arriving as a 500 instead. `Keyword.fetch/2` tells the two apart.
- **A value and a configuration were handed to the encoder directly.** Both are
  extensible — a host adds a field type with a struct and a `defimpl` and tells
  this library nothing — so a host type could raise `Protocol.UndefinedError`
  out of a route for a definition the store was perfectly happy with. Both go
  through `Json`'s one reader now, which needed `Date` and `Time` clauses of
  its own first: applying it without them would have turned `"2026-09-07"` into
  an inspected term, which is the regression the fix would otherwise have been.
- **The store exception did not name the store.** A host configures two of
  them and they may differ, so `checked/2` takes the module and says which one
  answered. Naming it is most of the diagnosis.
- `docs/design.md` §4 still wrote `{:reprompt, reason, ...}` in prose beside a
  sketch that had been corrected to `errors`.

**Answered rather than fixed:** it proposed that an explicit
`published_by: nil` fall back to the grant's actor. It does not, and should
not. A caller that names a publisher has said something and a caller that says
nobody did has also said something; substituting the grant's actor for the
second would be the library overriding a decision it was handed — and the
common Elixir shape `Keyword.put(opts, :published_by, maybe_nil)` makes that
override silent. A caller meaning "use the grant's" omits the option. The
behaviour was incidental, so it is now documented and has a test.

**One thing the review did not raise and is worth stating:**
`EhSurveys.Fill.fields/2` — the whole form with what the draft holds, which a
review screen wants — has **no route**. It is a read of answers, and reads are
`M35`'s. A client filling a form through these routes already holds every
answer it sent.

## Verification

Core: 1100 tests, 228 doctests, 4 properties, 99.8% coverage, clean Dialyzer,
zero runtime dependencies. `eh_surveys_web`: 49 tests and 4 doctests, clean
Dialyzer, and `Plug` and `Jason` confined to it. PostgreSQL 16 and 18: 116
tests and 3 doctests each, including the now 53-check contract suite, which the
core's in-memory adapter also passes. 56 canon and 30 flow vectors green;
core-only, conformance, vector-coverage freshness and scheme-only neutrality
all pass.

Commands: `MIX_ENV=test mix gates` in all three packages,
`scripts/core-only.sh`, `scripts/conformance.sh`,
`python3 scripts/vector-coverage.py --check`,
`NEUTRALITY_NAMES_UNCHECKED=1 scripts/neutrality.sh`, `scripts/web.sh`, and
`scripts/postgres.sh` against both database versions. Local runs use Elixir
1.18.4 / OTP 28. All three packages' gates and both database versions were
re-run after each round of fixes; CI has not been run remotely.

CodeRabbit ran after explicit M19 disclosure authorization.
