# M29 — the RFC 3161 spike

A spike, not a package. It is outside `packages/` deliberately, is never
published, and `mix gates` does not run here. `docs/milestones/M29-rfc-3161-spike.md`
says why under "Where the spike lives", and the verdict it fed is
`docs/adr/0030-rfc-3161-on-the-beam.md`.

It exists to answer one question with evidence rather than with an estimate:
**is RFC 3161 on the BEAM worth what it costs**, where the cost is measured
over the retention period of the records it would serve, which is decades.

## Running it

    mix test                # every criterion, offline, no OpenSSL needed
    mix spike.report        # what an optional package would carry forever
    bash fixtures/generate.sh   # regenerate the fixtures (needs OpenSSL 3.5+)
    mix spike.interop       # one request to a public authority — see below

`mix test` needs nothing but a checkout: the fixtures are committed, including
the token whose signer certificate expired in the six seconds after it was
issued, which is the one thing no public authority can hand you.

`mix spike.interop` is the only thing here that touches the network, is not
part of the suite, and does not need running again: it wrote
`fixtures/interop.tst` and the anchor it chained to, and `Spike.InteropTest`
re-checks that finding offline.

## The criteria

Written before any of this code existed and committed separately, because a
criterion chosen after a spike is a criterion chosen to be met. They are in the
milestone file; the tests are named after them.

| Criterion | Where |
|---|---|
| 1 — a token this repository did not produce is parsed, whole | `test/criterion_1_2_test.exs`, `test/interop_test.exs` |
| 2 — the token binds to our digest, and to no other | `test/criterion_1_2_test.exs` |
| 3 — the signature verifies from archived material alone | `test/criterion_3_4_test.exs` |
| 4 — an expired signer still verifies, and the naive check fails | `test/criterion_3_4_test.exs` |
| 5 — every archived item is shown to matter | `test/criterion_5_test.exs` |
| 6 — re-stamping is an append, and the record does not move | `test/criterion_6_test.exs` |
| 7 — the cost is bounded, and nothing undocumented is load-bearing | `test/criterion_7_test.exs`, `mix spike.report` |

## What is here

| Module | What it is |
|---|---|
| `Spike.Der` | a hand-written, strict DER reader, and just enough writer for a request |
| `Spike.Rfc3161` | the object identifiers, and the map from one to a digest tag |
| `Spike.Rfc3161.Request` | builds `TimeStampReq` bytes, and posts nothing |
| `Spike.Rfc3161.Token` | parses a token and the response that carries one |
| `Spike.Rfc3161.Verify` | eight checks, at a moment the caller states |
| `Spike.Certificate` | the three things verification asks of a certificate |
| `Spike.Archive` | what is archived, and nothing else |
| `Spike.Record` | one sealed record, through the public API, for criterion 6 |

## The fixtures

`fixtures/generate.sh` builds a throwaway two-level CA and runs OpenSSL as a
timestamp authority. No private key survives the script, which is what makes
committing the rest safe.

| Fixture | Why |
|---|---|
| `live` | signer valid for ten years, signer and intermediate in the token |
| `stale` | **signer already expired**, token stamped while it was valid — criterion 4 |
| `bare` | `certReq` false, no certificates in the token at all — criterion 5 |
| `stamp1`, `stamp2` | two tokens over one record's digest, two signers — criterion 6 |
| `interop` | one token from a public authority, ECDSA on P-521 |

The root spans 2019 to 2046 so that a token stamped today verifies both at
wall-clock now and at its own `genTime`, and so that withholding the root is a
failure about the archive rather than about the calendar.
