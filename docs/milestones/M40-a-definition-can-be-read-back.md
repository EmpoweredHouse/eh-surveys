# M40 — A definition can be read back, because two documents say it already can

Phase: 3 · Estimate: 1d · Status: done · Depends on:
M19, M36, and M37 for the reason it exists

> This file is a **reservation with its criteria**, written before any code,
> and it is the second of its kind in a row — `M39` was the first. Both came
> out of `M37` inside a day, both are one member or one route, and both were
> invisible to every gate. That is the pattern `docs/adr/0035` accepted a fifth
> example on the strength of, running faster than that record expected.
>
> What the criteria protect against here is narrower than `M39`'s and worth
> naming: the temptation is to add a route and be done, leaving the two
> sentences that promised it unexamined and the **authority** the route asks
> unargued. A read is the widest thing a route can be careless about.
>
> `M37` is paused for the second time and its criteria are unchanged. Criterion
> 1 — the round trip — is the one this unblocks, and it stays written as it is.

## Goal

`GET /definitions/:slug/:version` and `GET /definitions/:slug`, so that a
builder can read back what it posted and the two documents that already say so
stop being wrong.

## The defect

`EhSurveys.Web.Json.question/1` carries this, and has since the definition
surface existed:

> The round trip is the point: what a `POST` sent and what a `GET` of the same
> definition would return are the same document, so a builder can edit what it
> was given.

`EhSurveys.Authoring.Params`' moduledoc makes the same promise in its own
words. **There is no such `GET`.** `EhSurveys.Web.Router` defines sixteen
routes — `POST /definitions`, `PATCH`, `publish`, `DELETE`, five under
`/fills`, a correction, three reads under `/definitions/:slug`, and two under
`/submissions/:id` — and not one of them answers with a definition.

So the JSON surface can create a definition, amend it, publish it, delete it,
and read every *answer* given to it, but cannot show it to you. A host building
an authoring UI over this API has to reach past it to `EhSurveys.Store`, which
is the thing ADR 0019 exists to make unnecessary and the thing
`packages/eh_surveys_web`'s own parity test forbids a route from doing.

**Why nothing caught it.** No test asks for a definition over HTTP, because
every test that wants one holds it already: the suite builds a definition,
posts it, and then asserts on what it built. `examples/headless` posts one and
never reads it. Only a **builder** reads a definition back, and there was no
builder. This is `docs/adr/0032`'s closing paragraph a fourth time.

## The second finding, which is a document rather than a route

`EhSurveys.Web.Router` reads the **raw** body with `Plug.Conn.read_body/2`, and
a body can be read once. A stock Phoenix endpoint runs `Plug.Parsers` in front
of its router, so a Phoenix host that follows ADR 0019 —

> A Phoenix host writes the same `forward` in its own router and nothing else
> changes.

— gets a router handed an empty body, and a `422` saying `slug is required`
about a request that carried one. `examples/headless` never meets it because
its endpoint is a bare `Plug.Router` with no parsers.

The sentence is in a closed record and keeps its text. What this milestone owes
is a trap and a line in the router's own documentation, so the next host finds
it in a document rather than in a confusing `422`.

## Read first

`packages/eh_surveys_web/lib/eh_surveys/web/router.ex` in full — sixteen routes
and the four helpers under them, because the new ones must look like the ones
already there and ask authority the same way. Then
`packages/eh_surveys_web/test/parity_test.exs`'s last two tests, which assert
that every route is one call to `Authoring`, `Fill`, `Results` or `Evidence`
and that each asks one of the library's ten actions: a new route has to keep
both true, and the second is the decision below.

`docs/adr/0019` (the router adds nothing to the Elixir API and may take nothing
away), `docs/adr/0024` (a read is scoped by the grant, and widening it is
written by hand), `docs/adr/0028` (an export is its own authority, and a route
asks one question) and `docs/adr/0021`/`0023` for how the action vocabulary
grew and what it cost.

`EhSurveys.Authoring`'s public functions, to see whether a read already exists
there or whether this milestone adds one; `EhSurveys.Access`'s `t:action/0`;
and `EhSurveys.Web.Json.definition/1`, which is the shape the answer already
has because `POST` and `PATCH` both return it.

## What is already settled, and is not to be reopened

**1. Two routes, not one.** `GET /definitions/:slug/:version` names a specific
version, including a draft, and is what a builder editing version 3 asks for.
`GET /definitions/:slug` answers the **published** one, and is what a client
about to render a form asks for. They are different questions and a single
route with an optional segment would answer them both badly.

**2. The body is `EhSurveys.Web.Json.definition/1`**, unchanged, because that
is what `POST` and `PATCH` already answer with and the round-trip claim is
about *the same document*. A read that returned a different shape would make
the claim true only for a client that transformed it back.

**3. No new `Authoring` capability without the Elixir API gaining it too.**
ADR 0019: the router adds nothing the Elixir API lacks. If reading a definition
needs a function on `EhSurveys.Authoring`, it gets one, and the route is one
call to it — which `parity_test.exs` asserts rather than trusts.

