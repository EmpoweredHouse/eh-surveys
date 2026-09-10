# M30 — The TSA client, the providers, and long-term re-stamping

Phase: 7 · Estimate: 5d · Status: done · Depends on: M29, and M11 and M20

> This file was a **reservation** until the work started, written the way
> `M21`'s, `M22`'s, `M26`'s and `M29`'s were: the constraints already settled
> were recorded, so that the work order written later inherited them rather
> than rediscovering them. Everything from "What the milestone builds" down was
> written when the work began, and everything above it is unchanged.
>
> It was unusually well supplied, because `M29` was a gate rather than a
> milestone and its whole output was constraints for this one. Which raised the
> opposite risk to the usual: a reservation this specific can read like a
> design, and the parts of it that are *measured* are marked as measured.
>
> The pattern's own limit held for the fourth time — a reservation records the
> arguments somebody has already had, not a survey of the ones still waiting.
> `M22` missed which action an export asks, `M26` its second carry gate, `M29`
> where the request bytes are posted. **The one missed here is that the gate
> resting on the missing contract checks nothing.** This file says, correctly,
> that `EhSurveys.Config` has read `:timestamp_client` since `M08` while no
> module says what it must implement — and does not notice that
> `Definition.publish/2` therefore refuses a `:timestamped` definition on a
> test `EhSurveys.Config.configured?/2` cannot fail: `timestamp_client: 42`
> publishes today. A second, smaller one is under "Decisions taken": what an
> evidence bundle of a `:timestamped` record does and does not carry.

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

## What the milestone builds, and where each piece lives

Written when the work started. The seam is ADR 0030's and is not reopened
here; what follows is what falls on each side of it, because "a behaviour in
the core and the cryptography in a package" does not by itself say who holds
the archive, who checks the configuration, or which of these is a `Store`
callback.

**In `packages/eh_surveys` — and it carries no ASN.1, no certificate and no
`:public_key` call.** That sentence is the invariant this milestone is
likeliest to break, so it is a criterion below rather than an aspiration.

- `EhSurveys.Timestamp.Client` — the behaviour `EhSurveys.Config` has been
  reading since `M08` with nothing behind it. **One callback**: bytes in,
  bytes out. A behaviour with a second callback would be a behaviour asking a
  host for something that is not a round trip.
- `EhSurveys.Timestamp` — the stored artifact: which record, the tagged digest
  the token binds to, the token, the archived chain, and the moment. It is
  data, and building one needs nothing that can parse a token, which is what
  makes it core.
- `EhSurveys.Timestamp.Candidate` — a record at `:timestamped` that has no
  token yet. Why that state exists at all, and why it is named rather than
  papered over, is under "Decisions taken".
- Three `EhSurveys.Store` callbacks, taking the count from sixteen to
  nineteen: the append, the read, and the page of records still owed a token.
  `M22`, `M26` and `M29` added none, and adding three is the largest change to
  that contract since `M20` — so each is argued individually below and the
  count is a criterion.
- `EhSurveys.Store.Submission.to_candidate/1`, beside `to_seal/1` and for the
  same reason: *which* hash row is the record's digest is a `canon-v1` §7.5
  rule with a reading in it, and two implementations answering that separately
  is two places to get it wrong.
- One correction to `EhSurveys.Definition.publish/2`, under criterion 6.

**In `packages/eh_surveys_tsa` — new, the fourth package, the name ADR 0002
reserved and ADR 0018 kept.** The DER reader, the request builder, the token
parser, the verifier, the certificate reader, and one reference client over
`:httpc`. Zero hex runtime dependencies, which is a gate here and not a
measurement.

**In `packages/eh_surveys_postgres` — schema version 5.** One table and one
trigger function. `v01.sql`…`v04.sql` stay frozen byte for byte, and the new
table's triggers are its own function rather than a replacement of
`eh_surveys_protect_content`, the way `M20` did it for tombstones.

**In `packages/eh_surveys_web` — nothing.** ADR 0019 requires that the router
add no capability the Elixir API lacks and does not require the reverse; ADR
0023 already declined a route for erasure. Stamping is a maintenance operation
a host runs from its own worker, and a `POST` that spends money at a vendor per
call is the last thing that should arrive as an unauthenticated route somebody
mounted by copying the README.

