# Implementation index

The single source of truth for status. One row per milestone. Keep it scannable —
detail belongs in the milestone's own file, not here.

A milestone is `done` only when its own checklist passes **and** all gates are
green, there is no `TODO`/`FIXME` in shipped code, and no public function is
undocumented. See `CLAUDE.md`.

Milestone files are written **at the start of the phase that contains them**, not
all upfront: a detailed work order for three months out commits us to being wrong
in a specific way. The index lists everything so scope stays visible.

## Status

| ID | Milestone | Phase | Est. | Status | Closed by |
|---|---|---|---|---|---|
| `M00` | Repo, monorepo wiring, CI spine and gates | 0 | 2d | done | (initial commit) |
| `M01` | Write `spec/canon-v1.md` | 0 | 2d | done | |
| `M02` | Write `spec/flow-v1.md` | 0 | 2d | done | |
| `M03` | Vector corpus, runners red in both languages | 0 | 2d | **→ current** | |
| `M04` | JS canonicalizer + sha256 with fallback | 1 | 3d | todo | |
| `M05` | JS flow evaluator | 1 | 3d | todo | |
| `M06` | SignaturePad and RDP | 1 | 3d | todo | |
| `M07` | Offline queue, subpath exports, size budgets | 1 | 2d | todo | |
| `M08` | Assurance ladder, Definition, publish | 2 | 3d | todo | |
| `M09` | Field-type protocol and the type set | 2 | 3d | todo | |
| `M10` | Draft | 2 | 2d | todo | |
| `M11` | **GATE** `complete/2`, Canonical, Integrity — cross-language byte equality | 2 | 4d | todo | |
| `M12` | Ink, Policy, Erasure tombstones | 2 | 3d | todo | |
| `M13` | Flow graph, Expr, three-valued evaluator — path-identical to JS | 3 | 4d | todo | |
| `M14` | Publish analyzer and `mix eh_surveys.graph` | 3 | 3d | todo | |
| `M15` | Gap-closure field types, validators, recorded shuffle | 3 | 3d | todo | |
| `M16` | Migrations and the table set | 4 | 3d | todo | |
| `M17` | `Store`/`DraftStore` and the conformance suite | 4 | 3d | todo | |
| `M18` | `Access`, `Grant`, invitations | 4 | 3d | todo | |
| `M19` | `Runner`, `Channel`, `Descriptor` and the JSON API | 4 | 4d | todo | |
| `M20` | `verify`, `orphans`, erasure wiring | 4 | 2d | todo | |
| `M21` | Signers and the category gate | 5 | 3d | todo | |
| `M22` | Evidence bundle | 5 | 3d | todo | |
| `M23` | HTML render from the record | 6 | 2d | todo | |
| `M24` | PDF backend and Oban workers | 6 | 3d | todo | |
| `M25` | Reference LiveView components | 6 | 3d | todo | |
| `M26` | `Delta`, graph-aware | 7 | 3d | todo | |
| `M27` | `Requirement` and `outstanding/3` | 7 | 2d | todo | |
| `M28` | `Session` as a supervised process | 7 | 3d | todo | |
| `M29` | **GATE** RFC 3161 spike, with an explicit go/no-go | 8 | 2d | todo | |
| `M30` | TSA client, providers, long-term re-stamping | 8 | 5d | todo | |
| `M31` | The four examples, wired into CI | 9 | 3d | todo | |
| `M32` | The guide ladder | 9 | 2d | todo | |
| `M33` | README, `LEGAL.md`, ADR set, `CONTRIBUTING.md` | 9 | 2d | todo | |
| `M34` | Hex publish and the adoption test | 9 | 1d | todo | |

## The two gate milestones

**`M11`** — the Elixir canonicalizer must produce bytes identical to the
JavaScript one against the frozen corpus. If it does not, the spec is wrong and
phase 0 is reopened rather than patched around. Everything downstream of the
canonical encoding depends on this holding.

**`M29`** — a spike with a real no-go branch. If RFC 3161 on the BEAM proves
worse than expected, `:timestamped` ships as a documented seam with an
external-service adapter and the top rung of the ladder waits. `M30` does not
start until `M29` records a verdict in an ADR.
