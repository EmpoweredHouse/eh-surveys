# Vector coverage

Regenerated, never maintained by hand.

Three states, and only the third is a defect:

- **covered** — at least one vector cites the clause;
- **not testable by a fixture** — prose, policy, or an obligation on an
  implementation rather than on the encoding of a value. Each carries a reason,
  so the classification can be argued with;
- **gap** — testable by a fixture, and no vector does it.

## canon-v1

| | count |
|---|---|
| clauses | 111 |
| covered | 49 |
| not testable by a fixture | 62 |
| **gaps** | **0** |

## flow-v1

| | count |
|---|---|
| clauses | 101 |
| covered | 41 |
| not testable by a fixture | 54 |
| **gaps** | **6** |

Scope: this library does not implement optional shuffle (ADR 0011).
The six §7 clauses remain corpus gaps; removing the feature does not
make those clauses covered or untestable.

Gaps:

- `7.1`
- `7.2`
- `7.3`
- `7.4`
- `7.5`
- `7.6`

## Totals

90 covered, 116 not testable by a fixture, **6 gaps**, across 90 vectors.

