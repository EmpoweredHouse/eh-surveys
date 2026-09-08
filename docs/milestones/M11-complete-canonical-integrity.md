# M11 — GATE: `complete/2`, Canonical, Integrity

Phase: 1 · Estimate: 4d · Status: done · Depends on: M10

## Goal

**The gate milestone.** The canonicaliser satisfies every frozen canon vector.
Everything downstream of the byte encoding depends on this holding.

## Read first

`spec/canon-v1.md` **in full** — this milestone implements it. `docs/design.md`
§5 for the iodata and `Inspect` decisions.

## Scope

In: `Canonical.V1.encode/1`, `Integrity`, `Submission.complete/2` and
`correct/3`, the `Inspect` redaction.

Out: ink geometry (`M12`), the flow half of the corpus (`M13`), persistence
(`M16`).

## Definition of done

- [x] **Every `canon` vector passes.** 53 of them. This is the gate.
- [x] `mix test` runs the canon corpus **by default** — the exclusion in
      `test_helper.exs` is removed for canon, and
      `scripts/conformance.sh` is updated to expect the canon half
      **green** and the flow half still red
- [x] `encode/1` returns **iodata**, flattened once by the caller
- [x] Decimals go through a scaled integer: a test asserts `-0.00005` encodes as
      `-0.0001`, which is the rule two runtimes disagree on
- [x] Key ordering is over UTF-8 bytes: the astral-key vector passes, and a test
      shows a UTF-16 code-unit sort would fail it
- [x] No serialiser dependency is introduced — `./scripts/core-only.sh` passes
- [x] Digests are algorithm-tagged from the first record
- [x] `verify/1` reads only the stored bytes; a test mutates the projection and
      shows verification still passes, then mutates one byte of the payload and
      shows it fails
- [x] `complete/2` prunes off-path answers, and `@opaque t()` means a submission
      cannot be hand-built
- [x] `correct/3` supersedes with a reason and both records remain readable
- [x] `defimpl Inspect` redacts `answers`, `ink` and `signed_payload`; a test
      asserts the redaction rather than trusting it

## If the corpus cannot be satisfied

**The specification is wrong and phase 0 is reopened** — do not adjust a vector
to match the implementation. Raise an ADR, correct `canon-v1` as a new version if
it is already published, and regenerate. A vector is never edited.

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix test --only conformance
    ./scripts/conformance.sh

## Decisions taken

- **The reference runner in a second language left CI.** `docs/adr/0006` kept
  `spec/vectors/runners-js/` to *demonstrate* that the corpus is executable
  outside Elixir; it did not say the demonstration had to be repeated on every
  build. `conformance.sh` was asserting a suite red that can never
  be anything else, because nothing is implemented on that side and nothing will
  be — which is not a test, and which trains a reader to expect red from the one
  gate whose entire job is to make red mean something. The runner stays in the
  tree, documented as run by hand. The Node toolchain step went with it, since
  it existed for nothing else.

- **The gate held. The corpus was right and the implementation was wrong,
  once.** `payload-select-many-sorted` hands the encoder an *unsorted*
  `select_many` and expects sorted bytes. I had read §4.2.2's "that
  canonicalisation happens before encoding" as an obligation on the producer
  and made the encoder **reject** an unsorted array; the vector says the
  encoder sorts. Corrected in the direction `CLAUDE.md` requires — the
  implementation changed, not the vector — and the module now says which way
  round it is and why. That was the only disagreement in 53 vectors.

- **`kind` names the entry point, not just the shape.** `encode/1` encodes §3
  and §4; `encode_payload/1` enforces §6 first. The corpus runner dispatches on
  the fixture's `kind`, because sending a payload vector to the value entry
  point would have tested the encoding while skipping every validation those
  vectors exist to exercise — seven of the fourteen payload vectors assert a §6
  rejection. `encode/1` additionally **refuses** an object carrying a `canon`
  member and points at the other function: the difference between them is every
  check in §6, and a lenient single entry point's failure mode is a payload
  that encodes cleanly while violating the §6.4.2 biconditional. Bytes that
  verify against their own digest and misstate what was asked are the worst
  artifact this project could produce.

