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
| covered | 47 |
| not testable by a fixture | 61 |
| **gaps** | **3** |

Gaps:

- `6.2.3`
- `6.7.4`
- `6.7.6`

## flow-v1

| | count |
|---|---|
| clauses | 101 |
| covered | 40 |
| not testable by a fixture | 55 |
| **gaps** | **6** |

Gaps:

- `7.1`
- `7.2`
- `7.3`
- `7.4`
- `7.5`
- `7.6`

## Totals

87 covered, 116 not testable by a fixture, **9 gaps**, across 83 vectors.

