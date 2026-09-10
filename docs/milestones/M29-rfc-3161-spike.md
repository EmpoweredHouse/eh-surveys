# M29 — The RFC 3161 spike, with an explicit go/no-go

Phase: 7 · Estimate: 2d · Status: done · Depends on: M11 and M20

> This file was a **reservation** until the work started, written the way
> `M21`'s, `M22`'s and `M26`'s were: the constraints already settled were
> recorded, so that the work order written later inherited them rather than
> rediscovering them. Everything from "What the spike must show" down was
> written when the work began, and the reserved decision above it is unchanged.
>
> The reservation warned that both preceding milestones met the same limit — a
> reservation records the arguments somebody has already had, not a survey of
> the ones still waiting — and expected one here too. It was right. The one it
> missed is under "Decisions taken": **where the request bytes are posted.**
> Every settled constraint below is about the token; none of them asks who
> performs the HTTP round trip, and that turned out to decide what the optional
> package is for.

## Goal

Find out whether RFC 3161 on the BEAM is worth what it costs, and **record a
verdict** — go or no-go — in an ADR before any of `M30` is written.

## Read first

`docs/design.md` §1's ladder table (`:timestamped` adds an RFC 3161 token over
the digest with an archived certificate chain, proves the content existed no
later than a stated moment under a legal presumption, and is the first rung
that costs money), §1.1 (**a third-party timestamp is the only thing that
answers antedating, and nothing below it does**), §1.2's `:timestamped` bullet
(a configured timestamp client is checked at `publish/1`, never at completion)
and §1.3 (retroactive sealing is impossible); `spec/canon-v1.md` §6.8 and
§6.8.1 (`submitted_at` is the producer's observed moment and **is not evidence
of that time** — a server-observed time and any third-party timestamp are
recorded *outside* the payload) and §7 (the digest and its algorithm tagging,
which is what a token is taken over); ADR 0018 (signing is core, and why the
top two rungs are not), ADR 0016 (what `M30` was reduced to: requesting,
verifying, archiving and re-stamping **on demand**, with no scheduler), ADR
0022 (a sealed row is never touched, which constrains where a token can be
stored) and ADR 0025 (Ecto is a driver); current `EhSurveys.Integrity`,
`EhSurveys.Assurance` and `EhSurveys.Config`.

## What is already settled, and is not to be reopened

**It is not in the core.** ADR 0018 is explicit: a host wanting sealed records
and handwritten signatures with no vendor bill "must not acquire an RFC 3161
client". `:timestamped` is one optional package, and the core-only gate is what
enforces that.

**The token is outside the payload.** `canon-v1` §6.1 is frozen at fifteen
members and none of them is a token; §6.8.1 says a third-party timestamp is
recorded outside the payload, and §6.8 says `submitted_at` is not evidence of
the time it states. So a token is a **row beside the record**, never a payload
member, and any shape that needed a sixteenth member is a `canon-v2` question
rather than a milestone.

**`submission_hashes` was made a relation in the first migration for exactly
this.** `docs/design.md` §2.2: "over a decades-long retention you will add a
second digest over the same immutable bytes, and you cannot add a table to rows
you are forbidden to touch." A token, its chain and a re-stamp are additions of
that kind, and ADR 0022's invariant is why they cannot be columns on
`submissions`.

**The client is checked at publication, never at completion.** §1.2 gives the
reason and it is the same rule ADR 0007 and ADR 0027 applied: discovering a
missing configuration while somebody waits at a desk is the wrong time. A spike
that only proves a token can be fetched has not touched this.

**`M30` has no scheduler.** ADR 0016 cut it to requesting, verifying,
archiving and re-stamping on demand, for the same reason it cut the Oban
workers: the library starts nothing. Re-stamping is a function a host calls
from its own worker.

**The no-go branch is real and is already written down.** `IMPLEMENTATION.md`:
if RFC 3161 on the BEAM proves worse than expected, `:timestamped` ships as a
documented seam with an external-service adapter and the top rung of the ladder
waits. A spike whose only permitted answer is *yes* is not a spike, and this
one has somewhere to go.

## The decision this milestone must not make by accident

**What the spike is allowed to count as success.**

