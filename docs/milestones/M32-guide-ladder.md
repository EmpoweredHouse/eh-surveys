# M32 — The guide ladder

Phase: 8 · Estimate: 2d · Status: done · Depends on: M31

> This file is a **reservation**, not a work order, and it is written the way
> `M21`'s, `M22`'s, `M26`'s, `M29`'s, `M30`'s and `M31`'s were: the constraints
> that are already settled are recorded, so that the work order written when the
> work starts inherits them rather than rediscovering them. Whoever starts `M32`
> writes the rest, and `CLAUDE.md`'s rule applies — if these reads are not enough
> to begin, fixing this file is the first task. The Definition of done is
> written **before** any of the milestone's content, in its own commit.
>
> Every reservation so far has missed one argument that turned out to matter.
> `M22` missed which action an export asks, `M26` its second carry gate, `M29`
> where the request bytes are posted, `M30` that a gate resting on a missing
> contract checks nothing, `M31` that the invariant it was most likely to break
> was enforced by nobody. Expect one here too.
>
> Everything from "What the milestone builds" down was written when the work
> began; everything above it is the reservation, unchanged.
>
> **The one it missed** is that it treats "where guides live, and whether
> `ex_doc` publishes them" as a decision with consequences for `M34`, without
> noticing that the core's `mix.exs` already lists `CHANGELOG.md` in its
> `package` files and no such file exists. Whatever `M32` adds to that list, the
> list is already wrong, and `mix hex.build` is where somebody finds out.

## Goal

The guides: what a host reads that is neither the specification, the design
reference, an ADR nor an example. `docs/design.md` and ADR 0016 both promise
them by name, in five places, and none of them exists.

## Read first

ADR 0016 — the second test it added is what makes a guide a category at all:
*does the third consumer need this to **use** the library, or to **build their
product**? If the second, it is an example or a guide.* `M31` answered the
first half of that sentence and ADR 0032 wrote down what an example is; this
milestone answers the second half.

Then ADR 0032 in full, because most of its five rules have a guide-shaped
counterpart and one of them does not, which is the interesting part: an example
is **run**, and prose cannot be.

Then the five places that already promise a guide, because each is a
commitment somebody made and a sentence a reader may already have believed:

* `docs/design.md` §1.3 — retroactive sealing is impossible, "and that belongs
  in the getting-started guide, not a footnote, because it looks reversible and
  is not".
* `docs/design.md` §6 — the same non-goal, pointing at the same guide.
* ADR 0016 on `M24` — a host that runs jobs already has a queue, a retry policy
  and observability; verification is paged and parallel in the core and is
  called from the host's worker. "What remains is a guide."
* ADR 0016 on `M24`'s other half — a PDF is a derived view, like a CSV shape.
  Whatever tells a host how to produce one is a guide.
* ADR 0031 §5 — the question it handed forward, quoted under "What this
  milestone is also for" below.

And `examples/README.md`, which is the shape a guide is competing with: four
directories a reader can run. A guide that says what an example already shows,
less precisely and with nothing checking it, is worse than no guide.

## What is already settled, and is not to be reopened

**A guide is not a package and not a feature.** ADR 0016 retired `M24` and part
of `M27` into this category, and the point of the category is that it costs
nothing to be wrong in: no compatibility promise, no version matrix, no
dependency. The moment a guide would be easier if the library grew a function,
that is a decision for an ADR and not a paragraph.

**The library still starts nothing.** A guide about background verification
describes calling `EhSurveys.Verification` from the host's own worker. It does
not introduce a worker, a queue, a retry policy or a scheduler, and a guide that
recommends a particular job library is making a product decision on a host's
behalf.

**No PDF backend arrives by the back door.** ADR 0016 retired it because it needs
a runtime outside the BEAM, and that is as true of a guide's example code as of
a package. A guide may say *what a derived view is and what it may not claim*;
it may not ship a renderer or tell a reader to install a browser.

**`README.md`, `LEGAL.md`, `CONTRIBUTING.md` and the ADR set are `M33`'s.**
`IMPLEMENTATION.md` says so. A guide that grows into the legal document is two
milestones doing one job, and the boundary is worth stating before either
starts.

**Guides are English, like everything else in the repository**, and the
neutrality gate reads them: it walks `git ls-files`, so a new directory is
covered the day it is added and needs no change to the script.

## What this milestone is also for

ADR 0031 §5 left a question that only guides or examples can answer, and left it
deliberately short of evidence:

