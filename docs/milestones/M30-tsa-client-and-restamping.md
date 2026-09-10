# M30 — The TSA client, the providers, and long-term re-stamping

Phase: 7 · Estimate: 5d · Status: in-progress · Depends on: M29, and M11 and M20

> This file is a **reservation**, not a work order, and it is written the way
> `M21`'s, `M22`'s, `M26`'s and `M29`'s were: the constraints that are already
> settled are recorded, so that the work order written when the work starts
> inherits them rather than rediscovering them. Whoever starts `M30` writes the
> rest, and `CLAUDE.md`'s rule applies — if these reads are not enough to
> begin, fixing this file is the first task.
>
> It is unusually well supplied, because `M29` was a gate rather than a
> milestone and its whole output was constraints for this one. Which raises the
> opposite risk to the usual: a reservation this specific can read like a
> design, and the parts of it that are *measured* are marked as measured. The
> pattern's own limit still holds — a reservation records the arguments
> somebody has already had, not a survey of the ones still waiting. `M22`,
> `M26` and `M29` each missed one. Expect one here too.

## Goal

Ship `:timestamped`: request a token over a record's digest, verify one years
later against an archived chain, store both, and re-stamp on demand. No
scheduler, and nothing started by the library.

## Read first

**`docs/adr/0030` in full**, which is `M29`'s output and most of this
milestone's brief: the verdict, the seven criteria as answered, the archival
list, where the seam falls and why, and the four things it says `M30` must get
right. Then ADR 0016 (what `M30` was reduced to, and the one word ADR 0030
narrowed), ADR 0018 (why the client is not core), ADR 0022 (a sealed row is
never touched) and ADR 0025 (Ecto is a driver). `docs/design.md` §1's ladder
table and §1.1 (both corrected by ADR 0030 — a stated tolerance, and a
presumption that is the authority's rather than the protocol's), §1.2's
`:timestamped` bullet, §2.2's reservation (a timestamp is **two** things to
store) and §4 (transport stays out). `spec/canon-v1.md` §6.8.1 (a third-party
timestamp is recorded outside the payload) and §7.5 (a second digest over the
same immutable bytes is additive). Current `EhSurveys.Config`,
`EhSurveys.Assurance`, `EhSurveys.Integrity` and `EhSurveys.Submission`.

And `spikes/m29-rfc-3161/`, which is where every claim below was measured. Run
its suite before arguing with any of them; `mix spike.report` is where the
cost number comes from. It is a spike and may be thrown away — this milestone
is not obliged to keep a line of it.

## What is already settled, and is not to be reopened

**The seam falls at transport.** ADR 0030's decision. The behaviour is in the
**core**, because a behaviour is a module with callbacks and costs nothing, and
because `EhSurveys.Config` has been reading `:timestamp_client` since `M08`
while `EhSurveys.Definition.publish/2` refuses a `:timestamped` definition
without one — and no module anywhere says what such a client must implement.
The ASN.1, the request builder and the verifier are in the **package**, because
no host should be asked to write a CMS verifier to check its own records. One
reference implementation over `:httpc` ships in the package for hosts that
would rather not write a client; `:httpc` is an OTP application, so this is
still zero hex dependencies.

**Verification is not a callback.** It follows from the above and is worth
stating separately, because it is the mistake the shape invites: a behaviour
whose implementer had to verify a token would be a behaviour asking a host for
ASN.1. The host's half is the round trip.

**Certificate validity is judged at the token's `genTime`, never at now.**
Measured, in both directions, in `Spike.Criterion34Test`.
`:public_key.pkix_path_validation/3` has **no option** for the moment to judge
at — `max_path_length`, `verify_fun` and the policy set — and judges against
`calendar:universal_time()`. So the caller answers the validity question itself
and narrows exactly one `verify_fun` outcome, `{:bad_cert, :cert_expired}`,
having already answered it. Every other reason still fails.

**`extKeyUsage` must be recognised by the `verify_fun` and checked by the
caller.** Measured. OTP does not process the extension and RFC 3161 §2.3
requires a TSA certificate to mark it critical, so the obvious implementation
refuses every token there is. The reverse mistake — a `verify_fun` accepting
every extension it does not recognise — is the quiet one.

**Three shapes occur in the wild and all three must be handled.** Measured
against one public authority, which is why the count is a floor: both
`SignerIdentifier` forms; both ESS attribute versions, since that authority
sends RFC 2634's `signingCertificate` rather than RFC 5035's
`signingCertificateV2`; and ECDSA as well as RSA, where an EC public key
without its curve makes `:public_key.verify/4` **raise** rather than return
false.

**No undocumented OTP module on the critical path.** `public_key` ships a
compiled CMS ASN.1 module and does not document it; ADR 0030's criterion 7
refuses to rest a decades-long promise on it. The reader is ours, and OTP's is
worth keeping as a **test oracle** — which is what the spike does.

**The token is outside the payload, and the archive is beside the record.**
`canon-v1` §6.1 is frozen at fifteen members, §6.8.1 puts a third-party
timestamp outside the payload, and `Canonical.V1.encode_payload/1` refuses a
sixteenth with §4.1.6. A stored token is **not verifiable on its own**: the
chain has to be there and the trust anchor is never inside the token, except
where the authority is its own root — and a self-signed certificate that
arrived with the thing it vouches for vouches for nothing. `design.md` §2.2
reserves both, and ADR 0022 is why neither can be a column on `submissions`.

**Re-stamping is an append.** Measured: two tokens over one record's immutable
bytes, both verifying, both binding to the same digest, with the record
byte-identical before and after. The permitted class of operation is already
proved at the database — `eh_surveys_protect_submission` raises on any update
of a finalized sealed row while `submission_hashes` accepts a second row over
the same bytes.

**No scheduler.** ADR 0016, and ADR 0030 did not touch it. Re-stamping is a
function a host calls from its own worker. The library starts nothing.

**No provider is named or recommended.** `design.md` §1.1, as corrected: the
protocol is free, and what a paid authority sells is a trust anchor a future
reader will accept and an undertaking to still exist. The library says what the
level proves and lets the host choose.

## The decision this milestone must not make by accident

**Revocation information, and whether `:timestamped` says what it proves.**

ADR 0030 names it as the largest thing the spike did not implement, and it is
here because it is the one decision that gets made by not making it. Once a TSA
certificate has expired, nothing in `M29`'s archive says whether it had been
revoked *before* it expired — and a CRL will not answer either, because a CA
stops listing certificates that have expired. Long-term validation profiles
archive revocation information as of the moment of stamping for exactly this
reason.

So there are two honest outcomes and one dishonest one. Either the archive
gains revocation data captured at stamping time, with the verification path
consuming it — or the ladder table says plainly that `:timestamped` proves the
content existed at a moment **without** proving the signer was in good standing
at that moment. Shipping the second while the table implies the first is the
outcome to avoid, and it is what happens if nobody decides.

`Spike.Archive` deliberately carries no field for it, on the principle that a
field nothing reads makes an archive look complete while changing nothing. That
principle is not an argument for either outcome; it is why the absence is
visible instead of hidden.

Two more worth deciding deliberately rather than in passing while that happens.

**Where the archived chain lives.** A `bytea` column of concatenated DER beside
each token, or a certificate relation keyed by digest with a join. Certificates
are shared across many tokens and a decades-long archive stores each one once,
which argues one way; a chain that can never be reassembled wrongly argues the
other. Neither shape is `jsonb`, so §2.4's five places are unaffected either
way — which is exactly why this can be settled by whoever types first.

**Whether `EhSurveys.Integrity` gains a second algorithm.** A re-stamp taken in
2046 will want a digest stronger than SHA-256, and `Integrity.algorithms/0`
returns one. `canon-v1` §7.2 fixes SHA-256 *for this version* and §7.5 makes
adding one additive — a second digest over the same immutable bytes, never a
replacement — so this is permitted and is not a `canon-v2` question. It is
still a core change with a vector corpus behind it, and doing it here because
a re-stamp needed it would be doing it in the wrong milestone.

## Definition of done

To be written when the work starts. Whatever else it contains: the proof
proper is about verification after the vendor is gone, not about a token being
fetched — `M29` set that bar and this milestone inherits it rather than
lowering it.

## Decisions taken

None yet.
