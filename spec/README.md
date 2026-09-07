# spec/

Normative specifications and the conformance corpus. **This directory is the
reusable artifact** — the Elixir packages and the JavaScript client are two
implementations of what is written here, and a third implementation in any
language is a supported thing to build.

| File | Written by | Status |
|---|---|---|
| `canon-v1.md` | `M01` | **draft, 111 clauses** — frozen on publication |
| `flow-v1.md` | `M02` | **draft, 101 clauses** — frozen on publication |
| `vectors/` | `M03` | not yet written |

Two rules govern everything here.

**A published spec is frozen.** It is never edited. A change is a new version —
`canon-v2` — with its own module and its own vector set, and records written
under an earlier version keep verifying under that version forever.

**A vector is never edited.** If a vector and an implementation disagree, the
implementation is wrong until an ADR proves otherwise.
