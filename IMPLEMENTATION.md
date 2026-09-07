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

Four milestones are **retired** rather than renumbered: ids are stable and are
never recycled, so a retired id keeps its row and points at the decision that
retired it.

| ID | Milestone | Phase | Est. | Status | Closed by |
|---|---|---|---|---|---|
| `M00` | Repo, monorepo wiring, CI spine and gates | 0 | 2d | done | (initial commit) |
| `M01` | Write `spec/canon-v1.md` | 0 | 2d | done | |
| `M02` | Write `spec/flow-v1.md` | 0 | 2d | done | |
| `M03` | Vector corpus, runners red on purpose | 0 | 3d | done | |
| ~~`M04`~~ | ~~JS canonicaliser~~ | — | — | **retired, ADR 0006** | |
| ~~`M05`~~ | ~~JS flow evaluator~~ | — | — | **retired, ADR 0006** | |
| ~~`M06`~~ | ~~SignaturePad and RDP~~ — moves into the kiosk example, `M31` | — | — | **retired, ADR 0006** | |
| ~~`M07`~~ | ~~Offline queue, subpath exports~~ — a host concern | — | — | **retired, ADR 0006** | |
| `M08` | Assurance ladder, Definition, publish | 1 | 3d | done | |
| `M09` | Field-type protocol and the type set | 1 | 3d | **→ current** | |
| `M10` | Draft | 1 | 2d | todo | |
| `M11` | **GATE** `complete/2`, Canonical, Integrity — the corpus must go green | 1 | 4d | todo | |
| `M12` | Ink, Policy, Erasure tombstones | 1 | 3d | todo | |
| `M13` | Flow graph, Expr, three-valued evaluator — the flow corpus must go green | 2 | 4d | todo | |
| `M14` | Publish analyzer and `mix eh_surveys.graph` | 2 | 3d | todo | |
| `M15` | Gap-closure field types, validators, recorded shuffle | 2 | 3d | todo | |
| `M16` | Migrations and the table set | 3 | 3d | todo | |
| `M17` | `Store`/`DraftStore` and the conformance suite | 3 | 3d | todo | |
| `M18` | `Access`, `Grant`, invitations | 3 | 3d | todo | |
| `M19` | `Runner`, `Channel`, `Descriptor` and the JSON API | 3 | 4d | todo | |
| `M20` | `verify`, `orphans`, erasure wiring | 3 | 2d | todo | |
| `M21` | Signers and the category gate | 4 | 3d | todo | |
| `M22` | Evidence bundle | 4 | 3d | todo | |
| `M23` | HTML render from the record | 5 | 2d | todo | |
| `M24` | PDF backend and Oban workers | 5 | 3d | todo | |
| `M25` | Reference LiveView components | 5 | 3d | todo | |
| `M26` | `Delta`, graph-aware | 6 | 3d | todo | |
| `M27` | `Requirement` and `outstanding/3` | 6 | 2d | todo | |
| `M28` | `Session` as a supervised process | 6 | 3d | todo | |
| `M29` | **GATE** RFC 3161 spike, with an explicit go/no-go | 7 | 2d | todo | |
| `M30` | TSA client, providers, long-term re-stamping | 7 | 5d | todo | |
| `M31` | The four examples, wired into CI | 8 | 3d | todo | |
| `M32` | The guide ladder | 8 | 2d | todo | |
| `M33` | README, `LEGAL.md`, ADR set, `CONTRIBUTING.md` | 8 | 2d | todo | |
| `M34` | Hex publish and the adoption test | 8 | 1d | todo | |

## The two gate milestones

**`M11`** — the canonicaliser must satisfy every frozen canon vector. If it
cannot, the specification is wrong and phase 0 is reopened rather than patched
around. Everything downstream of the canonical encoding depends on this holding,
and the expected-red CI gate flips to expected-green here.

**`M29`** — a spike with a real no-go branch. If RFC 3161 on the BEAM proves
worse than expected, `:timestamped` ships as a documented seam with an
external-service adapter and the top rung of the ladder waits. `M30` does not
start until `M29` records a verdict in an ADR.