> Worth revisiting when there is a consumer. If `M31`'s examples or `M32`'s
> guides find that every host writes the same three lines to attach a token to
> an export, that is evidence for a `bundle/2` — and evidence is what this
> decision is currently short of.

`M31` did not find it, because no example stamps. If `M32` writes those three
lines more than once, that is the evidence, and it belongs in this milestone's
"Decisions taken" whichever way it comes out — including "written twice and it
was fine".

## The decisions this milestone must not make by accident

**Whether a guide's code is executed, and how.** This is the one that decides
whether the milestone is worth doing. `M31`'s whole discipline was that an
example is **run**, not read, on the grounds that a claim nothing runs has
already drifted — and every word of that argument applies to a code block in a
guide, which is prose and cannot be run. Three answers are available and they
are not equally good: extract every block into something the gate compiles and
runs; carry no code at all and point at `examples/` for it; or carry code and
check nothing, which is the answer nobody chooses and everybody ends up with.

**Which rungs the ladder has, and how many.** The milestone is called "the guide
ladder" and nothing anywhere says what is on it. Two days is three or four short
documents; the way this plan has grown is by absorbing one more obviously-right
thing at a time, and a guide set is unusually easy to grow that way because
every omission looks like a gap.

**Whether the assurance ladder's "what a level does not prove" is a guide.** It
is the most guide-shaped thing in the project — it exists to stop somebody
relying on a rung for something it does not carry — and it currently lives in
`README.md` and `docs/design.md` §1.1, with `LEGAL.md` reserved for `M33`.
Three places is already one too many. Deciding which of them owns it is this
milestone's, because writing a fourth is the drift.

**Where guides live, and whether `ex_doc` publishes them.** `docs/` holds design
intent, ADRs and milestone files, none of which is written for a host. A guide
is, and the core's `docs/` configuration currently lists one extra. Putting
guides where hex.pm will render them is a decision with consequences for `M34`.

## What the milestone builds, and where each piece lives

Four guides, in `guides/` at the repository root — not in `docs/`, which holds
this project's reasoning about itself and is written for whoever maintains it. A
guide is written for a host, so it sits where a host looks and where `ex_doc`
can render it onto hex.pm.

**`guides/getting-started.md`** — install, author a definition, publish it, fill
it in, read the answers back, and stop. It carries the sentence
`docs/design.md` §1.3 promised it would, in its own section rather than a
footnote: **retroactive sealing is impossible**, because you cannot digest bytes
you never canonicalised, and it looks reversible and is not.

**`guides/choosing-a-level.md`** — the decision a host makes once per definition
and lives with forever. What each rung costs, what it needs configured, what it
proves, and what it does **not**. It restates neither `README.md`'s table nor
`docs/design.md` §1.1's; it answers the question those two leave: *given all
that, which one do I declare, and what do I have to do about it?*

**`guides/running-verification.md`** — the half of `M24` ADR 0016 left as a
guide. `EhSurveys.Verification` is paged, parallel and pure, and it is called
from the host's own worker. The guide says how to page it, what a verdict's five
answers mean, what a sweep deliberately does not return, and why there is no
scheduler here. It recommends no job library.

**`guides/producing-a-document.md`** — the other half. A rendered document is a
derived view, like a CSV shape, and is a product decision. The guide says what a
derived view may claim and what it may not, points at the twenty-four lines in
`examples/plain` as the starting point, and says plainly why no PDF backend
ships: it needs a runtime outside the BEAM, and the moment the library owns one,
every consumer maintains it.

**`scripts/guides.sh`** — the gate. **`.github/workflows/ci.yml`** gains a
thirteenth job. `packages/eh_surveys/mix.exs` lists the guides as `ex_doc`
extras and in its `package` files, so hex.pm renders them.

## How a guide is checked, and the decision that makes this milestone worth doing

`M31` settled that an example is **run**, not read, because a claim nothing runs
has already drifted. Every word of that argument applies to a code block in a
guide — and a guide is prose, which cannot be run. The reservation named three
answers; this is the one taken and why the other two were not.

**Every `elixir` block in a guide is extracted, in order, and executed.**
`scripts/guides.sh` concatenates each guide's `elixir` fences into one script and
runs it with `mix run` from `packages/eh_surveys` at `MIX_ENV=test`. That is the
whole environment a guide gets: the core, with no optional package present, plus
the in-memory store the core's own test support carries. A guide that cannot be
written against that is a guide about somebody's deployment rather than about
the library, and `examples/headless` is where that already is.

