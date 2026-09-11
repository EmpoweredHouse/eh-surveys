# 0032 — An example is a host, not a package

Date: 2026-09-11 · Status: accepted · Records what `examples/` is, what it may
cost, and what may depend on it · Extends ADR 0016 · Concerns `M31`

## Context

`examples/` now holds four Mix projects. Two of them declare Phoenix, LiveView,
Bandit, Ecto and a PostgreSQL driver, inside a repository whose central published
claim is that its core has **zero runtime dependencies at every assurance
level**. Somebody will notice that and be right to ask.

ADR 0016 already decided the substance. It retired five milestones and moved
three of them here — the session process, the signature pad and the reference
LiveView — on the grounds that each is something the third consumer needs in
order to *build their product* rather than to *use the library*. What it did not
write down is what that makes `examples/`: a directory with a name, or a thing
with rules.

The difference is not academic. The reservation for `M31` named the risk in one
sentence: *the risk is that an example quietly becomes the thing ADR 0016
refused to ship — a component library with a compatibility promise, wearing a
directory name.* That is not a hypothetical failure mode; it is the ordinary
one. An example gets copied, somebody improves it, somebody else wants the
improvement, and the cheapest way to share it is a package. Each of those steps
is reasonable and the end of them is `eh_surveys_liveview` with a version
matrix.

So the rules go here, where somebody adding a fifth example has to argue against
a record rather than against a directory listing.

## Decision

**An example is a host.** It is what a consumer's own application looks like,
written small: it starts its own supervision tree, owns its own Repo, mounts its
own endpoint, configures its own authorisation and holds its own opinion about
markup. Every one of those is something `docs/design.md` §0 says stays the
host's, and an example is where they become visible instead of described.

Five rules follow, and the gate in `scripts/examples.sh` reads three of them.

**1. Nothing under `examples/` is published.** No `package:` key in any
`mix.exs`, checked. Publishing is what creates a compatibility promise, and the
whole argument for the LiveView reference living here rather than in
`packages/eh_surveys_liveview` is that it carries none.

**2. Nothing in `packages/` may depend on `examples/`.** Checked: every `path:`
dependency in every package must resolve inside `packages/`, and no package's
source may name an example's module. This was a `CLAUDE.md` invariant held by
everybody remembering it until `M31`, which is the invariant `M31` was most
likely to break.

**3. An example may cost whatever a host costs.** Phoenix, LiveView, Bandit,
Ecto, a database, a supervision tree, a port. None of that reaches
`packages/`, `core-only.sh` is unaffected, and a dependency here buys a reader a
copy-and-paste rather than the project a version matrix. What it may *not*
acquire is a runtime **outside the BEAM** — a browser, `wkhtmltopdf`, a bundler
that downloads a binary — which is the rule ADR 0016 retired `M24` with and
which applies to the build regardless of which directory it is in.

**4. An example may be deleted.** No deprecation, no migration note, no
changelog entry. It is the only part of this repository that may go without
ceremony, and that is a deliberate property rather than neglect: the moment
deleting one would break somebody, rule 1 has already been broken.

**5. An example is run, not read.** `scripts/examples.sh` executes the literal
command each example's README tells a reader to type, and each demo checks its
own claims and exits non-zero when one does not hold. `M31` records why the
alternatives were rejected: a suite proves the code a suite calls, a smoke run
proves a process started, an assertion on stdout proves a string was printed,
and none of them proves the command does what the document says.

## What this does not decide

**Whether an example is correct Elixir for its own purpose.** Credo, Dialyzer
and coverage are not gates on `examples/`, and `M31` argues why. Coverage is
meaningless where the demo *is* the exercise. Dialyzer would want a PLT per
example, keyed on the core's sources, to type-check code that no other code
calls. Credo enforces the conventions of a codebase somebody maintains, and an
example is read once, by a stranger, in one pass. `mix format
--check-formatted` and `mix compile --warnings-as-errors` are gates, because an
example that compiles with a warning is an example teaching the warning.

**How many examples there should be.** Four, named by `examples/README.md`
before any of them existed. A fifth is a decision somebody takes in writing, and
the reason to be slow about it is in ADR 0016's own history: this plan grew by
absorbing one more obviously-right thing at a time.

## Consequences

`CLAUDE.md`'s invariant about `packages/` and `examples/` is now read by a
script rather than by whoever remembers it, and the `examples` job is the
twelfth in CI.

`README.md`'s "What is not here, deliberately" and `docs/design.md` §6 both
already promised that a LiveView reference implementation lives in `examples/`
and is copied rather than depended on. Both sentences were false from the day
they were written until `M31` landed. They are true now, which is the point of
an example being executed: a claim in a document that nothing runs is a claim
that has already drifted.

One thing found by writing an example rather than by reading the code is worth
recording as evidence that this is the shape of value examples have.
`EhSurveys.Web.Router`'s own documentation showed a host mounting it with
`Plug.Router`'s `forward/2`; that macro calls the target's `init/1` at compile
time and stores the result in a module attribute, and
`EhSurveys.Web.Options.validate!/1` returned an anonymous function in it — so
the documented mount did not compile. Ninety-five tests missed it because every
one of them mounts the way a test mounts. The suite proves the router; only a
host proves the mount.
