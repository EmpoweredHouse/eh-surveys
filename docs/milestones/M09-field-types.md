# M09 — Field-type protocol and the type set

Phase: 1 · Estimate: 3d · Status: done · Depends on: M08

## Goal

Every field type in the specification exists as a struct with a protocol
implementation, and a host can add one without touching the library.

## Read first

`docs/design.md` §5 (the protocol-over-registry decision). `spec/canon-v1.md`
§6.4 for the per-type answer shapes and §6.5 for what a question contributes.

## Scope

In: the `FieldType` protocol, one struct per type, the loading behaviour that
maps a stored type name to a struct, and the shipped validators.

Out: canonicalisation of the values (`M11`) — this milestone produces the
`canonical_value/2` implementations but nothing digests them yet.

## Definition of done

- [x] `boolean`, `select_one`, `select_many`, `scale`, `grid`, `text`,
      `long_text`, `number`, `date`, `time`, `ranking`, `attachment`, `consent`,
      `signature`, `statement` all exist
- [x] `FieldType` is a **protocol**, dispatching on the struct; a test defines a
      host-side type with a `defimpl` and uses it **without any library config**
- [x] The loading behaviour maps a type name to a struct and fails informatively
      on an unknown one
- [x] `select_many` sorts and `ranking` preserves order, per `canon-v1` §6.4.1,
      each with a test that would fail if the other rule were applied
- [x] `statement` and `signature` produce no answer value, per §6.4.2
- [x] Shipped validators: regex, numeric range, length. Each with a failing case
- [x] `config` is the only per-type `jsonb` payload and no type invents another
      column — asserted by review, noted here
- [x] Every type has a doctest showing one valid and one rejected value

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates

## Decisions taken

- **`description` and `required` were asked for, and neither is a new field.**
  `docs/adr/0008` records both. `required` is the gate, which already says it
  once and says it better: `required` without `blocking` is what makes a
  *refusal* recordable, which a boolean cannot express. `description` is the
  `hint`, because `canon-v1` §6.5 is frozen at five members and the tempting
  middle path — a presentation-only column, never in the payload — is an
  evidentiary hole: the respondent reads text the record does not carry, which
  is the precise opposite of §6.5.1. A host interface may still call the hint a
  description; the descriptor is presentation data.

- **A question is columns; a field type is the `config` tail.**
  `docs/design.md` §5 says "a field is a struct per type", and §2.2's table
  keeps `label`, `hint`, `gate` as columns with `config jsonb` beside them.
  Those read as one design once you split it the way the table does:
  `EhSurveys.Question` holds what every question has regardless of type, and
  the type struct holds exactly what `config` stores. A mechanical test asserts
  no field type carries `key`, `label`, `hint`, `gate` or `position`, so the
  "no type invents another column" item is checked by the suite rather than by
  review.

- **The built-in type names are reserved, and a host loader is asked second.**
  A record names its type forever. If a host could shadow `"text"`, an existing
  record's meaning would depend on which application happened to read it.
  Reserving costs a host nothing — a new type takes a new name — and the loader
  chain makes the rule visible: `:unknown` means "not my name", an error means
  "my name, bad configuration", and the next loader is not asked to guess.

- **Protocol consolidation is off in `:test` only.** Consolidation runs after
  the application compiles, so an implementation defined inside a test file
  arrives too late for it, and the host-type test could not have run. Turning
  consolidation off in `:test` is what lets the suite prove the claim that
  matters — a host adds a type in its own code and tells this library nothing —
  while `:dev` and `:prod` keep the fast dispatch. Recorded because it is a
  build setting doing real work rather than a default nobody chose.

- **`select_many` and `ranking` are tested against each other's rule.** Each
  has a test that would pass if the other type's rule were applied, and each
  asserts it does not: sorted output that is *not* the input order, and
  preserved order that is *not* the sorted order. §6.4.1 calls the distinction
  normative; a test that only checked the happy path would not notice the two
  implementations being swapped. The byte-order half is tested with an accented
  value, where a locale-aware sort gives a visibly different answer.

- **A time with seconds is refused; a `Time` struct is truncated.** `12:30:45`
  typed by a respondent is not an answer this field can record, and silently
  storing `12:30` would put words in their mouth. A `%Time{}` comes from a
  host's own picker or clock, where seconds are an artefact of the type, so it
  is truncated. Dates are the same shape of decision: ISO 8601 or a `%Date{}`,
  never a locale format, because `03/04/2026` is two different days in two
  countries and a library that guessed would be wrong silently and forever.

- **The `attachment` type carries no `max_bytes` and no accepted-media list.**
  This library stores no files and could not enforce either, and a bound it
  cannot check is a claim it cannot keep. The reference is opaque; constraints
  live where the file lives, behind the host's `AttachmentStore`.

- **`Number` refuses at cast time what `canon-v1` could not encode exactly** —
  a magnitude above 2⁵³−1 (§3.2.5), and a decimal beyond what scale 4 carries
  (§3.3.10). Refusing while somebody is filling the form is better than
  refusing while sealing it, which is the same reasoning that put the
  `:timestamped` configuration check at `publish/1` in `M08`.

- **Coverage is 100%, and getting there deleted code rather than adding
  tests.** A config helper written for grid rows and never used, and a
  defensive `canonical_value` clause a `select_one` grid can never reach. Both
  were removed. The two deliberate `raise` clauses — `statement` and
  `signature` refusing to produce an answer value — carry a narrow
  `@dialyzer {:nowarn_function, ...}`, because "only terminates with an
  explicit exception" is agreement with the design, not a finding.