**A block is self-checking, in the guide, in front of the reader.** The blocks
use pattern matching against the shapes the library actually returns —
`{:ok, published, []} = Definition.publish(draft)` — so a block that stops being
true raises with a `MatchError` naming the line, and the assertion is the same
text a reader copies. There is no separate expectation file, because a guide
whose truth lives somewhere else is a guide that can be edited into a lie.

**A block that is not executed says so, and the gate counts them.** Fences in
any other language — `bash`, `sql`, `text` — are not run, which is right, and
are counted against a ceiling per guide. This is `M29`'s trap 57 and `M31`'s
marker line a third time: prose can quietly relabel an `elixir` block as `text`
and nothing would notice unless something counts.

**Rejected: carrying no code and pointing at `examples/`.** A getting-started
guide with no code is not a getting-started guide, and the failure it avoids —
untested code in prose — is avoidable by running the code instead.

**Rejected: carrying code and checking nothing.** Nobody chooses this and
everybody ends up with it. It is what `examples/README.md` was for four
milestones.

## The decisions the reservation reserved, taken here

**Which rungs the ladder has: four, and they are named above.** Each corresponds
to a promise already made in `docs/design.md` or ADR 0016. No guide is written
because a topic exists; the test is whether some sentence in the repository
already tells a reader a guide covers it.

**Where "what a level does not prove" lives: in three places, and three is the
ceiling.** `README.md`'s table is the shortest form and its audience is somebody
deciding whether to keep reading. `docs/design.md` §1.1 is design intent and is
the source the others derive from. `guides/choosing-a-level.md` is the
operational form and **restates neither** — it answers what to do about them.
`M33`'s `LEGAL.md` points at the guide rather than writing a fourth, and this
milestone writes that sentence into the guide so `M33` inherits it rather than
deciding it again.

**Guides live in `guides/` and hex renders them.** `ex_doc` `extras`, and the
`package` files list. The consequence for `M34` is that the published package
gains four files, and that it is now worth somebody running `mix hex.build`
before the day of publication — which is where the missing `CHANGELOG.md` this
reservation did not notice will surface.

## Scope

**In**: four guides; `scripts/guides.sh`; a thirteenth CI job; the `ex_doc` and
`package` changes in `packages/eh_surveys/mix.exs`; the pointers `README.md`
needs so a reader finds the guides; `IMPLEMENTATION.md`; and `M33`'s file as a
reservation.

**Out**: `README.md`'s own restructuring, `LEGAL.md`, `CONTRIBUTING.md` and the
ADR index — all `M33`'s. A fifth guide, a tutorial, a cookbook or an FAQ. Any
change to `packages/` beyond the two lines in `mix.exs`, unless a guide finds a
defect, in which case it is fixed with the finding recorded here. Any change to
`spec/`. A job library, a scheduler or a queue, named or recommended. A PDF
renderer, a browser, or any instruction to install one. A new `examples/`
directory: if a guide needs something runnable that does not fit in a fence,
that is evidence for an example and a decision for `M33` or later, not a fifth
directory added in passing.

## Definition of done

The thing this milestone must not produce is prose that repeats what an example
already shows, less precisely, with nothing checking it.

1. **The criteria were written first**, in their own commit, before any guide
   exists. Criteria 2 and 4 could otherwise be chosen to fit whatever the guides
   turned out to contain — a ceiling on unexecuted blocks is meaningless if it
   is set after counting them. A criterion the work then wanted changed is named
   under "Decisions taken", with what it was and why it moved.

2. **Every `elixir` block in every guide is executed by `scripts/guides.sh`**,
   in order, against the core alone at `MIX_ENV=test`, and a block that stops
   being true fails the build with a message naming the guide and the line.
   Confirmed to bite by breaking one on purpose.

3. **A guide's code is the code the reader copies.** No expectation file, no
   separate fixture, no block that only compiles: the assertions are pattern
   matches inside the fence, in the text.

4. **Unexecuted fences are counted against a ceiling**, per guide, in the
   script. Confirmed to bite by relabelling an `elixir` fence as `text` and
   watching the count rise past it.

5. **No guide restates the assurance table.** Three places, and
   `guides/choosing-a-level.md` is not a fourth — it carries the sentence
   `M33`'s `LEGAL.md` is meant to inherit.

6. **The core still has zero runtime dependencies and the corpus stays green.**
   `core-only.sh` is what the guides run against, so a guide reaching for an
   optional package is a red gate rather than a paragraph somebody has to
   notice.

