# eh_surveys_tsa

The optional RFC 3161 half of `:timestamped`: **verify a token years after the
authority's certificate expired, and re-stamp on demand.** Obtaining a token is
a 69-byte `POST` and belongs to the host; verifying one is a thousand lines of
ASN.1, CMS and certificate-path validation, and belongs here. That split is the
whole shape of this package (`docs/adr/0030`).

**Zero hex dependencies**, like the core. Everything it needs is an OTP
application — `crypto`, `public_key`, and `inets` and `ssl` for the one
reference client — and `scripts/tsa.sh` is the gate that keeps it that way. A
consumer who wants `:signed` and no vendor bill never installs this
(`docs/adr/0018`).

## Install

```elixir
[
  {:eh_surveys, "~> 0.1"},
  {:eh_surveys_tsa, "~> 0.1"}
]
```

The core is not optional: this package stamps and verifies records the core
produces. Neither is published yet — until the first release both lines are a
`path:` to their directory in a clone of this repository. Nothing else follows
either of them into your lock file.

## What a host does

Three functions, and which one you call depends on whether you already buy
timestamps.

```elixir
# 1. A client, which is the only thing that goes in config.exs.
config :eh_surveys, timestamp_client: EhSurveys.Tsa.Client.Httpc

# 2. Stamp a sealed record. The anchors are yours, and they are archived
#    with the token — see below.
{:ok, timestamp} =
  EhSurveys.Tsa.stamp(record,
    anchors: [File.read!("priv/tsa/provider-root.der")],
    client_opts: [endpoint: System.fetch_env!("TSA_URL")]
  )

# 3. Store it beside the record. Nothing about the record changes.
{:ok, ^timestamp} = MyApp.Store.put_timestamp(timestamp, repo: MyApp.Repo)

# 4. Years later, from the row and nothing else.
{:ok, verdict} = EhSurveys.Tsa.verify(timestamp, EhSurveys.Submission.digest(record))
verdict.gen_time      # what the authority asserted
verdict.accuracy      # the tolerance it asserted, or nil if it stated none
verdict.judged_at     # the moment validity was judged at: genTime, not now
```

A host that already has a provider skips step 1 and 2 and calls
`EhSurveys.Tsa.accept/3` with the bytes it holds. That is the honest deal
rather than a hidden one: such a host needs nothing here to *get* a token and
needs all of this to check one.

## The endpoint is not configuration, and the anchor is not either

Two different reasons, and both matter.

`:timestamp_client` is a **module** and it is the only thing in `config.exs`.
What that module needs — an endpoint, an API key, HTTP credentials, a client
certificate for mutual TLS — is the host's, in the host's own configuration,
and this library never sees it. A library that took the URL would then own the
retry, the proxy and the timeout, and would be one release behind whatever its
providers changed (`docs/design.md` §4).

The archived chain is **data**, stored per record beside the token. A trust
anchor in `config.exs` would be an anchor that changes when somebody edits a
file, and a record has to verify against the anchor that was valid when it was
stamped rather than against whatever the deployment trusts this year. It is the
same reasoning `canon-v1` §6.2 gives for putting `assurance` inside the
payload: a record states its own terms.

So the anchor is an argument to `stamp/2`, it is never taken from the
authority's response, and it is written into the row. A self-signed certificate
that arrived with the thing it vouches for vouches for nothing.

## Verification touches nothing

No socket, no CRL fetch, no OCSP round trip, no operating-system trust store.
That is not a design preference: a verification that reached the network would
be a verification that stops working the year the authority's web server does,
and "is this record still good" is precisely the question that has to be
answerable when the network is not. `EhSurveys.Tsa.OfflineTest` asserts it by
verifying a stored token with `inets` and `ssl` **stopped**.

**Certificate validity is judged at the token's own `genTime`.**
`:public_key.pkix_path_validation/3` has no option for the moment to judge at
and judges against the wall clock — right for a TLS handshake and wrong for a
record. A record kept for thirty years outlives every certificate in its
chain, so a verifier that asked about *now* would report every one of its own
records as unverifiable on a Tuesday when a certificate quietly rolled over.
`EhSurveys.Tsa.ExpiredTest` asserts both directions over one token.

## Re-stamping

`EhSurveys.Tsa.stamp/2` again, and a second row beside the record. There is no
`restamp/2` because there is no second operation: the record does not move, and
`canon-v1` §7.5 already requires that shape of a second digest over immutable
bytes.

What it buys is **independence** — a second authority's assertion over the same
bytes, so a record does not rest on one authority surviving or one certificate
being sound. What it does not buy is an extension of the earlier token's
moment: a token taken in 2036 proves the content existed no later than 2036.
Extending the earlier claim is an archive timestamp over the previous token,
which is what the long-term validation profiles do, and it is not what this
ships.

## What `:timestamped` does not prove

Two things, and both are properties of RFC 3161 rather than of this package.

**The moment is a moment plus a tolerance, or a moment with no stated tolerance
at all.** A token states `genTime` and may state an `accuracy`; where it states
none, the token bounds nothing and the only bound is the authority's own
policy. A reader that reported `genTime` as exact would claim a precision the
token declined to, so `verdict.accuracy` is `nil` rather than `0`.

**It does not prove the signing authority was in good standing at that
moment.** Nothing in a token says whether the signer's certificate had been
revoked, and a revocation list consulted later does not settle it: a CRL speaks
for the moment it was issued, and RFC 5280 §5 permits a CA to drop an entry once
the certificate has expired — so a later CRL that lists the certificate proves
it *was* revoked, while one that does not proves nothing. Only evidence
captured at the moment of stamping settles it. `docs/adr/0031` takes that
decision, says why capturing it is an HTTP fetch this library does not make, and
says what a host that needs more does instead.

**No provider is named or recommended here.** The protocol is free and a token
from a free authority verifies through exactly the same checks. What a paid
authority sells is a trust anchor a future reader will accept and an
undertaking to still exist when the record is finally disputed. The library
says what the level proves and lets the host choose (`docs/design.md` §1.1).

## The reference client is a starting point, not a recommendation

`EhSurveys.Tsa.Client.Httpc` is one `POST` over OTP's HTTP client, for the
first hour and for a small deployment. A host that already has an HTTP client
has already solved retries, proxies, timeouts, connection reuse and
observability, and its own client is better than this one by definition —
`EhSurveys.Timestamp.Client` is one callback and takes about fifteen lines.

## No scheduler, and nothing started

Re-stamping is a function a host calls from its own worker; the library starts
nothing (`docs/adr/0016`). Which records are owed a token is
`EhSurveys.Store.list_unstamped/3`, and which of them to stamp and when is the
host's — the same division `EhSurveys.Policy` keeps for staleness.

## Where the ASN.1 came from, and why it is ours

`public_key` ships a compiled CMS module and does not document it. It decodes a
timestamp token correctly today, and a promise to verify a record for thirty
years cannot rest on a module name in somebody else's release that no document
obliges them to keep — `canon-v1` §7.4's argument about untagged digests, one
layer up. So the reader is ours, and OTP's is kept as a **test oracle**:
`EhSurveys.Tsa.OracleTest` checks one against the other and asserts over the
compiled call graph that nothing shipped reaches it.

## Fixtures

`test/fixtures/generate.sh` produces every local fixture from a throwaway CA,
including the one no public authority can supply: a token whose signer
certificate was valid for six seconds and has expired. The script is committed
with its output, so the finding is re-runnable rather than asserted, and the
suite runs on a machine with no OpenSSL at all.

Three files it cannot produce came from one request to a public authority in
`M29` and are committed beside them, because one independent implementation is
not interoperability.