The easy half of RFC 3161 is getting a token: build a request over a digest,
post it to a timestamp authority, parse the response. A spike that did that,
reported *go*, and stopped would have answered a question nobody is at risk
from — and `M30` would then discover the hard half with the decision already
made and a package name already promised.

The hard half is **verification years later**, and it is hard for reasons that
are structural rather than incidental:

- a token is verified against the authority's certificate, and that certificate
  **expires**. The archived chain (§1's own table says "with archived
  certificate chain") is what makes a token verifiable after that, and
  archiving the right thing is a decision, not a download.
- verifying a token means ASN.1, `CMS`/`PKCS#7` and certificate-path
  validation. What OTP's `:public_key` supplies, what it does not, and what a
  pure-BEAM implementation would have to carry forever is the actual question
  this spike exists to answer.
- **re-stamping** is the operation that keeps a decades-old record provable,
  and it is a new token over the same immutable bytes — so it has to compose
  with ADR 0022's invariant rather than with a column update.

So the verdict has to rest on the half that outlives the vendor, and the work
order must state its success criteria **before** any code is written, because a
criterion chosen after a spike is a criterion chosen to be met.

Two things worth deciding deliberately rather than in passing while that
happens: whether a **no-go** ships the documented seam in this phase or defers
it, and whether the go branch commits to a package at all or to a behaviour
with one shipped implementation — ADR 0018's reasoning about what a host must
not be made to acquire cuts in both directions here.

## What the spike must show, and what a no-go looks like

Written before a line of spike code exists, because a criterion chosen after a
spike is a criterion chosen to be met.

Seven criteria. **One through six are conjunctive — any single failure is a
no-go** — and the seventh is the one that can turn six passes into a no-go on
cost alone. One and two are the easy half, and they are here only because the
hard half is meaningless without them; the verdict rests on three through six.

Every criterion is to be met with **no hex dependency of any kind**, on a
stock OTP with no port program, no NIF of ours and no shelling out. A *go*
that needed a C library would be a different verdict about a different thing.

1. **A token this repository did not produce is parsed, whole.** An
   independent RFC 3161 implementation's token decodes to its `TSTInfo` with
   every member reached: version, policy, `messageImprint`, serial, `genTime`,
   `accuracy`, `ordering`, `nonce` and `tsa`. Whole matters for one reason
   beyond completeness — `genTime` is a claim with a stated tolerance, so a
   reader that drops `accuracy` has turned "no later than, within one second"
   into a precision the token never asserted.

2. **The token binds to our digest, and to no other.** The `messageImprint`
   carries the algorithm and the raw digest bytes behind
   `EhSurveys.Integrity.digest/2`'s tagged form, unchanged and not re-encoded
   (`canon-v1` §7.1, §8.2). A token over different bytes is rejected, and so
   is a token whose imprint names an algorithm the imprint's length
   contradicts.

3. **The signature verifies from archived material alone.** No network, no
   operating-system trust store, no CRL fetch and no OCSP round trip: a
   verification that reaches the network is a verification that stops working
   the year the authority's web server does. CMS `SignedData` is opened, the
   signed attributes are re-encoded as the `SET OF` the signature was taken
   over, the `content-type` and `message-digest` attributes are checked
   against the encapsulated content, and the signer is located by whichever
   `SignerIdentifier` form the token actually used.

4. **A token whose TSA certificate has expired still verifies, and the naive
   check fails.** This is the criterion this milestone exists for. Over a
   fixture whose signer certificate's `notAfter` is in the past, verification
   against the archived chain succeeds, and the *same token* under validation
   at wall-clock now fails — because a verifier that quietly passed both would
   be proving nothing, and one that failed both would make `:timestamped`
   worthless at exactly the age it is bought for.

5. **What must be archived is enumerated, and archiving less is shown to
   fail.** A named, minimal list, and for each item a demonstration that
   dropping it makes criterion 4 fail. §1's table says "with archived
   certificate chain" and archiving the right thing is a decision rather than
   a download: whether the trust anchor is ours or the host's, what a token
   with `certReq` false leaves us to find elsewhere, and whether a chain
   embedded in the token is enough are all answers this criterion forces.

6. **Re-stamping is an append, and the record does not move.** Two tokens over
   one record's immutable bytes, from two different signers, both verifying,
   both binding to the same digest, with the record's bytes and its tagged
   digest byte-identical before and after — the shape `canon-v1` §7.5 already
   requires of a second digest, applied to a second token. What it must not
   need is a payload member, a column on `submissions` or a rewrite of
   anything (ADR 0022). The class of operation is already proved permitted at
   the database: `eh_surveys_protect_submission` raises on any update of a
   finalized sealed row, and `submission_hashes` accepts a second row over the
   same bytes, both asserted in `EhSurveys.Postgres.MigrationTest`. This
   criterion is about the token, not the table, and adds no migration —
   `submission_timestamps` is reserved to `M30` in `docs/design.md` §2.2 and
   stays reserved.

7. **The cost is bounded, and nothing undocumented is load-bearing.** The
   spike reports what the optional package would carry forever: the code,
   named in lines and in structures; which OTP modules it leans on and whether
   each is documented API; and which parts are transport rather than
   cryptography. A path that is load-bearing and undocumented is a no-go by
   itself unless the spike shows what replaces it and what that replacement
   costs — a decades-long retention promise resting on an internal module name
   in somebody else's release is not a promise, and §7.4's reasoning about
   untagged digests is the same reasoning one layer up.

**No-go, then, is any of these**: a criterion from one to six unmet; criterion
seven answered with an unbounded or undocumented dependency; or a verification
path that works only against tokens we generated ourselves. It is not "this was
harder than expected". `IMPLEMENTATION.md` already says where a no-go goes, and
the branch is real.

## How the evidence is obtained, and what it is not

**A local timestamp authority, offline.** OpenSSL's `ts` is an independent RFC
3161 implementation, and running it as a TSA gives what no public authority
can: a signer certificate that has **already expired**, and a root whose
validity spans the token's `genTime`. Criterion 4 is not testable against a
commercial authority at all — their certificates are valid for years, and the
test would have to wait. So the fixtures are generated by a script from a
throwaway CA, committed as DER, and the script is committed with them so the
finding is re-runnable rather than asserted.

**One request to a public authority, for interoperability only.** A locally
generated fixture proves the parser handles OpenSSL's output; it does not
prove it handles a real authority's chain, its ESS `SigningCertificateV2`, its
policy OID or its accuracy. One token is fetched over the network for that,
the endpoint is named in the ADR, and what is sent is the SHA-256 digest of
random test bytes — nothing from this repository, no record and no answer.

**What the evidence is not.** It is not a conformance corpus, and no vector is
added: `spec/vectors/` is frozen and RFC 3161 is not `canon-v1`'s to specify.
It is not a proof that any particular authority will exist in twenty years,
which is the risk `:timestamped` buys rather than removes. And it is not a
measurement of anything a host's network does, which is ADR 0006's trap in
this milestone's clothing.

## Where the spike lives, and why it is not a package

`spikes/m29-rfc-3161/` — a standalone Mix project outside `packages/`, with no
hex dependencies, a path dependency on the core for the digest half, its
fixtures, its generator and a README stating the verdict it fed.

Not `packages/eh_surveys_tsa`, and the reason is the whole point of the
milestone: creating the package is the decision the spike exists to inform, and
a directory named after it would have made that decision by being there. A
spike is also allowed to be thrown away, which is what separates it from a
first draft — on *go*, `M30` writes the package and may keep none of this code;
on *no-go*, this directory is the record of why.

It is deliberately outside the gates. `mix gates` runs in the three packages
and this is not one, so the spike is not credo-clean, not covered and not
dialyzed, and saying so here is cheaper than a reader inferring from a green
build that it is shipped. What does cover it is `neutrality.sh`, which walks
the whole tree, and `core-only.sh`, which must stay green because a spike that
leaked into a core code path would be the exact design defect `CLAUDE.md` names
as this milestone's easiest to commit.

## The two decisions to be taken deliberately

Both were named in the reservation, and both are recorded in the ADR with the
verdict rather than settled in passing.

**Does a no-go ship the documented seam in this phase, or defer it?** A seam
shipped with the no-go is a behaviour with no implementation, which is a
promise the phase cannot keep; a seam deferred leaves `Config.timestamp_client`
naming a module nobody can write. Both readings are defensible and the ADR
picks one.

**Does the go branch commit to a package, or to a behaviour with one shipped
implementation?** ADR 0018's reasoning cuts both ways here and that is why it
is a decision: a host wanting `:signed` must not acquire an RFC 3161 client, so
the client is not core — and a host that has already bought timestamps from its
own provider must not be made to acquire *ours* to verify what it holds. Where
the seam falls decides which of those two hosts pays, and the spike's finding
about how much of RFC 3161 is transport rather than cryptography is what the
decision turns on.

## Scope

In: the spike project, its fixture generator and committed fixtures; the ADR
recording the verdict, the seven criteria as answered, the archival list and
the two decisions above; whatever correction to `docs/design.md` the findings
require; and `IMPLEMENTATION.md`'s gate paragraph, which currently describes
`M29` in the future tense.

Out: `eh_surveys_tsa`, in any form, under any name — that is `M30`'s and it
does not start until this verdict exists. A migration, a schema version and a
`submission_timestamps` table, all reserved to `M30`. Any change to
`EhSurveys.Config`, `EhSurveys.Assurance` or `EhSurveys.Definition`: the
publication gate for `:timestamped` landed in `M21` and works, and a spike that
edited it would be building `M30` while claiming to be deciding whether to.
Any `EhSurveys.Store` callback and any `EhSurveys.Access` action — sixteen and
ten stay sixteen and ten, and needing one would mean ADR 0016 and ADR 0018 were
misread. Any frozen artifact: the two specifications and the vector corpus.

## Definition of done

1. **The criteria were written first, and it is provable rather than
   asserted.** This work order, with its seven criteria, is committed before
   any spike code exists — because the one discipline this milestone is about
   cannot be demonstrated by a file that could have been edited afterwards. A
   criterion the work then wanted changed is named under "Decisions taken",
   with what it was and why it moved, rather than quietly rewritten.

2. **Criterion 4 is a test that fails the other way too.** Not "the expired
   token verifies" alone, which a verifier that checks nothing also passes: the
   same fixture must fail under wall-clock validation and succeed against the
   archive, in the same run, so that a regression collapsing the two is red.

3. **Criterion 5's list is minimal item by item.** For every artifact the
   archival list names, a run with that artifact withheld, and the failure it
   produces. An item that can be withheld with no consequence does not belong
   on the list, and finding that out is part of the criterion.

4. **Criterion 6 is asserted over a real record from this library**, not over
   invented bytes: a sealed record built through the ordinary path, its
   `EhSurveys.Submission.bytes/1` and its tagged digest, two tokens from two
   signers over that one digest, and an equality on the record's bytes and
   digest before and after. No migration, no schema version, no table.

5. **The spike runs from a clean checkout, offline, in one command.** The
   fixture generator is committed with the fixtures it produced, so a reader
   with OpenSSL can regenerate them and a reader without it can still run the
   verification half. A spike whose evidence only existed on the machine that
   ran it would leave the ADR asserting its own conclusion.

6. **The public-authority request is named, bounded and optional.** One
   endpoint, named in the ADR; the digest of random test bytes and nothing from
   this repository; and the offline half passes with the network unplugged, so
   the verdict does not depend on a service being up.

7. **The ADR exists and carries the verdict.** The seven criteria as answered
   — including any unmet — the archival list, the two deliberate decisions, and
   what `M30` inherits. On no-go it carries instead what ships in place of the
   package and where the `→ current` pointer goes, because `IMPLEMENTATION.md`
   promises a seam and an external-service adapter and somebody has to say
   whose milestone that is.

8. **Nothing shipped changed shape.** `core-only.sh` green — the criterion this
   milestone is likeliest to break, since an ASN.1 reader pulled into the core
   is a design defect rather than a build error. Sixteen `Store` callbacks and
   ten `Access` actions, both unchanged; schema still at version 4; the
   definition checksum still `d3`; 56 canon and 30 flow vectors; no sixth
   `jsonb` column; and no edit to `spec/`.

9. **All gates green in all three packages, both PostgreSQL versions, and the
   five scripts — locally *and* in CI.** The second half was added after the
   fact: this milestone was closed on local runs alone, and `main` was red.
   See the note at the top of "Verification". `/code-review high` and CodeRabbit both answered in writing.
   No `TODO`/`FIXME` in shipped code and no undocumented public function — and
   the spike project, which ships nothing, is held to reproducibility instead
   of to coverage, which "Where the spike lives" says out loud rather than
   leaving a reader to notice.

10. **The verdict is presented, not ratified.** A *go* commits this project to
    maintaining an RFC 3161 client on the BEAM for as long as the records it
    stamps are retained, which is measured in decades and is not a decision an
    implementer takes on their own. The evidence and a recommendation go to the
    maintainer; the ADR is accepted when they accept it, and `M30` starts after
    that and not before.

## Decisions taken

ADR 0030 records the verdict, the seven criteria as answered, the archival
list and the two decisions the reservation reserved. The verdict is **go**, and
it was **proposed by whoever ran the spike and accepted by the maintainer** —
separately, because a *go* commits this project to verifying RFC 3161 tokens
for as long as the records it stamps are retained, and that undertaking is not
an implementer's to give. Definition of done item 10 is what that separation
is, and closing it is what let `M30` start.

The rest, including what the reviews changed:

- **The criteria were committed before the evidence, in their own commit.**
  Not because a work order needs one, but because this milestone's whole
  argument is that a criterion chosen after a spike is a criterion chosen to be
  met — and a file committed alongside the code it judges cannot demonstrate
  that. The criteria have not been edited since. Two of them turned out to be
  harder than they read, and both are noted below rather than softened.

- **The decision the reservation did not notice: where the request bytes are
  posted.** Every settled constraint in this file is about the token — that it
  is outside the payload, that it is a row beside the record, that the client
  is checked at publication. None of them asks who performs the HTTP round
  trip, and it turned out to be the question that decides what the optional
  package is *for*. The request is 69 bytes we build and the response is bytes
  we parse; `docs/design.md` §4 keeps transport out; and `EhSurveys.Config`
  already reads `:timestamp_client` as a host-supplied module while no module
  anywhere says what such a client must implement. So the seam falls at
  transport: a behaviour in the core, the cryptography in the package. ADR 0030
  argues it, and narrows ADR 0016's word *requesting* to match.

  Which is the reservation's own pattern holding for the third time. `M22`
  missed which action an export asks, `M26` missed its second carry gate, and
  this one missed the half of `M30` that is not cryptography at all.

- **Criterion 2 was written with a check the code did not have.** It says a
  token "whose imprint names an algorithm the imprint's length contradicts" is
  rejected. Nothing implemented that, and nothing tested it: a short imprint
  was refused only incidentally, as `:different_bytes`, because the comparison
  against our own digest happens to fail on length too. The criterion was met
  by adding the check rather than by rewriting the criterion, and the two
  refusals now say different things — one sends a reader to the token, the
  other to the record. This is the case item 1 of the Definition of done
  exists for, and it is worth recording that it caught something.

- **Criterion 5's list came back shorter than the argument assumed, and one
  item is honestly absent.** Three certificates and the record's own bytes;
  no clock, because the moment to judge at is inside the token and covered by
  its signature. Revocation information is named in the ADR as the largest
  thing the spike did not implement, and `Spike.Archive` deliberately carries
  no field for it: a field nothing reads would make the archive look complete
  while changing nothing. Criterion 5 is met for the items on the list and the
  gap is stated rather than papered over.

- **The `stale` fixture is the milestone in one file.** No public authority can
  hand you a token whose signer certificate has already expired — theirs are
  valid for years and the test would have to wait — so the generator issues a
  signer valid for **six seconds**, stamps inside the window, and waits for it
  to close. Every later run meets a genuinely expired signer holding a token
  whose `genTime` falls inside the window it was valid for, which is the
  situation a record actually reaches. Criterion 4 is not testable any other
  way, and that is why the fixtures are generated rather than downloaded.

- **The one interoperability request paid for itself immediately, and the
  lesson is about spikes rather than about RFC 3161.** Every certificate
  OpenSSL issues here is RSA. The public authority signs with ECDSA on P-521,
  and an EC public key is a point on a curve: the point without the curve is
  not a key, so `:public_key.verify/4` raised `ArgumentError` rather than
  returning `false` — a crash in the one code path a verifier must never be
  wrong in, with the whole suite green. It also sends RFC 2634's
  `signingCertificate` rather than RFC 5035's `signingCertificateV2`, states no
  `accuracy` at all, writes a `genTime` with no fractional part, and chains to
  a root that is in no operating-system trust store. Criterion 1's insistence
  on a token this repository did not produce was the right instinct and was
  still not enough: one independent implementation is not interoperability.

- **`/code-review high` found five, and two of them were about totality.**
  `Verify.verify/4` raised on a malformed attribute value, because
  `Token.parse/1` keeps attribute values unparsed and the verifier was the
  first thing to read them — so the function a host calls on stored bytes could
  raise where `EhSurveys.Integrity.verify/2` deliberately returns `false`. The
  fix is one boundary, `Spike.Der.reading/1`, used by `parse/1`,
  `parse_response/1` and `verify/4`, rather than three rescue clauses that can
  drift apart; `parse_response/1` already had a narrower one than `parse/1`,
  which is how they drift. The other three: the DER reader read a
  high-tag-number octet as a length instead of refusing the form, criterion 2's
  missing check above, and `fixtures/generate.sh` degrading silently on OpenSSL
  below 3.5 — where `quiet` would have swallowed the unknown-option error.
  Adding the version guard immediately caught a second defect in the same
  script: `mix run` prints "Compiling 2 files" on stdout, and the digest
  capture was taking that too.

- **CodeRabbit found seven, two of which the local review had already found,
  and its best one was about the evidence rather than the code.**
  `mix spike.report` exists to establish that the path has no dependency
  outside the runtime, and it was filtering out every module it did not
  recognise — which is exactly what a foreign dependency would have looked
  like. The claim was true and unearned. Fixed by partitioning rather than
  rejecting, so the report now derives "from anywhere else: none" instead of
  asserting it; and fixing it surfaced a false positive of its own, because
  `mix compile` consolidates protocols into the *project's* build directory, so
  `String.Chars` looked foreign by path. Resolving the application from the
  module rather than from the path is the answer.

  Two more were tests that could pass for the wrong reason, which is the
  category worth being grateful for: `assert pattern = expr, message` checks
  its first argument for truthiness, so a failing match there raises a
  `MatchError` and the message never appears; and the assertion that nothing
  ships a call to OTP's undocumented CMS module read `:code.which/1`, which
  answers `:cover_compiled` under `mix test --cover` — so under coverage the
  comprehension inspected nothing and the empty result read as "nothing calls
  it". Both fixed, and the second now holds in both modes; a temporary call
  added to `lib/` fails the assertion under each, which is how the check was
  confirmed to bite rather than assumed to.

  The remaining two were real and neither was reachable from the corpus: the
  first subidentifier of an object identifier is itself a base-128 varint, so
  `2.999` was misencoded and misread, and a certificate can decode cleanly
  while carrying a `notAfter` that is not digits, which made `valid_at?/2`
  raise from a function whose name ends in a question mark. The first is the
  other half of a bug the local tests had already caught once — the same
  varint, in the same file, at the other end — which is worth remembering: a
  fix that stops at the first failing case leaves the second.

- **`docs/design.md` gains three corrections, and one of them came from a
  review rather than from the spike.** §1's ladder table claimed a legal
  presumption unconditionally; the protocol is free and a free authority's root
  is in no trust store, so what a paid authority sells is a trust anchor a
  future reader will accept and an undertaking to still exist. §1.1 gains the
  tolerance and the presumption as two things the top rung does not prove on
  its own. §2.2's reservation now says a timestamp is two things to store,
  because a stored token without its chain is not verifiable and the anchor is
  never inside the token. `README.md`'s copy of the ladder table is corrected
  to match, since a table that disagrees with the design document is a defect
  whichever one a reader finds first.

- **Nothing shipped changed, and that was the point.** No core code, no
  migration, no schema version, no `Store` callback, no `Access` action, no
  sixth `jsonb` column, no edit to `spec/`. The publication gate for
  `:timestamped` landed in `M21` and needed nothing from this milestone —
  which is what "out of scope" is supposed to mean.

  One defect found in passing was left alone for the same reason and spun off
  instead: `README.md` and `EhSurveys.Assurance`'s moduledoc still say
  `identity_method` is required "at `:signed` and above", which `M21` corrected
  in `docs/design.md` §1.1 and did not correct in either of those. The
  implementation has required it everywhere since `M11`. Fixing it here would
  have meant editing a module this file's Scope section names as out.

## Verification

**Corrected after the fact, because the claim below was narrower than it
read.** Every figure here is a **local** run, and this milestone was closed
without anyone looking at CI — where `main` had been red for four commits.
Neither cause was introduced here and both are named rather than left for a
reader to find:

- `neutrality` had been failing since `167643b` because the
  `NEUTRALITY_DENYLIST` secret is empty. That is the gate working as designed —
  `CLAUDE.md` says a gate protecting a public repository does not pass by
  default — and it is fixed by setting the secret, not by changing code.
- `postgres 16`, `postgres 18` and `web` had been failing since `8e1ccd2` and
  `6ebc3cb` on a stale PLT. The cache key hashes the core's source precisely so
  a path dependency's change invalidates the PLT, and `restore-keys` then
  handed back an older one under the filename dialyxir expects, so it ran with
  `check_plt: false` and reported every core module as undefined. Fixed in
  `04c6c30`, which gives the PLT its own cache and no prefix restore.

The lesson is the one this repository keeps relearning in new clothing: a
record that claims more than was checked. "All gates green" was true of the
five scripts and three `mix gates` runs on one machine, and the definition of
done means the ones that run on every commit too.

- core: **302 doctests, 4 properties, 1435 tests**, 99.8% coverage, Dialyzer
  clean, credo clean, zero runtime dependencies — unchanged, because this
  milestone changed no core code
- `eh_surveys_postgres`: 3 doctests and 148 tests on PostgreSQL **16 and 18**,
  including the 76-point contract suite, unchanged
- `eh_surveys_web`: 8 doctests and 95 tests, Dialyzer clean, unchanged
- 56 canon and 30 flow vectors; core-only, conformance, vector-coverage,
  scheme-only neutrality and web all green
- schema still at version **4**; `EhSurveys.Store` still has sixteen
  callbacks; `EhSurveys.Access` still has ten actions; the definition checksum
  is still `d3`; `spec/` untouched
- the spike: **66 tests**, offline, no hex dependency, green with and without
  `--cover` — the second because one assertion had been passing for the wrong
  reason under coverage
- `mix spike.report`: **1733 lines, 1054 of them code**, across seven modules;
  five functions from `public_key` and three from `crypto`, all reference API;
  and "from anywhere else: none", derived from the compiled call graph rather
  than asserted

**The proof proper**, and it is about the half that outlives the vendor rather
than the half that fetches a token:

- **A token whose signer certificate expired verifies, and the same token
  under a wall-clock check does not.** One archive, one token, one test:
  `Spike.Criterion34Test` asserts both directions, so a regression collapsing
  the two moments is red whichever way it collapses them. The fixture is a
  signer that was valid for six seconds, which is the only way to have an
  already-expired authority to test against. OpenSSL agrees in both
  directions — it refuses the fixture, and accepts it with `-attime` set to
  `genTime`.
- **Each archived item is shown to matter by withholding it.** The anchor and
  every intermediate break verification when withheld; the signer breaks it
  for a token that carries no certificates and does not for one that carries
  its own, which is the result that shaped the list rather than a result that
  confirmed it.
- **Re-stamping is an append.** Two tokens over one sealed record's immutable
  bytes, from two signers, both verifying and both binding to the same digest,
  with the record's bytes and tagged digest byte-identical before and after —
  and `Canonical.V1.encode_payload/1` refusing a sixteenth member with §4.1.6,
  so the frozen encoder proves the token cannot be in the payload rather than
  this file asserting it.
- **Nothing shipped calls OTP's undocumented CMS module**, asserted over the
  compiled call graph in both coverage modes, and confirmed to bite by adding
  a call and watching it fail.
