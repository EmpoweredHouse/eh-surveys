# 0036 — The descriptor carries the type's config, and it is the whole config

Date: 2026-09-11 · Status: accepted · Records why `EhSurveys.Descriptor.Field`
gains `config` · Amends `docs/design.md` §4 · Concerns `M39`, and `M37` for
where it was found

## Context

`docs/design.md` §4 names the frontend contract and enumerates it:

> `EhSurveys.Descriptor.for(draft, position)` is the frontend contract: current
> node or page, each field's type, label, hint, gate, options and value,
> validation errors keyed by field, a progress estimate, and what to submit
> next.

`EhSurveys.Descriptor.Field` carried exactly that list and no more, and
`EhSurveys.Web.Json.field/1` serialised exactly those members. The document and
the code agreed. Both were wrong that the list is sufficient to draw a form.

**A `grid` could not be drawn at all.** Its own implementation explains why, and
the explanation is correct: *"The columns are what the respondent chose from;
the rows are what was asked. §6.5's `options` is the choice set, so it is the
columns."* The rows live in `config`. A renderer holding a descriptor had the
columns and nothing to put down the left-hand side — no labels, no count, not
even how many rows there were.

**A `scale` could not be drawn at all.** `min`, `max`, `min_label` and
`max_label` are all in `config`, and `options/1` returns `nil` for it. Two
scales, one `1..5` and one `0..10`, produced identical fields.

**A `ranking` could be drawn wrongly**, which is the worse failure. With `top_n`
set, `cast/2` accepts exactly that many entries. A renderer knowing only
`options` invites a ranking of all of them, and every answer it collects is
refused. A form that refuses what it asked for is worse than a form that
declines to draw.

Nothing in `docs/`, in `spec/`, or in any decision record argued that `config`
was withheld. It was not a boundary anybody drew; it was a member nobody added.

**Why nothing caught it, and it is the third instance of one pattern.**
`docs/adr/0032` closes by recording that writing an example found a defect
reading the code could not — the documented `forward/2` mount did not compile,
and ninety-five tests missed it because every one of them mounted the way a test
mounts. `docs/adr/0035` then accepted a fifth example on the strength of that
pattern recurring. This is it recurring again, within an hour of that example
starting: **nothing in this repository rendered a grid from a descriptor.** The
nine field types the four existing examples touch are all drawable without
`config`, and `KioskWeb.FillLive` sends the rest to a text input. The suite
proved the descriptor; only a renderer proved the contract.

## Decision

**`EhSurveys.Descriptor.Field` gains `config`, populated from
`EhSurveys.FieldType.config/1`**, and `EhSurveys.Web.Json.field/1` emits
`"config"` from the same function. Both surfaces, one commit — ADR 0019 says
the JSON API adds nothing to the Elixir API and may take nothing away, and a
member on one and not the other would break that in the direction nobody
checks.

Three properties of the choice, each of which was the alternative to something.

**It is the whole config, not a presentational subset.** A host field type's
config is *opaque to this library*. `FieldType.config/1` is the only thing the
library knows about its shape, and there is no callback that says which keys a
renderer needs — so filtering would mean the library deciding, for every type it
has never seen, which half of a host's own declaration is presentation. It
cannot know, and a rule it applied anyway would fail exactly where
extensibility is supposed to hold. `docs/design.md` §4's extensibility claim is
worth nothing if a host type is drawable only when the library happens to
recognise its keys.

**`options` stays, and the overlap is accepted.** For `select_one` the two
members carry the same values in two spellings, and removing either would be
wrong. `options` is the **choice set**: `canon-v1` §6.5 makes it part of the
record, §6.5.3 makes its order what the respondent saw, and ADR 0011 is why
there is no shuffle — it is the record's vocabulary, and a renderer reading it
is reading what will be recorded. `config` is the **author's declaration**, as
`questions.config` holds it. They answer different questions and coincide for
one family of types. A redundant member is a smaller cost than a contract that
cannot express what was asked.

**It reuses the accessor the definition round trip already uses.**
`EhSurveys.Web.Json.question/1` has emitted `"config"` from
`FieldType.config/1` since the definition surface existed, because *"the round
trip is the point: what a `POST` sent and what a `GET` of the same definition
would return are the same document, so a builder can edit what it was
given."* No new protocol function, no new callback, and nothing for a host type
to implement — a type that could already be authored is now also drawable.

## What it does not touch, and this is the load-bearing half

**The payload.** `config` is not in the submitted payload and this record does
not put it there. `docs/design.md` §4 already draws that line and gives the
reason: a new version's field type must not change what a historical answer
means. The descriptor is presentation data under ordinary semver; the payload is
frozen forever. A member added to the first is a minor version; the same member
added to the second would be a new canon.

**`spec/`.** Untouched, and it must be: `M39`'s sixth criterion is that the
conformance corpus goes green with no vector edited, because a frozen corpus
disagreeing with the implementation means the implementation is wrong until an
ADR says otherwise, and a corpus that needed editing would mean this change had
reached the record.

**The schema, and the five `jsonb` locations.** A descriptor is built in memory
and stored nowhere. No migration, no column, no version bump, and the five
permitted `jsonb` places are unchanged.

## Alternatives rejected

**Put the grid's rows into `options`.** The smallest diff and the worst
meaning. `canon-v1` §6.5 defines `options` as the choice set, and a grid's
choice set is its columns — the type's implementation says so in a comment that
was already there. Widening `options` to mean "whatever a renderer needs" would
make the descriptor's `options` and the record's `options` two different things
under one name, which is the drift the conformance corpus exists to catch and
would not have caught here.

**A per-type presentational subset, declared by a new protocol callback.**
Considered, because it bounds what a descriptor carries. Rejected on cost and on
who pays it: every host field type would gain a callback to implement in order
to stay drawable, to solve a problem — descriptor size — that nobody has. It
also fails open in the wrong direction: a host that did not implement it would
get an undrawable type, which is exactly today's defect with a new name.

**Let the renderer read the definition.** The option that changes no library
code: a host holding a descriptor also fetches the published definition and
reads `config` from the question. It works, and it is why this defect was
survivable for as long as it was. It is rejected because it makes the sentence
in §4 false — the descriptor would no longer *be* the frontend contract, it
would be most of it — and because every host would write the same workaround,
including over the JSON API, where fetching a definition is a second request and
a second authorisation. A contract that requires a second source is two
contracts.

**Leave it, and record the two types as not drawable.** The honest do-nothing,
and it was on the table. It fails the test §4 sets for itself: the frontend
contract is data, and a form the library can express but no host can draw is a
field type that does not work. Two of fifteen is not a footnote.

## Consequences

`docs/design.md` §4's enumeration is corrected in the same commit, and it says
what was missing rather than quietly gaining a word — a list that grows silently
is a list a reader cannot trust twice.

`M37` resumes with its criteria unchanged, which is the reason this was a
separate milestone rather than a widening of that one. ADR 0032 says an example
does not change packages; `M37`'s criteria were closed before this was found;
and a milestone that rewrote its own scope afterwards would be the move a
reservation exists to prevent.

Four examples and their tests keep working, which `examples.sh` establishes
rather than this record asserting it: a member added to a struct four
supervision trees read is the kind of change that compiles everywhere and breaks
one renderer.

One thing to expect rather than hope about: the next renderer written against
this contract may find a third gap. Two were found by drawing fifteen types once
having previously drawn nine, and the honest conclusion is not that the list is
now complete — it is that a list is only as checked as the widest renderer
anybody has written. `M37`'s second criterion counts render branches against the
field-type directory for that reason.
