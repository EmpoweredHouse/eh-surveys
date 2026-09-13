# 0041 — The diagrams are not rendered in CI, and the README says so

Date: 2026-09-13 · Status: accepted · Concerns `M46`

## Context

`README.md` holds five mermaid diagrams — two `flowchart TD`, one
`flowchart TB`, one `flowchart LR` and one `stateDiagram-v2`. Nothing in this
repository checks that any of them renders. `scripts/docs.sh` resolves the
paths a document names and compares a fixed set of counted claims; a mermaid
block is text to it, and a broken one is a green build and an error box on the
page a stranger reads first.

This is the second of the two questions `M42`'s handoff left open, and unlike
the first it does not have an answer that is both cheap and honest.

## The decision

**Nothing is gated, and `README.md` says that nothing is gated.**

The admission sits in the section that already names what holds the file up and
what nobody verifies, beside the sentence that nothing checks whether its
sentences are true. The number of diagrams joins `scripts/docs-check.py`'s
fixed set — so what is checked is not that the diagrams render, but that the
sentence admitting they do not cannot go stale when somebody adds a sixth.

That is a smaller thing than a gate and it is the honest size of what is on
offer here.

## What the alternatives would have cost

**Render them — `@mermaid-js/mermaid-cli` in CI.** It works, and it is the only
option that would actually catch a broken diagram. It costs Node, npm and a
headless Chrome download in a repository whose CI installs Elixir and nothing
else, for five blocks in one file that is edited a few times a year. `tsa.sh`
exists to refuse a supply chain for a package that promises to verify a record
for as long as the record is kept; refusing one for a picture is the same
argument at lower stakes. If the diagrams ever move into the guides — which are
executed — or multiply across documents, this is the option to revisit, and the
reason to revisit it is the count, not the principle.

**Check the block's first line declares a known diagram type.** Ten lines of
Python, no dependency, and it catches a truncated block. It does not catch what
actually breaks a mermaid diagram in practice, which is a parenthesis or a
quote inside a node label. A gate that passes on the failure everybody makes
and fails on the one nobody makes is worse than no gate: it occupies the place
where a reader expects the question to have been answered. `CLAUDE.md` makes
the same argument about counts nobody added to the fixed set — the difference
between a check and the appearance of one is the whole of what a gate is for.

**Say nothing.** The status quo, and the reason this record exists. A gap that
is not written down is rediscovered, argued about, and either fixed at the
wrong price or left again. Two sessions reached this question independently.

## What this does not do

It does not claim the diagrams are correct, or that anybody has looked at them.
It claims only that nobody checks, that this was decided rather than overlooked,
and that the admission is kept true by a count.

It does not apply to ```` ```elixir ```` blocks in `guides/`, which **are**
executed — `scripts/guides.sh` extracts and runs every one of them against the
core alone, and a block that cannot run there is fenced and counted against a
ceiling. The contrast is deliberate: a diagram is a picture of an argument and
a guide's block is the argument, so only one of them can be run.