## What the milestone must show

Written before a line of this milestone's code exists, and committed on its
own, for `M29`'s reason: **a criterion chosen after the work is a criterion
chosen to be met.** Criteria 2, 3 and 4 are the ones that could be selected to
fit whatever the implementation turned out to do, which is why the commit order
is part of the Definition of done rather than a courtesy.

Eight, and they are conjunctive: any one unmet is not done. The bar is
inherited and not lowered — **the proof is about verification after the vendor
is gone, and about re-stamping against real triggers, not about a token being
fetched.**

1. **The library obtains a token without touching the network.** The core
   names the behaviour; the package builds the request bytes and parses the
   reply bytes; the round trip is the host's. Asserted rather than described:
   the whole stamping and verification suite passes with `inets` and `ssl`
   **stopped**, and the reference client is the only thing that needs them —
   tested against a listener on the loopback interface, so that "the shipped
   client works" is a claim with a test behind it rather than a file nobody
   ran.

2. **A stored token verifies after the authority's certificate has expired,
   and the naive check still fails — through PostgreSQL, not from a fixture.**
   `M29` proved this about a verifier holding a struct. The escalation is the
   round trip: the token and its archive are written to the database, read
   back, and verified from what came out. Judged at the token's `genTime` it
   succeeds; judged at wall-clock now the same row fails. Both directions in
   one test, so a regression that collapses the two moments is red whichever
   way it collapses them.

3. **The stored archive is minimal, sufficient, and never vouches for
   itself.** Two halves.

   *Minimal and sufficient*: for every certificate the row carries, a run with
   that certificate withheld from the stored archive, and the failure it
   produces. An item that can be withheld with no consequence does not belong
   in the row.

   *Never vouches for itself*: **a token carrying a self-signed root does not
   become its own trust anchor.** `M29` measured that a self-signed
   certificate arriving with the thing it vouches for vouches for nothing, and
   then stated it in prose. Here it is executable, and it is a claim about the
   *stamping* path rather than the verification path: the anchor is an argument
   the host supplies and is never harvested from a response. A verifier that
   pooled the response's certificates into its anchor set would pass every
   other criterion in this list.

4. **Re-stamping is an append, against the real triggers.** Two tokens over
   one sealed `:timestamped` record's immutable bytes, both stored, both
   verifying, both binding to the same digest, with the record's bytes and
   tagged digest byte-identical before and after — and the database refusing
   `UPDATE` and `DELETE` of a stored timestamp row, refusing a second row that
   contradicts one already there, and accepting a repeat of an identical one.
   `M29` proved the class of operation was permitted by reading `M16`'s
   triggers; this proves the operation, through the triggers `M30` writes.

5. **A `:timestamped` record with no token is a named state, and the library
   says which records are in it.** Completion cannot contact an authority: the
   token is taken over the digest completion produces, so there is an interval
   — always, not only during an outage — in which the record is sealed and
   unstamped. `EhSurveys.Store.list_unstamped/3` names those records, pages by
   keyset, and stops naming one the moment a token is stored. Asserted in
   `EhSurveys.Store.Conformance`, so both implementations answer it the same
   way and a host's own store finds out whether it did.

6. **The publication gate refuses a `:timestamp_client` that is not one.**
   `EhSurveys.Config.configured?/2` asks only whether a key is non-`nil`, so
   today a `:timestamped` definition publishes against
   `timestamp_client: 42`. The gate exists because "discovering a missing
   configuration while somebody waits at a desk is the wrong time"
   (`docs/design.md` §1.2) — and a module that implements nothing is the same
   discovery one step later, at the moment a record is owed a token. Until
   this milestone there was nothing to check against; now there is, and the
   check bites: it is confirmed by a module that satisfies the old gate and is
   refused by the new one.

7. **Nothing undocumented is load-bearing, and that is a gate rather than a
   measurement.** ADR 0030's criterion 7 was answered once, by a spike, with a
   report. A package promising thirty years needs it asserted on every commit:
   the package declares **no hex runtime dependency** but the core, checked by
   a script in CI the way `core-only.sh` checks the core; and **no shipped
   module calls OTP's undocumented CMS module**, asserted over the compiled
   call graph and holding in both coverage modes, because that assertion has
   already once passed by inspecting nothing.

