# M52 — A host can resolve the store, and a host whose truth is a log knows what to keep

Phase: 8 · Estimate: 1d · Status: in-progress · Depends on: M17 for the store,
M20 for erasure, M32 for the guide ladder

> Asked for by a host about to adopt the library: an application whose source
> of truth is an append-only event log, with its own Ecto and Postgrex already
> locked. Two things stood between it and `EhSurveys.Postgres.Store`, and
> neither is a feature.

## The gap, measured on 2026-12-01

**The store cannot be resolved beside a current Ecto.** `eh_surveys_postgres`
declares `{:ecto_sql, "~> 3.13.0"}` and `{:postgrex, "~> 0.21.0"}` — a patch
line each. A host whose lock already holds `ecto_sql` 3.14 and `postgrex` 0.22,
which is what a Phoenix application generated this autumn holds, cannot add the
package at all: the resolver has no version both sides accept, and the host's
only moves are to downgrade its own database driver or to fork this one.

And the line the pin holds a host to is not a safe one to be held to. Resolved
today, `~> 3.13.0` and `~> 0.21.0` land on `ecto` 3.13.6 and `postgrex` 0.21.1,
and `mix deps.get` reports advisories against both — two of them `HIGH`
(EEF-CVE-2026-118391 in `ecto`, EEF-CVE-2026-32687 in `postgrex`). A host
whose own gate audits its lock would be refused by that gate for adopting this
package.

ADR 0025 says the pin "can stay tight without much risk", because the
dependency is three call sites wide. That is an argument about the cost of an
upgrade to *this* tree, and it is right about that. It did not count the cost
to a host, which is a resolver that cannot finish.

**A host whose truth is a log has no guide.** The four guides assume the store
is where a host looks things up. A host that records every business fact as an
event in an append-only log has three questions none of them answers, and
each has an answer already in the tree, spread across records written for
other reasons:

- which results of a fill become the host's own facts, and which stay in the
  store (ADR 0014, ADR 0028's "the bundle is not a second source of truth");
- where the withdrawal of a sealed record lives — `EhSurveys.Policy.withdraw/2`
  returns a `EhSurveys.Policy.Withdrawal` from `:sealed` up and **no `Store`
  callback persists it**, so somebody has to, and `EhSurveys.Policy.review/3`
  answers that a withdrawn consent still holds unless it is handed back;
- what erasure means when the host's own log cannot forget either (ADR 0022's
  unlinking, and what must therefore stay out of that log).

## What is settled, and is not to be reopened

**1. A range inside the major, and the floor is a tested line.** `~> 3.14` and
`~> 0.22`: every later minor of each, nothing across a major. The floor moves
up rather than staying at 3.13 and 0.21, because nothing is published, so no
consumer is lost, and a published range whose bottom is the line with the
advisories above would be a range that offers them.

**2. The package's own lock follows the range to its top.** It is what CI then
tests, and a host resolving today gets the newest the range allows. The floor
is tested once by hand, at the versions the adopting host locks, and this file
records the result.

**3. The guide is a guide, with no new API.** ADR 0016's second test: a host
needs this to *build its product*, not to *use the library* — the library
already returns everything the guide tells a host to keep. Its `elixir` blocks
run against the core alone, like every guide's.

**4. Neutral.** The guide names no host, no domain and no product. "A host
whose source of truth is an event log" is the whole of the description.

**5. No publication and no change to versions.** The four packages stay at
`0.1.0`, and `M34`'s one command stays the maintainer's.

## Definition of done

Written before any of the code, in a commit touching this file and
`IMPLEMENTATION.md` alone.

**1. The requirements are `~> 3.14` and `~> 0.22`,** and
`packages/eh_surveys_postgres/mix.lock` is the newest they resolve.

**2. The package's gates are green against that lock**, locally on the CI's
1.18/27 leg, and `./scripts/postgres.sh` with it.

**3. The floor is proved, not assumed.** The package's suite is run once with
its lock forced to `ecto_sql` 3.14.0 and `postgrex` 0.22.4, and this file
records what it said. The forced lock is thrown away.

**4. `guides/an-event-log-host.md` exists and answers the three questions
above**, each answer citing the record it comes from rather than restating
its argument. At least one executed block shows a sealed withdrawal being
handed back to `Policy.review/3`, because that is the one a host gets wrong by
default.

**5. The guide is wired where a guide is wired:** `scripts/guides.sh`'s list
with a floor and a ceiling, the counted claims `docs.sh` checks, `README.md`'s
list, and the core's `mix docs` extras.

**6. Every gate under `CLAUDE.md`'s "Closing a milestone" is green**, with
any gate that could not be run here named as such, and why.

## Decisions taken

**The floor was run, not assumed (criterion 3).** With the lock forced to
`ecto_sql` 3.14.0, `ecto` 3.14.3 and `postgrex` 0.22.4, the package's suite
said `190 passed (3 doctests, 187 tests)`. The forced lock was thrown away.
At the top of the range — `ecto_sql` 3.15.0, `postgrex` 0.23.0, `decimal`
3.2.0 — `./scripts/postgres.sh` was green, coverage 96.6% against the floor of
96.

**Where it was run.** The floor and the top were both run on Elixir 1.20 / OTP
28, which is newer than any CI leg and is what the adopting host builds with;
the rest of the gates on the CI's 1.18 / 27 leg, in a container. On 1.20 the
core's own build is refused by its `warnings_as_errors` — type warnings in
`EhSurveys.Store.Conformance` — while the same code compiles as a dependency,
where Mix does not apply the flag. That is outside this milestone and is
recorded here so the next one does not rediscover it.

