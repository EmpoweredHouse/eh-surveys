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

Nine milestones are **retired** rather than renumbered: ids are stable and are
never recycled, so a retired id keeps its row and points at the decision that
retired it. Phase numbers are stable for the same reason, which is why phase 5
is listed and empty.

For the same reason a milestone added later keeps the next free id and sits in
the phase it belongs to, not at the end. The table is read top to bottom, not by
id: `M35` is a phase-3 milestone and is listed among them.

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
| `M09` | Field-type protocol and the type set | 1 | 3d | done | |
| `M10` | Draft | 1 | 2d | done | |
| `M11` | **GATE** `complete/2`, Canonical, Integrity — the corpus must go green | 1 | 4d | done | |
| `M12` | Ink, Policy, Erasure tombstones | 1 | 3d | done | |
| `M13` | **GATE** Flow graph, Expr, three-valued evaluator — the flow corpus must go green | 2 | 4d | done | |
| `M14` | Publish analyzer and `mix eh_surveys.graph` | 2 | 3d | done | |
| `M15` | Guardable host field types, validators and corpus gaps | 2 | 3d | done | |
| `M16` | Migrations and the table set | 3 | 3d | done | |
| `M17` | `Store`/`DraftStore` and the conformance suite | 3 | 3d | done | |
| `M18` | `Access`, `Grant`, invitations | 3 | 3d | done | |
| `M19` | `Runner`, `Channel`, `Descriptor` and the JSON API | 3 | 4d | done | |
| `M20` | `verify`, `orphans`, erasure wiring | 3 | 2d | done | |
| `M35` | `Results` — reading answers back and counting, in Elixir and over HTTP | 3 | 4d | done | |
| `M36` | `Section` — grouping questions into pages the graph can honour | 3 | 3d | done | |
| `M39` | The descriptor carries `config`, because two field types cannot be drawn without it | 3 | 1d | done | |
| `M40` | A definition can be read back, because two documents say it already can | 3 | 1d | done | |
| `M41` | A respondent can go back, which `flow-v1` already assumes they can | 3 | 2d | done | |
| `M42` | A definition says whether it needs a subject, or refuses one | 3 | 2d | done | |
| `M45` | A record may not claim a level nobody delivered | 3 | 1d | done | |
| `M21` | The signed tier and the category gate | 4 | 3d | done | |
| `M22` | Evidence bundle | 4 | 3d | done | |
| ~~`M23`~~ | ~~HTML render from the record~~ — the projection is data, `M22`; the markup is an example, `M31` | — | — | **retired, ADR 0016** | |
| ~~`M24`~~ | ~~PDF backend and Oban workers~~ — a derived view and the host's queue; a guide, not a package | — | — | **retired, ADR 0016** | |
| ~~`M25`~~ | ~~Reference LiveView components~~ — moves into the examples, `M31` | — | — | **retired, ADR 0016** | |
| `M26` | `Delta`, graph-aware | 6 | 3d | done | |
| ~~`M27`~~ | ~~`Requirement` and `outstanding/3`~~ — an obligation schedule; `Policy` already answers staleness | — | — | **retired, ADR 0016** | |
| ~~`M28`~~ | ~~`Session` as a supervised process~~ — moves into the kiosk example, `M31` | — | — | **retired, ADR 0016** | |
| `M29` | **GATE** RFC 3161 spike, with an explicit go/no-go | 7 | 2d | done | |
| `M30` | TSA client, providers, long-term re-stamping | 7 | 5d | done | |
| `M31` | The four examples, wired into CI — incl. the kiosk session and the LiveView reference | 8 | 5d | done | |
| `M37` | A fifth example: the studio, where a definition is built and then filled | 8 | 5d | done | |
| `M38` | One command for a database, and one for the app | 8 | 1d | done | |
| `M43` | The kiosk looks finished, and the two examples still share no code | 8 | 1d | done | |
| `M44` | The studio offers the ladder, including the rung it cannot climb | 8 | 1d | done | |
| `M32` | The guide ladder | 8 | 2d | done | |
| `M33` | README, `LEGAL.md`, ADR set, `CONTRIBUTING.md` | 8 | 2d | done | |
| `M34` | Hex publish and the adoption test | 8 | 1d | done, **publication outstanding** | |
| `M46` | Two things no gate could see, and only one of them can be gated | 8 | 1d | done | |
| `M47` | The builder page says what its controls do, and a decline does not submit it | 8 | 1d | done | |
| `M48` | `localhost` is the address people type, so the examples accept it | 8 | 1d | done | |
| `M49` | A decline is a choice on the page, not a move in the store | 8 | 2d | done, **second review outstanding** | |
| `M50` | Two defects that already happened, and neither has a guard | 8 | 1d | done | |
| `M51` | Two packages measure coverage and neither is held to it | 8 | 1d | done | |
| `M52` | A host can resolve the store, and a host whose truth is a log knows what to keep | 8 | 1d | **→ current** | |