8. **The core is still free, and the ladder's cheap rungs still need no
   install.** `core-only.sh` green; no module under `packages/eh_surveys`
   parses DER, reads a certificate or calls `:public_key`; the core's
   `application/0` unchanged. A host that wants `:signed` acquires nothing,
   which is ADR 0018 unchanged, and a host that has its own provider acquires
   this package to *verify* rather than to fetch, which is ADR 0030's honest
   deal rather than a hidden one.

**Not a criterion, and deliberately**: that any particular authority will
exist in twenty years, which is the risk `:timestamped` buys rather than
removes; that the signer was in good standing at `genTime`, which is the
decision recorded under "Decisions taken" and is the one thing this rung is
now explicit about *not* proving; and anything measured about a host's
network, which is ADR 0006's trap wearing this milestone's clothes.

## How the evidence is obtained, and what it is not

**The fixtures are generated, offline, and committed — `M29`'s method, because
it is the only one that works.** No public authority can hand you a token
whose signer certificate has already expired, so the generator issues a signer
valid for six seconds, stamps inside the window and waits for it to close.
`spikes/m29-rfc-3161/fixtures/generate.sh` is where that came from and the
package's own generator is derived from it, with one change that matters: the
record it stamps is built at `:timestamped` rather than `:sealed`, through
`Definition.publish/2`, `Draft` and `Submission.complete/2`, so the digest the
committed tokens bind to is a real record's at the level this milestone is
about.

**One token from a public authority, and no new network request.**
`M29` already spent that request and committed what came back —
RFC 2634's `signingCertificate` rather than RFC 5035's, ECDSA on P-521, no
`accuracy` at all, and a root in no operating-system trust store. Those
fixtures move into the package, because the finding they carry is
interoperability and a package that verified only its own generator's output
would be back where `M29` started. This milestone makes **no** request of its
own: the evidence exists and re-buying it would prove nothing new.

**Two PostgreSQL versions, because the triggers are the proof.** Criterion 4 is
a claim about what the database refuses, and a claim about what PostgreSQL
refuses is checked on the versions this package supports.

**What the evidence is not.** It is not a conformance corpus: `spec/vectors/`
is frozen, and RFC 3161 is not `canon-v1`'s to specify. It is not a proof that
the reference client is the right client for anybody — it is one
implementation of a one-callback behaviour, and a host with an HTTP client
already has a better one. And it is not a long-term validation profile: what
this milestone ships and what it declines to are set out under "Decisions
taken", where the difference is argued rather than left for a reader to
discover.

## Where the package lives, and what it may not contain

`packages/eh_surveys_tsa`, the name ADR 0002 reserved, ADR 0018 kept alive and
ADR 0030 spent. It is the fourth package and the third optional one, and it
joins the gates rather than being exempt from them: its own `mix gates`, its
own Dialyzer PLT with **no prefix restore** on the cache key (`M29`'s trap 67 —
the core is a path dependency here too, and a PLT restored from a prefix key
is not a guard), and a script of its own in CI beside `core-only.sh`.

What it may not contain: a socket on the verification path, a CRL fetch, an
OCSP round trip, an operating-system trust store, a generated ASN.1 module, the
`asn1` runtime, a call to `CryptographicMessageSyntax-2009` outside a test
oracle, or a hex dependency. Every one of those is either a criterion above or
an alternative ADR 0030 rejected with reasons this milestone has no new
evidence against.

## Scope

**In**: the behaviour, the stored struct and the candidate struct in the core;
three `Store` callbacks with their conformance points and their four
implementations; the `eh_surveys_tsa` package with its fixtures, its generator
and its gates; schema version 5 with its table, its trigger function and its
`down`; the publication-gate correction; the CI job and the script; ADR 0031
recording the three decisions the reservation reserved; the corrections to
`docs/design.md` §1, §1.1, §1.2 and §2.2 and to `README.md` that those
decisions require; `IMPLEMENTATION.md`; and `M31`'s file as a reservation.