**4. Nothing about the payload, the schema or `spec/`.** A read writes nothing.

**5. `M37`'s criteria do not move.** They were closed before this was found.

## The decision this milestone must not make by accident

**Which action a definition read asks.**

`EhSurveys.Access` has ten actions and none of them is a definition read.
`{:read, reference}` is a *record* read — `docs/adr/0024` scopes it by the
grant and `docs/adr/0028` is about how wide it already is. Answering a
definition through it would quietly widen the meaning of the widest read in the
vocabulary, and no host's `case` would notice: a clause written for records
would start answering for definitions on the day this ships.

The two honest candidates:

**`{:edit_definition, slug}`.** No new action, no change to the counted claim,
and defensible: `PATCH` already asks it, and a `GET` returning exactly what
`PATCH` accepts is the same authority read-only. The cost is that a client that
only wants to *render* a published form must be granted the right to change it.

**An eleventh action.** Precise, and it lets a host say "may read forms, may
not write them" — which is what a rendering client actually is. The cost is a
line in `EhSurveys.Access`, a counted claim moving from ten to eleven in
`scripts/docs-check.py`'s fixed set, `docs/traps.md`'s number, and every host's
`case` gaining a clause it did not have — which for a fail-closed vocabulary
means every host refuses the new action until they write it, on the day they
upgrade. `docs/adr/0023` took that cost once, deliberately, and said so.

The accident to avoid is the route being written with whichever is nearest to
hand and the choice never being argued. **The ADR picks, and says what the
other one would have cost.**

## What the milestone must show

**1. A definition posted and read back over HTTP is the same document.** Not
"a definition comes back" — byte-for-byte the body that went out, questions and
sections included, which is what the two sentences promise. The other half: a
definition amended with `PATCH` reads back **amended**, so the test is reading
storage rather than echoing its own fixture.

**2. A draft and a published version are both reachable, and by the right
route.** `GET /definitions/:slug/:version` answers a draft; `GET
/definitions/:slug` answers the published one and **not** a later draft.

**3. A slug with no published version is a `404` from the unversioned route**,
while its draft is still reachable by version — because "not published yet" and
"does not exist" are different facts and a host showing a form to the public
must not be handed a draft.

**4. The route asks one action, and the parity suite says which.**
`parity_test.exs`'s existing assertion about the ten actions is updated in the
same commit as the decision, so the vocabulary and the routes cannot drift.

**5. A host type survives the read.** A definition using a type registered only
through `:loaders` reads back with its config whole — the same property `M39`
established for the descriptor, on the other surface.

**6. The Elixir API can do it too**, or already could, and `parity_test.exs`
proves the two agree rather than asserting each separately.

**7. A Phoenix host is told about `Plug.Parsers`.** A trap in
`docs/traps.md`'s HTTP group and a paragraph in `EhSurveys.Web.Router`'s
documentation: the router reads the raw body, so a host must keep parsers off
the forwarded path. Demonstrated rather than asserted — `examples/studio`'s
endpoint does exactly this and is the reference.

## Scope

In: two routes; whatever `EhSurveys.Authoring` needs to back them; the action
decision and its ADR; `parity_test.exs`; `docs/traps.md`; the router's
documentation.

Out: the payload, the schema, `spec/`, any change to an existing route, any
change to `EhSurveys.Web.Json.definition/1`'s shape, and `examples/studio` —
which is `M37` and is paused, not merged into this.

## Definition of done

**1. The criteria were written before the code**, in a commit touching this
file and `IMPLEMENTATION.md` and nothing else.

**2. Every criterion above is a test**, and criterion 1's second half is a
separate assertion from its first.