**`M34` is done and nothing is published.** The four tarballs build, carry what
they claim, and a consumer's project builds against each of them — `adopt.sh`
asserts all of that on every commit, before rather than after. What is left is
one command, and it is the only action in this plan that cannot be undone:
`CONTRIBUTING.md` has it, with what it does that is permanent. A row saying
`done` without that sentence would imply a release exists.

**`M46` reopened the plan a second time and closed it again**, the way `M37`
and `M38` did the first, and for the same kind of reason: closing `M42` meant reading its
handoff's two open questions against the tree, and one of them was described
wrongly there. The screens are tested and those tests run in CI; what is
missing is a rule holding the one hazard a test cannot reproduce. The other
question is closed by deciding not to answer it, which is a result and gets an
ADR rather than a gate.

**`M42` was the last reservation and it is done**, and the table carried no
`→ current` between it and `M46`. What is left is
`M34`'s one command, which is the maintainer's and is the only action in this
plan that cannot be undone — the pointer does not move to it, because a row
that is waiting on a person is not work in progress.

**`M37` and `M38` reopen a plan that was complete**, and the table said so by
carrying no `→ current` at all. Both are reservations rather than work orders,
and `M37`'s first criterion is an ADR that is permitted to refuse it — because
`docs/adr/0032` deferred the number of examples to a written decision and gave
the reason to be slow: this plan grew by absorbing one more obviously-right
thing at a time. A fifth example is one of those. The row exists so the argument
is visible rather than assumed.

**`M39`, `M40` and `M41` are `M37` finding things in the library**,
which is what ADR 0035 accepted the fifth example to do and sooner than that
record expected. The frontend contract could not draw two of the fifteen field
types; the JSON API could not read a definition back, which two documents said
it could. `M37` is paused rather than working round either, and the pointer is on
the library milestone each time because ADR 0032 says an example does not
change packages. Neither of `M37`'s criteria moved to fit what was found, and
that is the whole reason they were committed on their own first.

`M41` is the third and came after `M37` closed: `flow-v1` §6.4.1 retains a
draft's abandoned answers *"so that a respondent who changes a gating answer and
returns does not lose work"*, and no host could take them back. Three of these
have now been a member, a route and an operation that a document assumed and no
gate could miss, because a gate reads what is there rather than what is
promised. All three are closed, and the third took its reserved decision in
`docs/adr/0038`: going back is a read, because a draft whose position moved
backwards completes into a record missing answers nobody withdrew.

## The gate milestones

Three: `M11` and `M13` are the two halves of the corpus, and `M29` is the spike.

**`M11`** — **held.** All 53 canon vectors pass. The corpus and the
implementation disagreed once, about whether the encoder or the producer sorts a
`select_many`; the corpus was right and the implementation changed.

**`M13`** — **held, and showed its own limit.** All 30 flow vectors pass, and
CI now asserts each half of the corpus green separately, so a half that quietly
stops being executed is a red build. The vectors were green before three real
defects were fixed — including the `unknown`-collapses-to-`false` that
`flow-v1` §5.1.3 names as the likeliest way to get this wrong — every one of
them found by a unit test the corpus does not contain. 83 vectors are a floor,
not a suite.

**`M29`** — **held, and it moved a boundary rather than answering a
question.** The spike is `spikes/m29-rfc-3161/`: 66 tests, offline, no hex
dependency, and its criteria were committed in their own commit before any of
its code existed — which is the only way that discipline can be shown rather
than claimed. All seven are met. ADR 0030 records **go**, proposed by whoever
ran the spike and accepted by the maintainer separately, because the
undertaking is measured in decades.

What it decided was not whether RFC 3161 works on the BEAM. Getting a token is
a 69-byte `POST`; verifying one years later is a thousand lines of documented
`public_key` API, with certificate validity judged at the token's own `genTime`
and an archived chain the token does not carry. Those are not the same kind of
thing, so the seam falls between them: the behaviour in the core, the
cryptography in the package.

It also showed the limit `M11` and `M13` showed in their own way. The hard
half — a signer certificate that expired, and the same token refused under a
wall-clock check — needed a fixture whose signer was valid for six seconds,
because no public authority can hand you an already-expired one. And the single
request that *was* made to a public authority found a real defect the whole
green suite had hidden: every local certificate is RSA, and an EC public key
without its curve makes `:public_key.verify/4` raise rather than return false.
One independent implementation is not interoperability.

The no-go branch was real throughout and is not discarded: ADR 0030 records
what it would have shipped, and in which phase, so a later reader can see the
verdict had somewhere to go.

**What `M30` then did with it.** The seam held: `eh_surveys_tsa` is the fourth
package and carries no hex runtime dependency, which `scripts/tsa.sh` now
asserts on every commit rather than a spike's report asserting it once. The
proof escalated from a struct to a row — a token read back out of PostgreSQL
verifies at its `genTime` and fails under a wall clock, and a re-stamp is an
append against the triggers `M30` wrote. And the reserved decision was taken:
ADR 0031 says the ladder claims existence at a moment **without** claiming the
authority was in good standing at it, because capturing that is an HTTP fetch
and transport is not this library's. The spike stays, still runnable, because
the claim that a certificate which expired in 2026 still verifies has to be
re-runnable rather than believed.