7. **All gates green in all four packages, every script, both PostgreSQL
   versions — locally *and* in CI.** `gh run list --branch main` and `gh run
   view --json jobs`. `M31` was the milestone where CI caught a gate that passed
   locally on a warm checkout, so this criterion is not a formality twice over.
   If `neutrality` is still red because the `NEUTRALITY_DENYLIST` secret is
   empty, that is written into "Verification" rather than omitted. No
   `TODO`/`FIXME` in shipped code and no public function without documentation.

8. **`/code-review high` and CodeRabbit both answered in writing.** Every
   finding fixed or argued with under "Decisions taken". This milestone is
   almost entirely prose, and prose is where CodeRabbit's best finding has now
   landed three milestones running.

9. **`M32` is marked done, `→ current` moves to `M33`**, whose file is written
   as a reservation, and `IMPLEMENTATION.md` agrees.


## Decisions taken

### The three the reservation reserved

**A guide's code is executed, and that is what makes the milestone worth
doing.** `scripts/guides.sh` extracts every ```` ```elixir ```` fence from a
guide, in order, into one script whose **line numbers are the guide's** — every
line outside a fence becomes a blank one — and runs it. A failure at
`getting-started.md.exs:43` is at `guides/getting-started.md:43`, and a reader
does not have to count.

The assertions are pattern matches inside the fence, in the text a reader
copies. There is no expectation file and no separate fixture, because a guide
whose truth lives somewhere else is a guide that can be edited into a lie. The
two rejected answers are rejected in writing: carrying no code and pointing at
`examples/` makes a getting-started guide that does not get anybody started, and
carrying code and checking nothing is the answer nobody chooses and everybody
ends up with — it is what `examples/README.md` was for four milestones.

The gate counts **both** ways, because one number is satisfiable by cheating.
A ceiling on unexecuted blocks alone is met by deleting the code; a floor on
executed ones alone is met by moving it. Two guides sit exactly at their
ceiling, which is the discipline working rather than a coincidence. And it fails
on a compiler warning, because a `defmodule` a guide hands a reader compiles
without running its bodies, so an undefined call inside one is a *warning* and a
warning in a guide is a guide that does not work. All four checks were confirmed
to bite.

**Four rungs, each answering a promise the repository already made.**
`getting-started`, `choosing-a-level`, `running-verification` and
`producing-a-document`. No guide was written because a topic exists; the test
was whether some sentence in `docs/design.md` or ADR 0016 already told a reader
a guide covered it. `docs/design.md` §1.3's "that belongs in the
getting-started guide, not a footnote" now points at a section.

**"What a level does not prove" lives in three places, and three is the
ceiling.** `README.md`'s table is the shortest form and its audience is somebody
deciding whether to keep reading; `docs/design.md` §1.1 is design intent and is
the source; `guides/choosing-a-level.md` restates neither and answers what to do
about them. The guide carries the sentence `M33`'s `LEGAL.md` is meant to
inherit — *a legal document that needs to say any of this should point at this
section rather than restate it* — so `M33` inherits the decision instead of
taking it again.

### The criterion that moved

**The guides are `ex_doc` extras and are deliberately *not* in the core's
`package` files.** The work order said both. Hex packages only what lives under
a project root, and `guides/` is at the repository root — moving it inside
`packages/eh_surveys/` would make four repository-level documents one package's,
which is the wrong shape for documents that talk about the optional packages and
the examples. `ex_doc` reads extras from outside the project, so `mix docs`
renders them and `mix hex.publish docs` uploads them. Confirmed by building the
documentation and finding all four pages with their titles.

### What the work found

**The getting-started form draws a publication warning, and the guide reads it
out.** `waited` is `:required` and sits behind a guard, so a terminal is
reachable without it ever being asked. The first draft of the guide asserted
`[] = warnings` and failed; the alternative was to choose a form that avoids the
warning, which would have been a guide teaching a shape chosen to keep a guide
quiet. It teaches the warning instead.

**`publish/2` returns several errors that can share a key**, so
`guides/choosing-a-level.md` filters by key — `for {:assurance, error} <- errors`
— rather than reaching for `Keyword.get/2`, which answers with the first and
hides the rest. That is a trap this project has paid for before and the guide is
where a reader meets it.

**`CHANGELOG.md` is in the core's `package` files and does not exist**, and
neither does `LICENSE` at that path — the licence is at the repository root.
This reservation missed it while treating the same list as its own subject. It
is left for `M34`, which is the milestone that runs `mix hex.build`, and it is
recorded here so that it is inherited rather than rediscovered. Both options are
open: add the files, or narrow the list.

### What `/code-review high` and CodeRabbit changed

**`/code-review high` found three, and the first was a hole in the gate's
central claim.** The guides ran at `MIX_ENV=test`, which is the one environment
where the core's `elixirc_paths` also compiles `test/support` — so a guide could
have used `EhSurveys.MemoryStore` or `EhSurveys.TestDefinition`, modules that are
`@moduledoc false` and ship to nobody, and gone green while every reader got
"module is not available". Confirmed by writing that line into a guide and
watching the two environments disagree. They run in dev now, which is what a
reader's build is. The other two: the first instruction in the first guide told
a reader to add `{:eh_surveys, "~> 0.1"}` when nothing is published, and the
report literal in the verification guide did not say that `sweep/1` hands you
one and it is not something you would write.

**CodeRabbit found two, and one of them was a name this milestone had just
added.** The dependency example named a GitHub organisation that appears nowhere
else in the tree, while the core's own `@source_url` says something different —
a reader would have been sent to two different places by two documents. The
other is sharper than it looks: `CLAUDE.md`'s closing checklist names the
scripts a milestone must run and carries the sentence *"named rather than
counted, because the count was wrong the first time a script was added"*. It was
wrong again, twice — `examples.sh` from `M31` and `guides.sh` from `M32` were
both missing — so the line now says that adding a script means editing it in the
same commit. A list whose own comment records that it goes stale needs the
instruction beside it, not the observation.

### And what CI found, for the second milestone running

Neither review catches it, because both read a diff and only the repository
knows what a fresh clone looks like.

`mix run` compiles the project **and its dependencies** before evaluating a
script, and one of the core's dev dependencies emits a compiler warning while
building. The gate's `warning:` check read it as the guide's. Locally it never
appeared, because everything was already compiled.

`M31`'s gate passed locally and failed on the runner because `priv/plts`
happened to exist. This one passed locally and failed on the runner because
`_build` happened to be warm. Same trap, two milestones running, both times in a
gate whose whole job is to be unfoolable. The build is warmed once before
anything is captured and each guide runs with `--no-compile`, so the only
diagnostics in the capture are the script's own — confirmed by deleting
`_build/dev`, and both checks confirmed to still bite afterwards.

## Verification

Local, on `af75805`:

- **four guides, 25 executed `elixir` blocks and 6 left unexecuted**, every one
  of the 25 run in order against the core alone in the environment a reader
  has. `getting-started` 9 of a floor of 6; `choosing-a-level` 6 of 6;
  `running-verification` 6 of 4; `producing-a-document` 4 of 4. Unexecuted: 2, 0,
  2 and 2, against ceilings of 2, 2, 3 and 2 — two guides exactly at theirs.
- **the gate bites five ways**, each confirmed by breaking it: a block that
  stops being true, an extra unexecuted fence, a floor raised above what a guide
  has, a compiler warning, and a guide using a module that exists only in
  `:test`. It was also run with `_build/dev` deleted, which is what a fresh
  clone looks like and is what CI caught it on.
- `mix docs` renders all four guides from outside the project, with their
  titles, grouped.
- core: 321 doctests, 4 properties, 1484 tests, Dialyzer clean, credo clean,
  zero runtime dependencies. `eh_surveys_web`: 8 doctests and 98 tests.
  `eh_surveys_postgres`: 3 doctests and 177 tests on PostgreSQL 16 **and** 18.
  `eh_surveys_tsa`: 182 tests, offline, no hex dependency.
- the four examples: 88 checks and 62 tests, green on 16 and 18.
- `core-only.sh`, `conformance.sh`, `tsa.sh`, `web.sh`, `postgres.sh`,
  `examples.sh`, `guides.sh`, `vector-coverage.py --check` and scheme-only
  `neutrality.sh`: green.
- no `TODO` or `FIXME`; every public function documented.

In CI: **twelve of thirteen jobs green, and `neutrality` red.** Red for the
reason it has been red since the job was written and for nothing in this tree:
the `NEUTRALITY_DENYLIST` secret is empty, and the gate fails rather than
passing on the identifier-scheme check alone — `CLAUDE.md`'s "a gate protecting a
public repository does not pass by default". The fix is
`gh secret set NEUTRALITY_DENYLIST`. Recorded rather than omitted, because `M29`
was closed reporting every gate green while `main` was red on four jobs.
