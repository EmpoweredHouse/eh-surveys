# 0017 — A tally is not an analytics engine

Date: 2026-09-09 · Status: accepted · Amends `docs/design.md` §2.7 · Concerns `M35`

## Context

ADR 0016 stated this library's purpose positively, and one of the things it is
for is reading the answers back. §2.7 then excluded "aggregation beyond count",
and `M35`'s work order inherited that exclusion.

The two do not fit together. Collecting answers in order to hand back one page of
rows at a time is not what a survey is for: the first question anyone asks of a
completed survey is *how many, and how many chose what*. A library that answers
the first half of that question and refuses the second has drawn its boundary
through the middle of one question.

It also draws it in the exact place §2.7 exists to protect. That section's own
reason for existing is that "a host left to write its own aggregate queries will
get the superseded-record rule wrong" — a correction writes a *new* submission
(§2.3), so a naive count double-counts every corrected response. That risk is
highest in an aggregate and lowest in a single record. The exclusion was
therefore backwards: it withheld precisely the result where getting supersession
wrong produces a number that is plausible and that nobody checks.

## The decision

`Results` gains one function.

```elixir
Results.tally(slug, filters, grant) :: {:ok, tally}
```

Counts, under the same typed filters, the same `Access.authorize/2` call and the
same supersession default as every other read: how many submissions matched;
per question key, how many were answered, skipped, refused and never presented;
and for choice types, how many selected each option, in the author-defined
option order (§4.1). Cross-version, keyed on `questions.key`, with the version
carried on each row for the reason §2.7 already gives.

Nothing else. The line is **counting versus computing**: a tally is `COUNT`
grouped by a column that already exists, which is why it costs one function
rather than a subsystem.

## Where the line now falls

Out, each for its own reason rather than by one sweep:

- **Statistics beyond counts** — mean, median, percentile, deviation,
  cross-tabulation. The generated typed columns exist so that `AVG(value_number)`
  is the host's one line of SQL (§2.2); wrapping it starts an expression
  language, and an expression language in a library is §2.7's second database
  with a worse optimiser.
- **Charts.** Presentation, and ADR 0016 settled that presentation is the host's.
- **Scheduled reports.** The library owns no scheduler (§6).
- **A CSV writer.** `Results.stream/3` is the export seam; a CSV shape is a
  product decision that differs per host.
- **A query language.** Filters are columns, and that does not change.

## Consequences

`M35` grows by a day, from three to four, and one word of its scope line moves:
"aggregation beyond count" becomes "statistics beyond counts", which shifts the
boundary from *no aggregates* to *no computation over them*.

§2.7 lists five functions instead of four, and the HTTP surface gains
`GET /definitions/:slug/tally` — which adds no capability the Elixir API lacks,
because that is what keeps the two from diverging.

This is the one place where stating the scope positively has *widened* it, and
that is the argument for stating it that way. A boundary written as a list of
exclusions can only be argued back; a boundary written as a purpose can be
checked in both directions, and this is what the check found.
