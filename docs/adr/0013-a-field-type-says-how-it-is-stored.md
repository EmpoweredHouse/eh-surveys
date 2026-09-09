# 0013 — A field type says how it is stored

Date: 2026-09-09 · Status: accepted · Concerns `M17`

## Context

`EhSurveys.FieldType.Loader` turns a stored row into a struct: that is the
"one unavoidable registry" the design admits, because a definition arrives from
a database as data and something has to become a struct before a protocol can
dispatch. The reverse direction had no owner. A store holding a
`%FieldType.Number{min: 0, max: 120}` had no way to ask the type what
`questions.config` should hold, and nothing outside the fifteen built-in
modules could have answered for a host type.

Deriving the configuration generically from the struct does not work and fails
quietly. `Map.from_struct/1` would write a `Date` struct where `from_config/1`
reads `"2020-01-01"`, an atom where it reads `"select_many"`, and a list of
`Option` structs where it reads a list of maps. Each of those round-trips into
something that is *almost* the type it started as, and a definition that comes
back almost right is worse than one that fails to come back at all: its
checksum changes and nothing says why.

Two smaller problems surfaced with it.

A compiled `Regex` cannot be stored, cannot be compared and cannot be hashed
stably. `%Regex{}` carries a `re_pattern` holding a **reference** into the
running virtual machine, so two compilations of one source are never equal, and
`:erlang.term_to_binary/2` encodes the node and creation of that reference.
`EhSurveys.Definition.checksum/1` serialises `questions`, which means a
definition with a `text` pattern had a checksum that was not a function of the
definition — it changed between compilations and between nodes. The checksum's
documented purpose is "detecting that two definition rows claiming to be the
same version are not", and for pattern-bearing definitions it could not do
that. Nothing was storing definitions when the field type was written, so
nothing had noticed.

`question_options` has two groups — `choice` and `row` — and which
configuration key each is read back from is type-specific. Reconstruction has
to know that key *before* a struct exists, so it cannot be a protocol call.

## Decision

**`EhSurveys.FieldType.config/1` joins the protocol**, and is documented as the
exact inverse of the type module's `from_config/1`: loading the map it returns
must produce the same type again. Its values are what JSON and `jsonb` carry,
so a `Date` is written as `"2020-01-01"`, a mode as `"select_many"`, and an
option as `%{"value" => …, "label" => …}`. Option groups belong in it too;
splitting them into rows is the store's business, not the type's.

**The store checks the inverse rather than trusting it.**
`EhSurveys.Store.Definition.to_rows/2` builds each question's row, loads the
type back from that row through the same loader chain a read would use, and
compares. A type whose `config/1` and `from_config/1` are not inverses is
refused at the write, naming the question and the type. That covers host types
the library has never seen, and it is asserted for all fifteen built-in types
by a test that enumerates a configuration exercising every key each of them
reads.

**`FieldType.Text.pattern` is the pattern's source, not a compiled `Regex`.**
`EhSurveys.Validator.pattern/2` compiles it, and still accepts a `Regex` for a
host that has one in hand. Options go inside the source — `(?i)abc` — because
the source is then the whole pattern and nothing about it is lost by being
written down. The `d2` checksum tag does not change: the values it produced for
a pattern-bearing definition were not a function of the definition, so there is
nothing to keep compatible. For every definition without a `text` pattern the
checksum is unchanged.

**`EhSurveys.FieldType.Loader.option_keys/2` owns the group mapping**, keyed by
type name: a table for the fifteen, and an **optional** `option_keys/1` callback
for a host loader. A host type that does not declare one keeps its options
inside `questions.config`, which round-trips and needs no library change;
declaring them normalises them into `question_options`, which is what buys the
foreign key from a recorded selection to an option the definition actually
offered.

## Consequences

A host type is now defined by a struct, seven protocol functions and a loader.
The seventh is a compile error when it is missing, which is the right failure:
a type that cannot say how it is stored cannot be stored, and finding that out
at compile time is better than finding it out from a definition that will not
load.

`EhSurveys.FieldType.name/1` and `config/1` are now a pair — what a stored row
is called, and what it holds — and the design's extensibility claim covers both
directions. No registry was added: `Loader` grew one name-keyed table, and it
already was the registry.

A `text` question's pattern is stored, hashed and compared as text. A host
holding a `%Regex{}` passes its source; a host wanting case-insensitivity
writes `(?i)`. Nothing in a definition is now a live term, which is the general
form of the rule this ADR discovered by breaking it.