**3. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list` and `gh run view <id> --json jobs`.
If the action count moves, `docs.sh` is the gate that says so.

**4. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing under "Decisions taken".

**5. An ADR**, recording which action a definition read asks and what the other
choice would have cost.

**6. `M40` is marked done and `→ current` returns to `M37`**, whose file goes
back to `in-progress` and whose criteria are untouched.

## Decisions taken

ADR 0037 records the route pair and the action they ask. `docs/traps.md` 107 and
`EhSurveys.Web.Router`'s own documentation carry the second finding.

- **The reserved decision went to `{:edit_definition, slug}`, and the evidence
  was two functions above the new ones.** `Authoring.delete_definition/3`
  already asks it: removing a draft is spelled "may change this form", and a
  read is strictly less than a removal. An eleventh action would have moved a
  counted claim and, because authorization fails closed, made **every** host
  refuse definition reads on the day they upgraded until they wrote a clause.
  ADR 0023 paid that price once, deliberately, for erasure.

- **The cheap authorisation is safe because of `M39`.** A client that only
  renders a form does not need these routes: it opens a fill and reads the
  descriptor, which carries each field type's `config` only since last
  milestone. Before that, granting edit rights to render would have been the
  only way, and the decision would have had to go the other way. The two
  records are joined and ADR 0037 says so.

- **Declaration order is part of the decision.** `Plug.Router` matches in
  order, so `/definitions/:slug/:version` sits **after** `submissions`,
  `answers` and `tally`. Above them it answers `/definitions/x/tally` with a
  `422` about `"tally"` not being a positive integer — a failure that looks
  like a validation bug in a route that is working perfectly. There is a test
  that asks for all three.

- **Criterion 7 was written wrong, and CodeRabbit caught it.** It asked for the
  `Plug.Parsers` finding to be *"demonstrated rather than asserted"*, naming
  `examples/studio`'s endpoint as the reference — which is **`M37`'s artifact**,
  and `M37` is blocked on this milestone. Two of its three halves are met: trap
  107 and the section in `EhSurveys.Web.Router`'s moduledoc. The demonstration
  is not, and cannot be without a circular dependency.

  So the status is qualified rather than clean — `done, demonstration
  outstanding`, the shape `M34` uses for a publication nobody has run. What is
  outstanding is a host that actually skips the parsers for the forwarded path,
  and it lands with `M37`. The mistake was mine and is worth naming precisely:
  **a criterion may not take its evidence from a milestone that depends on it.**
  A reservation exists to stop criteria being softened later; it does nothing
  about a criterion that was unmeetable when written.

### What the reviews changed

`/code-review high` found three, all in code written in the same session and
none visible to a gate:

- **A documented error tuple that does not exist.**
  `fetch_published_definition/2` said a draft-only slug answers
  `{:not_found, :definition}`. The store answers the bare atom `:not_found` and
  `unwrap/2` passes it through, so a host matching the documented shape would
  have written a clause that never fires. This is the defect class `CLAUDE.md`
  names in its review step, found in the first function written after reading
  that sentence.
- **The parser warning was a `#` comment**, between `init/1` and `call/2`,
  which is stripped from the compiled module and never reaches hexdocs — where
  a host mounting the router actually reads. Criterion 7 asked for the router's
  *documentation*; it is now a section of the moduledoc.
- **That warning cited `examples/studio`**, which this commit does not contain:
  `M37` is paused and the directory is not in the tree. Trap 106 exactly, in a
  file no gate reads, a day after the trap was written.

CodeRabbit, over the same range, found five and none of them repeated the local
review — the fifth consecutive milestone at which that has held. Its best was
about a **claim** rather than about code, which is the fifth consecutive
milestone at which *that* has held: it read criterion 7 against what the commit
actually contains and said the milestone was not done. The other four were
tests and a table:

- **The routes table in the router's moduledoc did not list the two new
  routes.** The canonical list a host reads, and I added routes without adding
  rows — the same defect as writing the parser warning where hexdocs cannot
  reach it, one layer up.
- **The published read was never tested against a newer draft.** The test
  published version 1 and read it back, which also passes for a route that
  simply answers the highest version there is. A version 2 in progress beside a
  published version 1 is the case the route exists for, and it is now the test.
- **No behavioural parity test for the two new reads**, only the vocabulary
  list. `parity_test.exs` now compares both HTTP reads against the `Authoring`
  functions, including that the unversioned read does not answer the draft.
- **The host-type config was checked one key at a time.** A read returning only
  the keys this library knows would have passed an `allow_other` assertion and
  dropped everything else. Compared whole now.

### The qualifier, lifted

`M40` closed as `done, demonstration outstanding` because criterion 7 asked for
the `Plug.Parsers` finding to be *demonstrated rather than asserted* in
`examples/studio`, and `examples/studio` did not exist. `M37` closed it; this is
the decision that the criterion is now met, taken deliberately rather than by
letting the qualifier lapse.

`StudioWeb.Endpoint` runs `Plug.Parsers` for the host's own routes and skips it
for the forwarded path, which is exactly the host the criterion described. That
much could be established by reading, and reading is what the criterion refused:
*demonstrated rather than asserted.*

So it was tested by breaking it. With the skipping clause deleted — parsers
running in front of the forwarded router, which is what a stock Phoenix endpoint
does — `mix demo` fails at its **first** check:

    create: 422, publish: 404
    ** (RuntimeError) check failed: a draft may be saved at :signed with no
       signature question
      expected: 201
      actual:   422

That is the symptom this milestone predicted, reached from the other end: a
`422` about a request that carried a body. With the clause restored the demo is
green on 22 checks.

The demonstration is therefore **executed rather than present**. `Studio.Client`
uses `:httpc` over a real socket, so the authoring half genuinely traverses the
endpoint, and `scripts/examples.sh` runs `mix demo` on every push — so a host
that quietly stopped skipping the parsers turns the gate red. That is a stronger
position than criterion 7 asked for, which wanted a reference a reader could
copy.

What does not change: `docs/traps.md` 107 and the section in
`EhSurveys.Web.Router`'s moduledoc were already the other two halves, and the
lesson recorded when the qualifier was added stands as written — **a criterion
may not take its evidence from a milestone that depends on it.** The qualifier
was the right answer at the time; this is the event it was waiting for.