**Out**: a scheduler, a worker, a queue, a retry policy and a re-stamp
schedule — ADR 0016, unchanged, and ADR 0030 did not touch it. An HTTP route.
A second digest algorithm in `EhSurveys.Integrity`: `canon-v1` §7.5 permits it
additively and this is the wrong milestone to spend it in, which the
reservation argued and "Decisions taken" records. A named or recommended
provider. Any change to `spec/canon-v1.md`, `spec/flow-v1.md` or
`spec/vectors/`. Any new `jsonb` column — the token and the chain are `bytea`,
and §2.4's five places stay five. Any eleventh `EhSurveys.Access` action,
which is a decision rather than an omission and is argued in ADR 0031. And
`spikes/m29-rfc-3161/`, which stays exactly as ADR 0030 requires: superseded,
sharing no code, and still runnable, because the claim that a certificate
which expired in 2026 still verifies has to be re-runnable rather than
believed.

## Definition of done

The proof proper is about verification after the vendor is gone, not about a
token being fetched — `M29` set that bar and this milestone inherits it rather
than lowering it.

1. **The criteria were written first, and it is provable rather than
   asserted.** Everything from "What the milestone builds" to here is
   committed **before any of this milestone's code exists**, in its own commit,
   because three of the eight criteria could otherwise be chosen to fit the
   result. A criterion the work then wanted changed is named under "Decisions
   taken", with what it was and why it moved, rather than quietly rewritten.

2. **Criterion 2 is one test that fails the other way too**, over a row read
   back from PostgreSQL rather than over a struct a test built.

3. **Criterion 3's withholding is item by item**, and the self-signed anchor
   case is a test on the stamping path — not a sentence in a moduledoc.

4. **Criterion 4 runs against the shipped triggers on PostgreSQL 16 and 18**,
   and asserts the refusals as well as the append: a stored timestamp row that
   can be updated is a criterion unmet whatever the append shows.

5. **The three new `Store` callbacks are in the conformance suite**, so the
   in-memory implementation and the PostgreSQL one answer identically and a
   host store finds out whether it agreed. Nineteen callbacks, stated, with
   the four implementations updated and none of them left implementing
   sixteen.

6. **Criterion 7's two assertions are gates, not measurements.** The
   dependency check runs in CI; the call-graph assertion is confirmed to bite
   by adding a call and watching it fail, in both coverage modes.

7. **All gates green in all four packages, both PostgreSQL versions, and the
   scripts — locally *and* in CI.** `gh run list --branch main` and
   `gh run view --json jobs`, because `M29` was closed on local runs while
   `main` was red on four jobs. If `neutrality` is still red because the
   `NEUTRALITY_DENYLIST` secret is empty, that is written into "Verification"
   rather than omitted: the gate is working as designed and the fix is the
   secret, never the script. No `TODO`/`FIXME` in shipped code and no public
   function without documentation.

8. **`/code-review high` and CodeRabbit both answered in writing.** Every
   finding fixed or argued with under "Decisions taken". `M29`'s best
   CodeRabbit finding was about its *evidence* rather than its code — a report
   that filtered out exactly what would have disproved its own claim — and
   criterion 7 turns two of this milestone's claims into scripts, so those
   scripts get read the way the code does.

9. **ADR 0031 exists and takes the three decisions**, which are the ones the
   reservation named: revocation information and what `:timestamped` therefore
   says it proves; where the archived chain lives; and whether
   `EhSurveys.Integrity` gains a second algorithm. It also records the two the
   reservation expected somebody to find, and the eleventh-action question,
   because a decision taken by nobody is what this file exists to prevent.
   `docs/design.md` and `README.md` carry every correction the decisions
   require — the ladder table above all, since a table that implies a proof
   the library does not offer is the failure ADR 0030 named in advance.

10. **`M30` is marked done, `→ current` moves to `M31`**, whose file is written
    as a reservation with the constraints phase 8 already inherits, and
    `IMPLEMENTATION.md`'s status table and gate paragraph agree with both.

## Decisions taken

ADR 0031 records the three the reservation reserved, and three it did not. The
short form, with what the reviews changed:

