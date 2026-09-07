# M09 — Field-type protocol and the type set

Phase: 1 · Estimate: 3d · Status: in-progress · Depends on: M08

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

- [ ] `boolean`, `select_one`, `select_many`, `scale`, `grid`, `text`,
      `long_text`, `number`, `date`, `time`, `ranking`, `attachment`, `consent`,
      `signature`, `statement` all exist
- [ ] `FieldType` is a **protocol**, dispatching on the struct; a test defines a
      host-side type with a `defimpl` and uses it **without any library config**
- [ ] The loading behaviour maps a type name to a struct and fails informatively
      on an unknown one
- [ ] `select_many` sorts and `ranking` preserves order, per `canon-v1` §6.4.1,
      each with a test that would fail if the other rule were applied
- [ ] `statement` and `signature` produce no answer value, per §6.4.2
- [ ] Shipped validators: regex, numeric range, length. Each with a failing case
- [ ] `config` is the only per-type `jsonb` payload and no type invents another
      column — asserted by review, noted here
- [ ] Every type has a doctest showing one valid and one rejected value

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates
