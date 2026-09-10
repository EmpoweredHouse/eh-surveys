# 0030 — RFC 3161 on the BEAM: go, and the seam falls at transport

Date: 2026-09-10 · Status: **accepted** — proposed by the implementer, ratified
by the maintainer, which is the only way a decades-long undertaking gets taken
· Records the `M29` gate · Narrows one word in ADR 0016 · Amends
`docs/design.md` §1, §1.1 and §2.2 · Concerns `M30`

## Context

`M29` is a gate, and the thing it gates is a commitment: `:timestamped` is the
first rung of the ladder that costs money, and the records it stamps are kept
for decades. Shipping a client means undertaking to verify those tokens for as
long as they are retained — long after the authority's certificate has expired,
possibly after the authority itself is gone.

So the question was never whether a token can be fetched. `docs/milestones/M29`
says why in its own words, and the criteria it set before any code existed put
the weight on the half that outlives the vendor: verification years later, the
archived chain, and re-stamping. Those criteria were committed on their own,
ahead of the evidence, because a criterion chosen after a spike is a criterion
chosen to be met.

The spike is `spikes/m29-rfc-3161/`. It has no hex dependency, runs offline,
and its fixtures are committed — including the one no public authority can
supply, a token whose signer certificate expired in the six seconds after it
was issued. One request went to a public authority, `https://freetsa.org/tsr`,
carrying the SHA-256 digest of 32 random bytes and nothing from this
repository.

## The criteria, as answered

**1 — a token this repository did not produce is parsed, whole. Met.** Every
`TSTInfo` member is reached, across five tokens from OpenSSL's authority and
one from a public one. Two members are reached because they are easy to lose:
`accuracy`, without which "no later than this moment" claims a precision the
token never asserted, and the *text* of `genTime`, discussed below.

**2 — the token binds to our digest, and to no other. Met.** The
`messageImprint` is the raw bytes behind `EhSurveys.Integrity.digest/2`'s
tagged form, byte for byte, with no re-encoding of anything (`canon-v1` §7.1,
§8.2). The request we build over that digest is **bit-identical** to the one
OpenSSL builds over the same digest, which is a stronger statement than a
round trip through our own code.

**3 — the signature verifies from archived material alone. Met.** No socket,
no CRL fetch, no OCSP round trip, no operating-system trust store; asserted by
verifying with `inets` and `ssl` stopped. CMS `SignedData` is opened, the
signed attributes are re-tagged rather than re-encoded, `content-type` and
`message-digest` are checked, and the signer is located by whichever
`SignerIdentifier` form the token used.

**4 — a token whose certificate has expired still verifies, and the naive
check fails. Met, and it is the finding the milestone existed for.** The same
token, the same archive, in the same test: verification judged at the token's
`genTime` succeeds, and judged at wall-clock now it fails. OpenSSL agrees in
both directions — `openssl ts -verify` refuses the fixture, and accepts it
with `-attime` set to `genTime`.

The mechanism is not incidental and is the single most important thing this
ADR has to hand `M30`. `:public_key.pkix_path_validation/3` has **no option
for the moment to judge validity at** — its options are `max_path_length`,
`verify_fun` and the policy set — and it judges against
`calendar:universal_time()` inside `pubkey_cert:validate_time/3`. Which is
right for a TLS handshake and wrong for a record. So the caller must answer
the validity question itself, at `genTime`, and narrow exactly one
`verify_fun` outcome — `{:bad_cert, :cert_expired}` — having already answered
it. Every other reason still fails.

**5 — every archived item is shown to matter. Met, and the list is shorter
than expected.** Three certificates and one non-certificate:

| Archived | Why it cannot be dropped |
|---|---|
| the trust anchor | withheld, nothing leads to something trusted. It is never in the token, except where the authority *is* its own root — and a self-signed certificate that arrived with the thing it vouches for vouches for nothing |
| every intermediate | withheld, the chain does not reach the anchor. A token may carry them and may not |
| the signer's certificate | withheld, there is nothing to verify the signature with. A token carries it only if `certReq` was true, which is a request-time choice somebody made once, years ago |
| the record's own bytes and tagged digest | not in the archive and must not be. `EhSurveys.Submission` holds them; a copy here would be a second source of truth about what was stamped, which is what `M22` refused for the evidence bundle |

Two things are **not** on the list, and each absence is a finding:

*No clock.* The moment to judge validity at is `genTime`, and `genTime` is
inside the token and covered by its signature. An archive recording "this was
valid at" would be an archive that can be wrong about it.

*No revocation data* — and this is the largest thing the spike did not do.
Once a TSA certificate has expired, nothing in this archive says whether it had
been revoked before it expired, and a CRL will not answer either, because a CA
stops listing certificates that have expired. Long-term validation profiles
archive revocation information as of the moment of stamping for exactly this
reason. `Spike.Archive` carries no field for it, deliberately: a field nothing
reads would make the archive look complete while changing nothing. It is named
here so it cannot be lost, and it is part of what a *go* commits to.

**6 — re-stamping is an append, and the record does not move. Met.** Two
tokens over one sealed record's immutable bytes, from two signers, the first
of which has since expired; both verify, both bind to the same digest, and the
record's bytes and tagged digest are byte-identical before and after. The
record was built through the documented API — `Definition.publish/1`, `Draft`,
`Submission.complete/2` — and nothing from the core's test support, which is
not on the spike's load path.

Nothing about it needs a payload member, and the frozen encoder proves that
rather than the ADR asserting it: `Canonical.V1.encode_payload/1` refuses a
sixteenth member with §4.1.6. So a token is a row beside the record, exactly as
the reservation said, and the class of operation is already proved permitted at
the database — `eh_surveys_protect_submission` raises on any update of a
finalized sealed row while `submission_hashes` accepts a second row over the
same bytes.

**7 — the cost is bounded, and nothing undocumented is load-bearing. Met, and
the number is smaller than the argument assumed.** `mix spike.report` derives
it from the compiled modules rather than from a list somebody keeps:

- **1733 lines, of which 1054 are code**, across seven modules. Roughly forty
  per cent is documentation, which is the ratio the rest of this repository
  keeps.
- **five functions from `public_key`** — `pkix_decode_cert/2`,
  `pkix_encode/3`, `pkix_is_issuer/2`, `pkix_path_validation/3`, `verify/4` —
  and **three from `crypto`**. All reference API. Plus the records in
  `public_key/include/OTP-PUB-KEY.hrl`, which is a published include file.
- **no CMS decoder, no `asn1` runtime, no socket, no hex package.**

That last line is the one that took work. OTP's `public_key` ships a compiled
ASN.1 module for the Cryptographic Message Syntax,
`CryptographicMessageSyntax-2009`, and it decodes a timestamp token correctly
today. **It is not documented API**: nothing in `public_key`'s reference names
it, no function exposes it, and `public_key:der_decode/2` rejects
`SignedData`, `ContentInfo` and `TSTInfo` alike. A promise to verify a record
for thirty years cannot rest on a module name in somebody else's release that
no document obliges them to keep — that is `canon-v1` §7.4's argument about
untagged digests, one layer up. The spike calls it in exactly one place, a
test, as an **oracle** to check the hand-written reader against, and a test
asserts over the compiled call graph that nothing shipped calls it.

## Two findings the criteria did not ask for

**`extKeyUsage` fails every timestamp certificate by default.**
`pkix_path_validation/3` does not process the extension, and RFC 3161 §2.3
requires a TSA certificate to mark it *critical* — so OTP hands it back to the
`verify_fun` as an unprocessed critical extension and the obvious
implementation refuses every token there is. It is a fair division of labour,
OTP validating paths rather than purposes, and it is not discoverable from the
documentation. A package that missed it would fail against *all* authorities
rather than some, which is at least a loud failure; the reverse mistake, a
`verify_fun` that accepts every extension it does not recognise, is the quiet
one.

**The one network request paid for itself immediately, and that is an argument
about spikes rather than about RFC 3161.** Every certificate OpenSSL issued
locally is RSA. The public authority signs with ECDSA on P-521, and an EC
public key is a point on a curve: the point without the curve is not a key, and
`:public_key.verify/4` raises `ArgumentError` rather than returning `false`. So
the verifier was wrong, in the one code path it must never be wrong in, while
its whole suite was green. Criterion 1's insistence on "a token this repository
did not produce" was the right instinct and was still not enough — one
independent implementation is not interoperability.

## What is free, and what the money is actually for

Worth saying because the interoperability request went to a *free* authority
and the ladder table says `:timestamped` costs a non-zero amount per document.
Both are true, and the reconciliation is the useful part.

The **protocol** is free. A token from `freetsa.org` verifies through exactly
the same eight checks as any other, and this spike's verifier accepted one. No
part of RFC 3161 charges for anything, and nothing in the package would.

What the money buys is a **trust anchor somebody else will accept** and an
authority that outlives the record. The free authority runs its own root, which
is in no operating-system trust store — measured, and asserted in
`Spike.InteropTest`. So a host relying on it is not buying a presumption; it is
undertaking to persuade every future reader to trust a root that reader has
never heard of, in a dispute where the other side has every reason not to. It
is also not a qualified trust service under eIDAS, has no service level, and
makes no undertaking to exist in thirty years — which is the interval that
matters, since the whole point of the rung is a record nobody has needed to
prove yet.

So §1's "non-zero" is a statement about the rung as it is meant to be used,
not about the protocol, and it stands. A free authority is a legitimate choice
for a host that wants ordering evidence rather than a legal presumption, and
the honest way to offer it is what this library already does everywhere else:
say what the level proves and let the host decide. `M30` names no provider and
recommends none.

## Two findings that belong to the specifications rather than to the code

**`genTime` has no fixed width, and reformatting it would rewrite evidence.**
DER forbids a trailing zero in the fraction, so an authority stamping at .790
writes `.79` and one stamping at .800 writes `.8`; the public authority writes
no fraction at all. `canon-v1` §6.8 requires `submitted_at` to carry exactly
three fractional digits — a rule about *our* member, and applying it to a
`genTime` would reformat somebody else's assertion. So a stored token's moment
is kept as the authority wrote it, beside the parsed value and not instead of
it.

**A timestamp's moment is a moment plus a tolerance, or a moment with no
stated tolerance at all.** `docs/design.md` §1 says `:timestamped` proves "the
content existed no later than a stated moment". The stated moment carries
`accuracy`, and where an authority states none — as the public one does — the
token itself bounds nothing, and the only bound is whatever the authority's
policy promises. §1 and §1.1 are corrected to say so. It is not a small
distinction for a document whose point is a legal presumption.

## The decision

**Go**, on the evidence above, and with the two decisions the milestone
required taken deliberately rather than in passing. Recommended by whoever ran
the spike and accepted by the maintainer, separately — because the evidence is
the implementer's to produce and the undertaking is not theirs to give.

**Where the seam falls: at transport, not at cryptography.** The reservation
asked whether a *go* commits to a package or to a behaviour with one shipped
implementation, and observed that ADR 0018's reasoning cuts both ways. The
evidence resolves it, because it shows the two halves are not the same kind of
thing:

- *Getting a token* is an HTTP `POST` of `application/timestamp-query`. The
  request is 69 bytes this library builds and the response is bytes it parses;
  nothing in between is ours. A host that has an HTTP client has already
  solved retries, proxies, timeouts and observability, and `docs/design.md` §4
  keeps transport out for that reason. This half is a **behaviour** — and the
  core already has half of that seam with nothing behind it, since
  `EhSurveys.Config` reads `:timestamp_client` and `Definition.publish/2`
  refuses a `:timestamped` definition without one, while no module anywhere
  says what such a client must implement. Naming it is `M30`'s, in the core,
  where it costs nothing.
- *Verifying a token* is ASN.1, CMS, certificate-path validation and the
  moment question above. It is a thousand lines nobody should write twice and
  no host should be asked to implement. This half is the **package**.

So: both, split there. A host that already buys timestamps from its own
provider implements the behaviour and needs nothing of ours to obtain a token —
and needs the package to verify what it holds, which is the honest deal rather
than a hidden one. A host wanting `:signed` and no vendor bill acquires
nothing, which is ADR 0018 unchanged.

**What a host configures, and what it stores.** The two halves are configured
differently and the difference is not a detail:

`:timestamp_client` is a **module**, and it is the only thing that goes in
`config.exs`. What that module needs — an endpoint, and for a paid provider an
API key, HTTP credentials or a client certificate for mutual TLS — is the
host's, in the host's own configuration, and this library never sees it. That
is not squeamishness about secrets; it follows from not owning the transport. A
library that took the URL would then own the retry, the proxy and the timeout,
and would be one release behind whatever its providers changed.

The archived chain is **not configuration**. It is data, stored per record
beside the token. A trust anchor in `config.exs` would be an anchor that
changes when somebody edits a file, and a record has to verify against the
anchor that was valid when it was stamped rather than against whatever the
deployment trusts this year. This is the same reasoning `canon-v1` §6.2 gives
for putting `assurance` inside the payload: a record states its own terms
rather than depending on a value that may have moved on.

**This narrows one word in ADR 0016.** That ADR reduced `M30` to "requesting,
verifying, archiving and re-stamping on demand". *Requesting* means building
the request and parsing the response. The round trip belongs to the host's
client or to the one reference implementation the package ships over `:httpc`
— an OTP application, so still no hex dependency — for hosts that would rather
not write one. ADR 0016 keeps its text, as a closed record should; this is
where the narrowing is recorded.

**Had the verdict been no-go**, the seam ships in this phase rather than being
deferred, and the reasoning is the same asymmetry. A deferred seam leaves
`Config.timestamp_client` naming a contract nobody can write and
`publish/2` refusing definitions on the strength of it, which is the worse of
the two states: a configuration key that gates publication and specifies
nothing. The behaviour is cheap and correct either way — what a no-go would
have withheld is the verification half, and `:timestamped` would then have
meant "your provider's client, your provider's verification", stated plainly in
the ladder table rather than implied.

