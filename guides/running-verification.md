# Running verification

Checking that stored records still hash to their own stored digests, on a
schedule you own, from a worker you already have.

Every `elixir` block below is executed in CI against `eh_surveys` alone.

## There is no scheduler here, and that is the design

The library starts nothing: no pool, no queue, no timer, no supervisor added to
your tree. `docs/adr/0016` retired the milestone that would have shipped Oban
workers for one reason worth repeating — **a host that runs jobs already has a
queue, a retry policy and observability of its own**, and a library that brings
a second set is one you have to fight.

So what this library supplies is a function that is paged, parallel and pure
about the part that matters. Deciding when to call it, how often, what to do
with a failure and where the alert goes is yours, and you already have all four.

This guide recommends no job library. Use the one you have.

## Two questions, kept apart

`canon-v1` §8.2 forbids verifying a record against a reconstruction, and the
library obeys it in the strongest available sense.

**Does the record still hash to its digest?** This reads the **stored bytes**
and the stored digest and nothing else — no projection, no definition, no second
table. It cannot be wrong about a driver, a column type or an encoder, because
it uses none of them.

**Do the normalised rows still say what the bytes say?** A different question,
answered by rebuilding the record and re-encoding its projection.

Collapsing the two produces a false *fine* in exactly the case worth catching —
somebody replaced the bytes and left the tables alone — and a false *broken*
when a release meets a canon version it cannot encode. Kept apart, a
disagreement tells you which half disagreed.

## The five answers, and what each one means

`EhSurveys.Verification.check/1` is pure: hand it a seal, get one of five
answers. Nothing else in this file needs a database, which is why all of it runs
here.

```elixir
alias EhSurveys.{Integrity, Verification}
alias EhSurveys.Verification.{Report, Seal, Verdict}

bytes = ~s({"canon":"canon-v1"})

sound = %Seal{
  id: "record_1",
  assurance: :sealed,
  canon_version: "canon-v1",
  digest: Integrity.digest(bytes),
  bytes: bytes
}

:ok = Verification.check(sound)
```

**`:ok`** — the bytes hash to the digest. This is the answer you want and the
only one that needs no decision.

```elixir
:digest_mismatch = Verification.check(%{sound | bytes: "something else"})
```

**`:digest_mismatch`** — the record is broken. This is the one that means
something is wrong: either the bytes were altered or the digest was. Nothing
about it is recoverable by re-running the check, so treat it as an incident and
not as a retry.

```elixir
:not_sealed = Verification.check(%Seal{id: "record_2", assurance: :plain, canon_version: "canon-v1"})
```

**`:not_sealed`** — a `:plain` record, which has no bytes to check. This is what
`:plain` promises rather than a failure, and a sweep counts it separately so a
dashboard does not read "half our records fail verification" over a design
decision.

```elixir
:incomplete = Verification.check(%Seal{id: "record_3", assurance: :sealed, canon_version: "canon-v1"})

:incomplete =
  Verification.check(%Seal{
    id: "record_4",
    assurance: :sealed,
    canon_version: "canon-v1",
    digest: Integrity.digest(bytes)
  })
```

**`:incomplete`** — a record that should carry bytes and a digest and does not,
or carries one without the other. Storage lost half of something, and it is a
different incident from a mismatch: nothing was altered, something is missing.

```elixir
:unknown_algorithm =
  Verification.check(%{sound | digest: "blake3:" <> String.duplicate("0", 64)})
```

**`:unknown_algorithm`** — a record written under a digest algorithm this
release cannot compute. `canon-v1` §7.5 makes adding one **additive**, so an
older release will meet one, and calling that corruption would start an incident
over a record that is fine. Upgrade and re-run; do not page anybody.

Four of the five are answers rather than alarms, and telling them apart is most
of what running a sweep is for.

## A sweep, from your own worker

```elixir illustrative
defmodule MyApp.VerificationJob do
  # Whatever your queue calls this. The library supplies no behaviour to
  # implement and no module to `use`.
  def run do
    {:ok, report} =
      EhSurveys.Verification.sweep(
        store: MyApp.Surveys.Store,
        repo: MyApp.Repo,
        prefix: "public",
        page: 500,
        concurrency: System.schedulers_online(),
        limit: 50_000
      )

    MyApp.Telemetry.record(report)

    for verdict <- report.failures do
      MyApp.Alerts.raise(verdict.id, verdict.seal, verdict.projection)
    end

    report.last_id
  end
end
```

That block is not executed here, because it needs a store and this guide runs
against a package that has none. `examples/headless` is the same call against a
real database, and it **is** executed.

Four things about it are worth saying out loud.

**A failing record is not an error.** `sweep/1` answers `{:ok, report}` with the
failures inside it, because a sweep that stopped at the first bad record would
tell you about one of them. `{:error, _}` means the store could not be read at
all.

**Paging is keyset, and `last_id` is how you resume.** A sweep that stopped
halfway can start again from where it got to, and it holds no transaction open
while it hashes. That is deliberate: a lazy cursor whose validity depends on an
open transaction is not a shape two unrelated store implementations can both
satisfy.

**`concurrency` is real.** Digest verification is embarrassingly parallel, and
the work is chunked over schedulers rather than looped. This is the platform's
actual advantage rather than a slogan about it — but it is your machine, so the
number is yours.

**It asks nobody.** A sweep names no fill and no actor, so there is nothing to
authorise about. What buys that is a constraint rather than an oversight: **no
answer value, no canonical byte and no projection leaves a sweep.** The bytes
are read, hashed and discarded inside it, and a verdict carries an id, a level
and two answers — which is exactly what a dashboard needs and nothing a health
answer would leak into a log line.

## Reading a report

`sweep/1` hands you one of these; the literal below exists so this guide can
show the shape without a database, and is not something you would write.

```elixir
report = %Report{
  checked: 1_000,
  verified: 940,
  not_sealed: 58,
  unchecked: 0,
  failures: [
    %Verdict{id: "record_9", assurance: :sealed, seal: :digest_mismatch, projection: :not_checked}
  ],
  last_id: "record_1000"
}

1 = Report.failed(report)
false = Verdict.ok?(hd(report.failures))
```

`checked` is how many records the sweep looked at; `verified` how many answered
`:ok`; `not_sealed` how many had nothing to check because of their level; and
`unchecked` how many this release could not compute a digest for. A dashboard
that adds the last two to the failures is a dashboard that pages somebody about
a design decision.

## Verifying one record you are holding

Do not use a sweep for this.

```elixir illustrative
{:ok, record} = EhSurveys.Results.submission(id, store: MyApp.Surveys.Store, context: conn)
:ok = EhSurveys.Submission.verify(record)
```

A caller holding a record already holds every fact a verification reports, so
`verify/1` asks nobody — getting the record past `{:read, id}` was the
authorisation. Verifying one *named* record through a sweep is deliberately not
offered, because that is a read of one record wearing a sweep's clothes and it
would slip past the door.

## How often

The library has no opinion and neither should a guide, but the shape of the
question is worth stating: a digest catches a change that has already happened,
so the interval you choose is the longest you are willing to have not noticed.
Nightly over a keyset page is cheap; over millions of records, resume from
`last_id` and spread it.

What a sweep cannot do is tell you *when* something changed. If that matters,
you want `guides/choosing-a-level.md` and the rung above the free ones.