**A git dependency on an optional package needs the core declared beside it.**
`eh_surveys_postgres` names the core by `path: "../eh_surveys"`, which a
`sparse:` checkout of the one package does not contain, so `mix deps.get`
answers that the dependency is not available. Declaring the core too, from the
same repository and ref with `override: true`, resolves and compiles. Not
changed here: nothing is published, and `M34`'s `EH_SURVEYS_PUBLISH` is what
replaces the path at publication.

**Three sentences said the store persists a sealed withdrawal, and none does.**
`EhSurveys.Policy.review/3`'s `:withdrawal` option, `withdraw/2`'s summary and
`EhSurveys.Policy.Withdrawal`'s moduledoc each promised it for `M17`, which
shipped `withdraw_submission/2` as the `:plain` half only. They now say the
host keeps it, which is what the guide's fourth criterion rests on. The
moduledoc's claim that a digest "is not usefully personal data", which ADR
0022 corrected for the tombstone, is left as it is: it was not asked for.

**CI on the branch, job by job: fifteen of fifteen green** (`./scripts/ci.sh
library-host-guide`, run 46808401561), including `postgres 16 (elixir 1.16)`
against the new lock.

**CodeRabbit, five findings, all fixed.** Two of them were the milestone
arguing against itself, and are the reason criterion 1 is now met more
strictly than it was written:

- *The ranges still offered the advisories.* `~> 3.14` admits `ecto_sql`
  3.14.0, which accepts any `ecto` 3.14.x, and `ecto` before 3.14.3 carries
  EEF-CVE-2026-118391; `~> 0.22` admits `postgrex` 0.22.0 to 0.22.3, which
  carry EEF-CVE-2026-32687, EEF-CVE-2026-58225 or EEF-CVE-2026-66838. Settled
  point 1 says a published range must not offer them, so the package now also
  declares `{:ecto, "~> 3.14 and >= 3.14.3"}` — for its floor alone, nothing
  calls it — and `{:postgrex, "~> 0.22 and >= 0.22.4"}`. CodeRabbit proposed
  0.22.3 for the second; forced to it, `mix deps.get` still reported
  EEF-CVE-2026-66838, so the floor is the next patch. Forced to exactly
  `ecto_sql` 3.14.0, `ecto` 3.14.3 and `postgrex` 0.22.4, `mix deps.get`
  reports no advisory and the suite says `190 passed`; the forced lock was
  thrown away. The lock itself does not change.
- *The guide promised a crash it does not deliver.* `Policy.review/3` accepts a
  withdrawal matching the record by id **or** by digest, so a wrong id with the
  right digest reviews as `:withdrawn`. The guide now says so, and tells a host
  that wants both to agree to check both itself.
- *A failed append after a withdrawal had no recovery.* At `:plain` a retried
  `withdraw_submission/2` answers a validation error, which for a retry means
  the first call went through; from `:sealed` up the fact is the only
  persistence there is. The guide now says a withdrawal counts once its fact is
  appended, and how each level recovers.
- *`ground` goes into a log that cannot forget.* The guide now says it is a
  reason in the host's own vocabulary, never the person's words.

**`/code-review` over the range, two findings, both fixed.**

- *The three examples that use the store kept their old locks.*
  `examples/headless`, `kiosk` and `studio` depend on the package by path, and
  their committed locks still held `ecto_sql` 3.13.5, `ecto` 3.13.6,
  `postgrex` 0.21.1 and `decimal` 2.4.1 — which the new requirements refuse,
  so `mix deps.get --check-locked` failed in each. CI stayed green because
  `scripts/examples.sh` runs `mix deps.get` first and re-resolves. The database
  chain in each lock is updated to the package's own versions, and nothing
  else. The same `mix deps.get` reports advisories against the examples' web
  dependencies (`phoenix`, `phoenix_live_view`, `phoenix_html`, `plug`,
  `plug_crypto`, `bandit`, `lazy_html`); those are not this milestone's and
  are left as they are.
- *A fourth copy of the stale sentence.* `EhSurveys.Store.withdraw_submission/2`'s
  documentation also said `Policy.withdraw/2` leaves persisting to the store. It
  now says the callback persists only the `:plain` shape and the host keeps the
  sealed one — so the paragraph above should have said four sentences, not
  three.

**CodeRabbit's second pass, over the two fix commits: two findings and one
note, all on the same paragraph, all fixed by reversing it.** The first pass's
fix said "store first, then the fact" for a withdrawal too, and recovered a
failed append by reading the store back. Neither holds: `withdraw_submission/2`
keeps only the state, so a store written before a lost append leaves a
withdrawn row without its ground or its moment; and an append that times out
may have committed, so "take the request again" can record one withdrawal
twice. The guide now puts the withdrawal fact first — it carries everything,
and the `:plain` store state follows from it and may be repeated — and keys
the fact by the record's id, or reads the log before appending again. The
reason the two orders differ is stated beside them: a fill's fact names bytes
that must exist first; a withdrawal's fact is the whole of the withdrawal.

A third pass found the remaining hole in that fix: "read the log before
appending again" is not deduplication while the first append may still be in
flight. The guide now requires the log to refuse the second append — a key it
enforces, or an atomic check such as an expected stream version.

Nothing is owed by a review any more.