- **Decimals go through an exact rational built from the IEEE bits, not through
  `abs(x) * 10_000`.** §3.3.2 says all encoding is performed on `m` using
  integer arithmetic only, and the obvious reading of §3.3.3 — multiply, then
  round — is wrong twice over. It overflows at the top of the range, where
  Erlang raises `badarith` rather than yielding an infinity, so the very values
  §3.3.10 exists to refuse become an exception; and it makes the half in
  §3.3.11 a property of binary floating point rather than of the clause. A
  float is exactly `mantissa × 2^exponent`, so `|x| × 10⁴` is an exact fraction
  and half-away-from-zero is `div(2n + d, 2d)`. **All eleven normative rows of
  §3.3.11 reproduce**, including `0.00005 → 0.0001` and `-0.00005 → -0.0001`.
  Checked against exact rational arithmetic in a second language before a line
  of Elixir was written, because getting this wrong is unrecoverable: it is
  baked into every digest ever taken.

- **Integers render their own digits.** Elixir's `Integer.to_string/1` would
  have been correct — it is decimal-only and arbitrary-precision — but §3.2.4's
  note asks an implementation to render digits itself rather than rely on a
  function that happens to behave, and the clause exists because one major
  runtime prints `1e+21`. Five lines, and the claim needs no caveat about the
  platform.

- **§3.4.3 was dead code, and coverage found it.** The unpaired-surrogate check
  ran *after* NFC — and `:unicode.characters_to_nfc_binary/1` fails on invalid
  UTF-8 too, so it always reported §3.4.2 and the §3.4.3 branch was
  unreachable. The order is now validity first, normalisation second, and the
  two clauses have a test each: an invalid **key** is a normalisation failure,
  an invalid **string** is not UTF-8. The corpus cannot carry either case,
  which is why `spec/vectors/README.md` says they must be tested at the API
  level — and why the API tests exist rather than being assumed.

- **`:plain` produces no bytes.** `complete/2` seals from `:sealed` up and
  stops at the projection for `:plain`, which is the zero-cost claim made
  concrete rather than asserted: a satisfaction survey canonicalises nothing.
  `verify/1` therefore has three failures and they mean different things —
  `:not_sealed`, `:unknown_algorithm` and `:digest_mismatch`. The middle one
  came out of the review: §7.5 makes adding an algorithm additive, so an older
  release will one day read a record written under a newer one, and reporting
  "cannot check" as "corrupt" would start an incident over a record that is
  fine.

- **The record is a view of itself.** `payload/1` reads only fields the
  submission already carries, so the bytes and the projection cannot disagree
  by construction. A test decodes the record's own bytes and re-encodes them,
  asserting a fixed point — which is what §9.3 asks a receiving server to do,
  and it is worth nothing unless our encoder is idempotent on its own output.

- **The review before the commit found eight defects, and six were the same
  shape as `M08`–`M10`'s: a promised error tuple with a silent exception path.**
  All eight are fixed, each with a regression test:

  | Fixed | Was |
  |---|---|
  | `flow_version` required from `:sealed` up | defaulted to `""` in the bytes, so a sealed record named no flow specification — against §6.3's whole purpose and §11.3's obligation to apply the version the record names |
  | a §6 rejection of caller data becomes an error list | `complete/2` **raised** `Canonical.Error` for an ink that did not match the path, out of a function whose contract is `{:error, [error]}`. Translated at the one place §6 is enforced rather than duplicating the ink rules where two copies would drift |
  | grid row keys checked against §5.1 | a grid answer's row keys became member names in the bytes unchecked; §6.4 defines them as keys and §5.3 requires rejection. It matters exactly where the encoder is the only check: §9.3, re-encoding a payload nothing of ours produced |
  | `correct/3` requires the predecessor to carry an id | wrote a correction referencing `nil` — and since supersession is recorded only on the successor, that link is unrecoverable from either side |
  | `verify/1` distinguishes `:unknown_algorithm` | called a record written under a future algorithm corrupt |
  | the `supersedes/1` doctest removed | hand-built the `@opaque` struct the module says nobody hand-builds, and a host copying it would fail its own Dialyzer gate |
  | a renamed member reports both halves | reported only the unexpected member, not the missing one — and a rename is the likeliest way to produce both at once |
  | `conformance.sh` distinguishes "could not run" | any environment failure printed the message that sends a reader to reopen a frozen specification |

- **A boundary assertion from `M10` failed, exactly as designed.** It asserted
  that no submission struct existed yet, and it went red the moment one did.
  Rewritten to assert what has not changed: the conversion exists and does not
  live in `Draft`. A test that fails when a milestone lands is doing its job;
  the thing to avoid is deleting it instead of moving it.

- **My own grep hid a red test for several minutes.** The gate output said
  `1 failure` and I was filtering for `failures`. Nothing in the repository
  changed as a result, but it is the second time in this project that a
  *checking* step was the weak link rather than the code, and it is worth
  writing down next to the neutrality gate that passed without checking.