## Consequences

**`M30` inherits a decided shape and four things it must get right.** The
moment validity is judged at is `genTime`, not now. `extKeyUsage` must be
recognised by the `verify_fun` and checked by the caller. `SignerIdentifier`
has two forms and both occur. The ESS attribute has two versions — the public
authority sends RFC 2634's `signingCertificate`, not RFC 5035's
`signingCertificateV2` — and a verifier that understood only the newer one
would skip the check rather than fail it.

**The archive is a second thing to store, and `docs/design.md` §2.2's
reservation is corrected to say so.** It reserved "submission timestamps
(M30)". A stored token is not verifiable on its own: the chain has to be there,
and the anchor is never in the token. Whether the chain is a `bytea` column of
concatenated DER beside each token or a certificate relation keyed by digest
with a join — certificates are shared across many tokens, and a decades-long
archive stores each one once — is `M30`'s to decide and this ADR does not.
Neither shape is `jsonb`, so the five permitted places are unaffected.

**Revocation information is an open question with a name.** `M30` either
archives it as of the moment of stamping, or documents that `:timestamped`
proves existence at a moment without proving the signer was in good standing —
and the ladder table says which. It is not a detail to discover during
implementation, which is why it is here.

**The spike stays.** On *go* it is superseded by `M30` and may share no code
with it; a spike is allowed to be thrown away, which is what separates it from
a first draft. It stays because the ADR's central claim — that a token whose
certificate expired in 2026 still verifies — must be re-runnable rather than
believed, and because `mix spike.report` is where the cost number above comes
from.

**Nothing shipped changed.** No core code, no migration, no schema version, no
`Store` callback, no `Access` action, no `jsonb` column, and no edit to
`spec/`. The publication gate for `:timestamped` landed in `M21` and needed
nothing.

## Alternatives considered

**Generate the ASN.1 modules with `asn1ct`.** It works and costs no hex
dependency: the CMS sources ship with OTP and `asn1ct` is an OTP application.
It costs a build-time code generator, a generated module in the tree or a
custom Mix compiler, and the `asn1` application at runtime. It also decodes
into records and re-encodes when you need bytes back — and CMS verification is
a signature over *particular* bytes, which is `canon-v1` §8.2's rule about our
own records in somebody else's format. A reader that hands back the slice it
parsed cannot disagree with the signer about what was signed; one that
re-encodes can. Rejected for a thousand lines we own.

**Lean on `CryptographicMessageSyntax-2009`.** Rejected above: correct today,
undocumented, and load-bearing for thirty years. Kept as a test oracle, which
is the honest use of it — a test that stops compiling when OTP renames a module
costs an afternoon; a verification path that stops working costs a record.

**No-go, with an external-service adapter.** The branch `IMPLEMENTATION.md`
reserved, and it was real: it stops being the right answer because the cost
came in at a thousand lines of documented-API code rather than at an ASN.1
stack, and because the alternative is not free. An adapter over somebody's
verification service moves the decades-long promise to a third party whose
business is not being around in 2056, and it puts a network call in the path of
"is this record still good", which is precisely the operation that has to work
when the network does not.

**A sixteenth payload member.** Never available. `canon-v1` §6.1 is frozen at
fifteen and §6.8.1 puts a third-party timestamp outside the payload; the
encoder refuses, and a shape needing it is a `canon-v2` question rather than a
milestone.

## Sources

- RFC 3161, *Internet X.509 Public Key Infrastructure Time-Stamp Protocol
  (TSP)* — §2.3 on the TSA certificate's critical `extKeyUsage`, §2.4.1 on
  `certReq` and the nonce, §2.4.2 on `TSTInfo`, `accuracy` and the single
  signer, §3.4 on the HTTP content types.
- RFC 5652, *Cryptographic Message Syntax* — §5.3 on `SignerInfo`, §5.4 on the
  signature being taken over the signed attributes encoded as a `SET OF`, and
  §11.1 and §11.2 on the `content-type` and `message-digest` attributes.
- RFC 5035, *Enhanced Security Services: Update* — `signingCertificateV2`; and
  RFC 2634 §5.4 for the earlier `signingCertificate`, which a public authority
  still sends.
- RFC 5280, *X.509 PKI Certificate and CRL Profile* — certificate path
  validation, and the reason an expired certificate is not listed on a CRL.
- Erlang/OTP 28 `public_key` reference documentation, and
  `public_key/include/OTP-PUB-KEY.hrl`. The absence of a documented CMS
  decoder was checked rather than assumed: `der_decode/2` raises for
  `SignedData`, `ContentInfo` and `TSTInfo`, and a test asserts it.
- The evidence itself: `spikes/m29-rfc-3161/`, 63 tests, offline.