- **`:timestamped` says what it proves, and revocation is what it does not.**
  The decision the reservation warned gets made by not making it, taken as
  ADR 0030's second honest outcome rather than its first. Capturing revocation
  data at stamping time is an HTTP `GET` of a distribution point, and transport
  is not this library's — the alternatives are a second callback on a behaviour
  whose whole virtue is that it is one `POST`, or this library fetching a URL it
  read out of a certificate. Consuming it is unmeasured on a path `M29` measured
  to the function. And the absence is visible rather than hidden, which is
  `Spike.Archive`'s principle. The ladder table, `docs/design.md` §1.1,
  `README.md`, `EhSurveys.Assurance` and `EhSurveys.Tsa` all say it, and a host
  that needs the stronger claim has three moves, named.

- **The archived chain is two `bytea` columns beside the token**, not a
  certificate relation. The relation stores each shared certificate once, which
  is the argument for it and is a number rather than a design constraint; what
  decided against it is that a row saying "this token was verified against
  exactly these bytes" is a record of a fact, while a normalised store plus a
  join is an optimisation the same fact can be reassembled from — and a chain
  that can be reassembled can be reassembled wrongly. `EhSurveys.Store.Chain`
  is the codec, and it is deliberately not `EhSurveys.Store.Scope`: a format
  that can only produce a list of binaries can refuse more than a general term
  format, and splitting plain DER would need an ASN.1 reader in a package that
  must not carry one.

- **`EhSurveys.Integrity` does not gain a second algorithm**, and not here.
  Permitted additively by `canon-v1` §7.5, wanted by nothing in this flow, and a
  core change with a frozen corpus behind it does not get made because a
  re-stamp was nearby.

- **No eleventh `Access` action.** Stamping takes a record the caller already
  holds, removes and reveals nothing, and has no actor to attribute — ADR 0023's
  reading of per-record verification. No HTTP route either, sharpened by one
  fact that erasure did not have: this operation bills the host per call.

- **The evidence bundle does not grow**, and now says where to get a token
  instead. `Evidence.of/1`'s purity is what `M22` chose, and a field that is
  empty on one path and full on the other is a field that lies.

- **The one the reservation missed**, and it is the fourth time the pattern has
  held: the gate resting on the missing contract could not fail. This file says,
  correctly, that `EhSurveys.Config` has read `:timestamp_client` since `M08`
  while no module says what it must implement — and does not notice that
  `Config.configured?/2` tests only for `nil`, so **`timestamp_client: 42`
  published a `:timestamped` definition**. `Config.usable?/2` and
  `Config.contract/1` close it, and three empty `FakeTimestampClient` modules in
  the core's own tests had to grow a `request/2` to keep passing — the check
  biting on the day it was added.

- **A criterion was written that the code did not have, again.** Criterion 3's
  second half — that a token carrying a self-signed root does not become its own
  trust anchor — was `M29` prose. It is now a test on the stamping path, and it
  passed on the first run: `Verify` already refused it, because anchors and
  believed certificates were separate fields from the start. The criterion was
  worth writing anyway; a check that passes is not the same as a check nobody
  made.

- **`/code-review high` found three, and two were two adapters disagreeing.** An
  identical retry of a hand-built `%Timestamp{}` answered
  `{:conflict, :content_differs}`, because a `timestamptz(6)` column normalises
  precision and the in-memory store does not — the conformance suite could not
  see it, because its fixture goes through `new/1`. `Timestamp.stored/1` is the
  rule, both adapters call it, and the suite now asserts it with a struct
  nobody normalised. `EhSurveys.Tsa` would have stamped a `:qualified` record no
  store accepts, paying an authority for a token that could not be filed. And
  the reference client raised at a header value nobody set.

- **CodeRabbit found eleven, and its best one was about a claim rather than
  about code** — for the second milestone running. "A CA stops listing
  certificates that have expired" was in four documents and is practice rather
  than rule: RFC 5280 §5 *permits* the removal. The precise version carries the
  argument better, because what a later CRL cannot do is prove the *absence* of
  a revocation. Two more were gates that could be fooled — `core-only.sh` and
  `tsa.sh` read any `:only` as an exemption, so a dependency declared
  `only: [:prod, :test]`, which ships, passed both. And one was a fixture
  generator whose correctness depended on how fast the machine was: the record
  digest was computed inside the six-second window its expiring signer is valid
  for, and computing it means compiling the project.

  Two were answered rather than fixed, and both in writing. The tsa PLT cache
  key does not need the package's own sources — the PLT lists them, but
  dialyzer re-analyses everything in `files:` and those shadow the PLT copy,
  probed against a warm PLT and standing proved by the core's own dialyzer job,
  keyed on `mix.lock` alone across thirty milestones. Trap 67's mechanism is
  dependencies, and the core is one.

