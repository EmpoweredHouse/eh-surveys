# 0031 — `:timestamped` says what it proves, and the archive is beside the token

Date: 2026-09-11 · Status: accepted · Records the three decisions
`docs/milestones/M30` reserved, and three it did not · Amends
`docs/design.md` §1, §1.1, §1.2 and §2.2, and `README.md`'s ladder table
· Extends ADR 0030 · Concerns `M30`

## Context

ADR 0030 said *go* and handed `M30` a decided shape, three decisions to take
deliberately, and one warning: the first of the three is the decision that gets
made by not making it. This records all three, and the three the reservation
did not name.

## 1. Revocation information, and what the rung therefore claims

**The decision: the ladder says plainly that `:timestamped` proves the content
existed no later than a stated moment and does *not* prove the signing
authority was in good standing at that moment.** The archive gains no
revocation column.

ADR 0030 offered two honest outcomes — archive revocation data captured at
stamping time and consume it in the verification path, or say what the level
therefore does not cover — and one dishonest one, which is shipping the second
while the table implies the first. This is the second, said out loud, in the
ladder table and in `EhSurveys.Assurance`'s own documentation.

**Why a later CRL does not settle it**, stated precisely because the loose
version of this sentence was in four documents until a review caught it: a CRL
speaks for the moment it was issued, and RFC 5280 §5 *permits* a CA to drop an
entry once the certificate it names has expired — it does not require it, and
ETSI defines an `expiredCertsOnCRL` extension for authorities that keep them. So
a CRL consulted years later that lists the certificate proves it **was**
revoked, and one that does not list it proves nothing at all. It is the second
direction this rung would need, and it is the one no later evidence can supply.

The reasons, in the order they decided it.

**Capturing it is an HTTP fetch, and transport is not this library's.** A CRL
lives at a distribution point named in the certificate; getting it is a `GET`.
`docs/design.md` §4 keeps transport out, and ADR 0030 put the seam at exactly
that line for exactly that reason — the host's client posts the request and
this library never opens a socket. Capturing revocation data at stamping time
would mean either a second callback on `EhSurveys.Timestamp.Client`, making
every host that wants the top rung implement a CRL fetcher, or this library
fetching a URL it read out of a certificate. The first widens a behaviour whose
whole virtue is that it is one `POST`; the second is the sentence §4 exists to
prevent.

**Consuming it is an unmeasured cost on the critical path.** `M29` measured the
verification path down to the function: five documented `public_key` calls, no
socket, no trust store. It measured nothing about CRL validation, and the
question is not small — a CRL is signed by an authority whose own certificate
expires, has its own validity window, and would need the same
*judged-at-`genTime`* treatment that took the spike to find. ADR 0030's
criterion 7 refuses to rest a decades-long promise on something unmeasured.
Adding it here would be adding it on the strength of nobody having looked.

**The absence has to be visible rather than hidden**, which is
`Spike.Archive`'s principle and is now `EhSurveys.Timestamp`'s: a field nothing
reads makes an archive look complete while changing nothing. So there is no
column, and the documentation says what is missing rather than the schema
implying it is covered.

**And there is somewhere for a host to go**, which is what ADR 0022 established
as the standard for a refusal in this repository. A host that needs the
stronger claim has three moves, in order: buy from an authority whose policy
and audit are the presumption — which is what `docs/design.md` §1.1 says the
money is for, and a qualified authority's own long-term guarantee does not
depend on this library holding a CRL; **re-stamp**, which is what the long-term
validation profiles do and what `EhSurveys.Tsa.stamp/2` is for, because a fresh
token from an authority currently in good standing does not depend on the older
one being sound; or capture revocation data in its own storage at stamping
time, which it can do without us because it is the party making the request.

**What this is not.** It is not a claim that revocation does not matter. It is
the largest thing `M29` did not implement, ADR 0030 named it, and this decision
is the second of that ADR's two honest answers rather than a discovery that the
question was unimportant. A `canon-v2`-era milestone that adds it would be
adding a column and a verification step to a level that already exists, which
is exactly the additive shape `canon-v1` §7.5 permits for a second digest.

## 2. Where the archived chain lives

**The decision: two `bytea` columns on the timestamp row — `anchors` and
`certificates` — each a version-tagged, length-prefixed concatenation, with
`EhSurveys.Store.Chain` as the codec. No certificate relation, no join.**

ADR 0030 left this to whoever typed first and said neither shape is `jsonb`, so
§2.4's five places are unaffected either way. They are, and the five are still
five.

The argument for the relation is real and is about storage: certificates are
shared across many tokens, and a decades-long archive stores each one once. A
chain of three is about four kilobytes, so a million stamped records duplicate
about four gigabytes. That is a number, and it is not a design constraint.

What decided it is the other way round. **The archive is a record of a fact,
and a relation makes the fact derived.** A row that says "this token was
verified against exactly these bytes, in these two roles" is evidence; a
normalised certificate store plus a join is an optimisation from which the same
fact can be reassembled, and a chain that can be reassembled can be reassembled
wrongly. It is the same reasoning `canon-v1` §6.2 gives for putting `assurance`
inside the payload and ADR 0030 gives for keeping the anchor out of
`config.exs`: a record states its own terms rather than depending on a value
that may have moved on. A shared certificate table is one step back towards the
anchor being configuration.

Two columns rather than one, because an anchor is trusted and a certificate is
merely believed, and collapsing them would make an archived intermediate a
trust anchor by accident — the one mistake in this area that turns a
verification into a formality.

**Why the codec is not `EhSurveys.Store.Scope`**, which is the other core codec
for a `bytea` column: because the content is narrower and a narrower encoding
can refuse more. `scope` is whatever data a host attached, so it needs a general
term format and everything that comes with one — `:safe` decoding, an
allow-list of data kinds, an atom table that must not grow. A chain is a list of
certificates and nothing else, and a format that can only produce a list of
binaries cannot be talked into producing anything else. There is no term to
deserialise, so there is nothing to be unsafe about.

**Why not DER's own self-delimiting structure**, which would need no codec at
all: because splitting a plain concatenation means reading one ASN.1 value at a
time, and the package that would do the splitting must not carry an ASN.1
reader. The core must not carry one at any price (`CLAUDE.md`), and
`eh_surveys_postgres` carrying one would put a second reader in the tree beside
`EhSurveys.Tsa.Der`. A length this library wrote is read by counting bytes,
which is a thing a store can do.

## 3. Whether `EhSurveys.Integrity` gains a second algorithm

**The decision: no, and not here.** `Integrity.algorithms/0` still returns
`["sha256"]`.

The reservation argued this and the argument holds: `canon-v1` §7.2 fixes
SHA-256 for this version, §7.5 makes adding one additive rather than a
replacement, so it is permitted and is not a `canon-v2` question. It is still a
core change with a frozen vector corpus behind it, and doing it because a
re-stamp wanted it would be doing it in the wrong milestone — the milestone
whose subject is RFC 3161 and whose scope says so.

It also turns out not to be needed. A re-stamp is a second token over the
record's **existing** digest, which is what `M29` measured and what `M30`
shipped; nothing in the flow asks for a stronger one. What a stronger digest
answers is a different question — SHA-256 weakening under a record still in
retention — and the answer to that is `submission_hashes` accepting a second row
over the same immutable bytes, which has been true since the first migration
and is waiting for the milestone that needs it.

## 4. Whether requesting a timestamp is an authorized action

Not one of the three the reservation reserved, and named there as a candidate:
if requesting a stamp is an action, `EhSurveys.Access` gains an eleventh.

**The decision: no eleventh action.** Ten stay ten.

`EhSurveys.Tsa.stamp/2` takes a record the caller already holds, and ADR 0023
already settled what that means for a per-record operation: *"a caller already
holding a record verifies it with `EhSurveys.Submission.verify/1`, which needs
no store and asks nobody, because getting the record past `{:read, id}` was the
authorisation."* Stamping is the same shape. It reads a digest the caller has,
hands bytes to the host's own client, and answers with a struct.

Three things make it unlike `{:erase, id}`, which *was* worth a tenth:

It **removes and reveals nothing.** An erasure is irreversible and an export is
the widest disclosure in the vocabulary; an append of an authority's signature
over a digest is neither.

It has **no actor to attribute.** A `Grant` carries a subject, an operator, an
identity method and a scope, and a re-stamp records none of them — the token is
outside the payload and the record does not move. An authorisation question
whose grant has nothing to carry is one ADR 0023 already declined to ask, for
the sweeps.

It is **archival maintenance a host runs from its own worker**, having already
decided to run it — which is the reading `EhSurveys.Fill.sweep/2` established
and `EhSurveys.Verification` and `EhSurveys.Orphans` inherited.

**And it gets no HTTP route**, for ADR 0023's reason about erasure sharpened by
one fact: this operation spends money at a vendor per call. ADR 0019 requires
that the router add no capability the Elixir API lacks and does not require the
reverse. A `POST` that bills the host is the last thing that should arrive as a
route somebody mounted by copying a README.

What remains authorized is everything that already was. Reading a record is
`{:read, id}`; exporting one is `{:export_evidence, id}`; and a host that wants
stamping gated wraps the call, which it is already doing for the worker that
makes it.

## 5. What an evidence bundle of a `:timestamped` record carries

The second thing the reservation did not notice, and the smaller one.
`EhSurveys.Evidence.Bundle` is "everything a reader needs to check one record
without this library" — and for a `:timestamped` record it hands out the bytes,
the digest and the projection, and no token.

**The decision: the bundle does not grow, and its documentation says so and
says where to get one.**

`Evidence.of/1` is pure over a record the caller holds and *"asks nobody:
every fact in a bundle is a fact the caller's record already carries"*. A
timestamp is not one of them — it is a row beside the record, with its own
archive, and `Submission` does not carry it. Growing the bundle would mean
either a second store read inside `export/2`, which ends the purity `M22` chose
deliberately, or an argument that is empty on one path and full on the other,
which is a field that lies about what it means.

So the timestamps are handed out the way everything else about storage is:
`EhSurveys.Store.list_timestamps/2`, behind whatever the host put in front of
it. `Bundle`'s "What is deliberately not here" gains an entry, because a reader
who concludes the bundle is complete for the top rung has been misled by an
omission, and that is the failure this repository keeps finding in its own
documentation.

Worth revisiting when there is a consumer. If `M31`'s examples or `M32`'s
guides find that every host writes the same three lines to attach a token to an
export, that is evidence for a `bundle/2` — and evidence is what this decision
is currently short of.

## 6. The gate that rested on a contract nobody had written

The reservation's own miss, and the one it is most useful to have found.

`EhSurveys.Config` has read `:timestamp_client` since `M08` and
`Definition.publish/2` has refused a `:timestamped` definition without one. The
reservation says so, correctly, and observes that no module anywhere says what
such a client must implement. What it does not notice is that the gate resting
on that missing contract could not fail: `Config.configured?/2` asks whether a
key is non-`nil`, so **`timestamp_client: 42` published a `:timestamped`
definition**, and the discovery moved to the moment a record was owed a token —
which is the discovery `docs/design.md` §1.2 put the check at publication to
avoid.

`Config.usable?/2` is the narrower question and `Config.contract/1` says where
the answer comes from. `publish/2` refuses on either and says which, because
"configure it" and "that is not a client" send a reader to different files.
Three empty `FakeTimestampClient` modules in the core's own tests had to grow a
`request/2` to keep passing, which is the check biting on the day it was added.

## Consequences

**`docs/design.md` §1's ladder table and §1.1 both gain the revocation
clause**, and `README.md`'s copy of the table is corrected to match — a table
that disagrees with the design document is a defect whichever one a reader finds
first, which is the correction ADR 0030 already had to make once.

**§1.2's `:timestamped` bullet says what completion does**, which nothing said
before: `complete/2` never contacts an authority and cannot, because the token
is taken over the digest completion produces. So every `:timestamped` record is
unstamped for an interval — always, not only during an outage — and
`EhSurveys.Timestamp.Candidate` names that state while
`EhSurveys.Store.list_unstamped/3` enumerates it. That is the answer to "what
happens when the authority is unreachable at the desk", and the answer is that
the question does not arise there.

**§2.2's reservation becomes a description.** `eh_surveys_submission_timestamps`
exists, at schema version 5, and the section says what is in it and which codec
reads the two certificate columns.

**`EhSurveys.Store` has nineteen callbacks**, up from sixteen, and it is the
largest change to that contract since `M20`. `EhSurveys.Access` still has ten
actions. The definition checksum is still `d3`, `spec/` is untouched, and
§2.4's five `jsonb` locations are still five.

**A fourth package exists**: `eh_surveys_tsa`, the name ADR 0002 reserved and
ADR 0018 kept. It carries no hex runtime dependency, and `scripts/tsa.sh`
enforces that on every commit rather than a report asserting it once.

## Alternatives considered

**Archive revocation data anyway, in a column nothing reads.** Rejected on
`Spike.Archive`'s principle, which this milestone inherited: it would make the
archive look complete while changing nothing, and the next reader would have to
find out the hard way that the verification path ignores it. An honest gap beats
a reassuring field.

**Extend `EhSurveys.Timestamp.Client` with a fetch callback.** The shape that
would make revocation capture possible without this library opening a socket,
and it is the one ADR 0030 named as the mistake the seam invites: a behaviour
whose implementer has to fetch a CRL is a behaviour asking a host for PKI. One
callback is the whole obligation, and it is a `POST`.

**Re-stamp over the previous token rather than over the record's digest.** What
the long-term validation profiles do, and it is the one alternative here that
would change what a re-stamp *means*: an archive timestamp over the earlier
token extends the earlier claim, where a second token over the record's digest
asserts a new one. `M29` measured the second and ADR 0030 settled it as "two
tokens over one record's immutable bytes", so this milestone shipped that and
`EhSurveys.Tsa` states the limit rather than implying the stronger reading. It
also needs a column saying what each token covers, which is a different table.
Named here so the difference is on the record rather than discovered by somebody
expecting a chain.

**A certificate relation keyed by digest.** Argued above. Worth revisiting if a
consumer ever reports the storage as a problem, which is a measurement nobody
has.

**Use a library for the ASN.1 rather than writing one.** Asked during `M30` and
worth recording, because it will be asked again. Three candidates, and the
honest summary is that the one everybody means does not exist.

*OTP's `public_key`* — which **is** what this package uses, for everything it
documents: `pkix_decode_cert/2`, `pkix_encode/3`, `pkix_is_issuer/2`,
`pkix_path_validation/3` and `verify/4`. No X.509 parser and no path validator
was written here; `EhSurveys.Tsa.Certificate` is a thin layer over those five
and the published `OTP-PUB-KEY.hrl`.

*A hex package.* There is no maintained RFC 3161 client for Elixir. The X.509
libraries in the ecosystem do certificates, keys and CSRs — which is precisely
the half already delegated to OTP — and none of them does CMS. Such a
dependency would replace almost nothing and would attach a supply chain to a
promise measured in decades.

*`asn1ct` over OTP's own CMS sources.* The real alternative, and ADR 0030
rejected it with reasons that have not changed: a build-time code generator, a
generated module in the tree or a custom Mix compiler, the `asn1` application
at runtime — and, decisively, a decoder that decodes into records and
re-encodes when you need bytes back. CMS verification is a signature over
*particular* bytes, which is `canon-v1` §8.2's rule about our own records in
somebody else's format. A reader that hands back the slice it parsed cannot
disagree with the signer about what was signed; one that re-encodes can.

*And OTP's compiled CMS module itself* — the shortest path of all, which
ADR 0030 refused on the grounds that a promise measured in decades cannot rest
on an undocumented module name in somebody else's release. **That turned out
not to need a decade.** `CryptographicMessageSyntax-2009` is in
`public_key/ebin` on OTP 28 and is **absent on OTP 27**, which this repository
also builds against — so the `tsa` job went red the first time it ran, on the
oracle test rather than on the verification path. Criterion 7's reasoning
arrived as a fact about a supported release rather than as a worry about a
future one, which is the strongest form the argument could have taken and the
last word on this alternative. `EhSurveys.Tsa.OracleTest` now compares against
the oracle where the release has one and asserts which situation it is in
where it does not, because a conditional test that quietly stopped comparing
would be `M29`'s coverage lesson repeating.

What the code actually is, so the trade is legible: about a thousand lines of
CMS and RFC 3161 across three modules, forty per cent of it documentation, with
the certificate work delegated to the five documented `public_key` functions
above.

## Sources

- Regulation (EU) 910/2014 (eIDAS), on what a qualified trust service
  undertakes — which is where the presumption comes from rather than from the
  protocol.
- ETSI EN 319 422 and RFC 5816, on the long-term validation practice of
  archiving revocation information as of the moment of stamping, and on archive
  timestamps over a previous token. Both are what §1's decision declines to
  implement rather than what it disputes.
- RFC 5280 §5, on CRLs and their own validity windows, and on a CA being
  *permitted* rather than obliged to drop an entry once the certificate has
  expired — which is why a later CRL can prove revocation and cannot prove its
  absence.
- ADR 0030, for every measurement this decision rests on, and
  `spikes/m29-rfc-3161/`, which is where they can be re-run.
