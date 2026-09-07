# spec/

Normative specifications and the conformance corpus. **This directory is the
reusable artifact** — it is written to be language-neutral, so an
implementation in any language can conform and prove it. The Elixir package is
one such implementation; a second is a supported thing to build, and this
project deliberately does not ship one (`docs/adr/0006`).

| File | Written by | Status |
|---|---|---|
| `canon-v1.md` | `M01` | normative, **frozen** — 111 clauses |
| `flow-v1.md` | `M02` | normative, **frozen** — 101 clauses |
| `vectors/v1/` | `M03` | **frozen corpus** — 83 vectors: 53 canon, 30 flow |
| `vectors/coverage.md` | `M03` | regenerated, not maintained — `python3 scripts/vector-coverage.py` |
| `vectors/runners-js/` | `M03` | a reference runner in a second language, red by design |

Every vector cites the clause it exercises. Both the Elixir suite and the
reference runner read these files directly — there are no copies, so two
implementations cannot drift apart by someone editing one side.

Two rules govern everything here.

**A published spec is frozen.** It is never edited. A change is a new version —
`canon-v2` — with its own module and its own vector set, and records written
under an earlier version keep verifying under that version forever.

**A vector is never edited.** If a vector and an implementation disagree, the
implementation is wrong until an ADR proves otherwise.