- **The oracle is not on every supported release, which is criterion 7 arriving
  as a fact.** `CryptographicMessageSyntax-2009` is in `public_key/ebin` on OTP
  28 and **absent on OTP 27**, so the `tsa` job went red the first time it ran —
  on the oracle test rather than on the verification path. ADR 0030 refused to
  rest a decades-long promise on an undocumented module name; it turned out not
  to need a decade. The comparison is conditional now, and the condition is
  asserted rather than assumed, because a conditional test that quietly stopped
  comparing would be `M29`'s coverage lesson repeating.

## Verification

Local, on `4467683`:

- core: **321 doctests, 4 properties, 1484 tests**, 99.8% coverage, Dialyzer
  clean, credo clean, zero runtime dependencies
- `eh_surveys_tsa`: **182 tests**, 95.6% coverage, Dialyzer clean, offline, no
  hex runtime dependency — and green with and without `--cover`, which is
  where the oracle assertion had to hold in both modes
- `eh_surveys_postgres`: **3 doctests and 177 tests** on PostgreSQL **16 and
  18**, including the contract suite at 79 points
- `eh_surveys_web`: 8 doctests and 95 tests, Dialyzer clean
- 56 canon and 30 flow vectors; `core-only`, `conformance`, `vector-coverage`,
  `tsa` and scheme-only `neutrality` all green
- schema at version **5**; `v01.sql`…`v04.sql` untouched; `EhSurveys.Store` has
  **nineteen** callbacks; `EhSurveys.Access` still has **ten** actions; the
  definition checksum is still `d3`; `spec/` untouched; five `jsonb` locations,
  still five

In CI, on `98154f6`: **ten of eleven jobs green**, including the new `tsa` job
and both PostgreSQL versions. `neutrality` is red, and it is the only one — the
`NEUTRALITY_DENYLIST` secret is empty in this repository, so the gate fails by
design rather than passing on the scheme check alone. The fix is the secret,
never the script. That is stated here rather than omitted, because `M29` was
closed reporting green while `main` was red on four jobs, and the lesson was
that a record claiming more than was checked is the defect class this project
tracks in its own code.

The `tsa` job earned its place twice on the way. It went red first because OTP's
undocumented CMS module is absent on OTP 27 — criterion 7's argument arriving as
a fact about a supported release — and again because an *excluded* test is still
a **compiled** test, so naming a function in a module that release does not ship
is a warning, and this package's gates make a warning an error.

**The proof proper**, and it is about the half that outlives the vendor:

- **A token read back out of PostgreSQL verifies at its `genTime` and fails
  under a wall clock.** One row, one test, both directions, over the record the
  committed tokens were actually stamped over — and the signer is asserted
  expired, so neither direction is vacuous. `M29` proved this about a struct it
  had just built; the escalation is the round trip through columns.
- **The archive in the row is what the verification consumed**, and withholding
  the anchor or the intermediate breaks it. Withholding the signer does not,
  because this token carries its own — which is ADR 0030's finding rather than a
  gap, and the signer is archived anyway because `certReq` is a request-time
  choice a future reader must not depend on.
- **A re-stamp is an append against real triggers**: two tokens over one
  record's immutable bytes, both verifying at their own moments, the record
  byte-identical and re-read through the store which re-encodes and compares,
  and both rows refusing `UPDATE` and `DELETE` on PostgreSQL 16 and 18.
- **A token carrying a self-signed root does not become its own trust anchor**,
  and the same token verifies once the host's own copy of that root is archived
  as one.
- **Nothing shipped reaches OTP's undocumented CMS module**, asserted over the
  compiled call graph in both coverage modes — and the package carries no hex
  runtime dependency, asserted by a script in CI rather than by a report.
