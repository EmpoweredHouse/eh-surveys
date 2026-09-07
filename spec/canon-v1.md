# canon-v1 — canonical byte encoding

**Status: draft. Frozen on publication.**
Once published this document is never edited. A change is a new version
(`canon-v2`) with its own implementation module and its own vector set, and
records written under an earlier version keep verifying under that version
forever. See §11.

Every clause is numbered so that a conformance vector can cite the clause it
exercises. Clause numbers are stable.

The key words **MUST**, **MUST NOT**, **SHOULD** and **MAY** are to be
interpreted as in RFC 2119.

---

## 1. Purpose and scope

**1.1** This document defines the exact byte sequence produced from a completed
form, so that two independent implementations in different languages produce
byte-identical output for the same input, today and in twenty years.

**1.2** Those bytes are the *record*. A digest is taken over them (§7) and stored
alongside them, and verification recomputes the digest over the stored bytes and
compares (§8). Verification **MUST NOT** re-derive the bytes from parsed fields.

**1.3** What this achieves and what it does not:

| Question | Answered by |
|---|---|
| Has the content changed since it was recorded? | this document |
| Did it exist no later than a stated moment? | a third-party timestamp, not this document |
| Did a specific person produce this signature? | nothing recorded here |
| Was that person present at all? | the host's identity process, not this document |

**1.4** A perfect digest over a fabricated record is a perfect proof of a
fabrication. The encoding secures content against later alteration and makes no
claim about how the content was obtained.

**1.5** Out of scope: branching semantics and path construction, which are
specified in `flow-v1.md`; storage schema; transport.

---

## 2. Encoding overview

**2.1** The output is a sequence of bytes. It resembles JSON with all
optionality removed: one spelling per value, no insignificant whitespace, keys in
a defined order.

**2.2** The output **MUST** be valid UTF-8. There is no byte-order mark.

**2.3** No byte outside the sequences defined in §3 through §6 may appear. In
particular the output contains no space, tab, carriage return or line feed
outside a string literal.

**2.4** An implementation **MUST** reject any input it cannot encode under these
rules rather than encoding it approximately. Every rejection in this document is
a hard error, never a warning or a coercion.

---

## 3. Scalar values

### 3.1 Null and booleans

**3.1.1** Null is `null`.

**3.1.2** Booleans are `true` and `false`.

### 3.2 Integers

**3.2.1** An integer is encoded in base ten with ASCII digits.

**3.2.2** A negative integer is prefixed with `-` (U+002D). A non-negative
integer has no prefix. `+` **MUST NOT** appear.

**3.2.3** There **MUST NOT** be leading zeros. Zero is `0`.

**3.2.4** Exponential notation **MUST NOT** appear. `1e+21` is not a valid
encoding of any value.

**3.2.5** An integer whose magnitude exceeds 9007199254740991 (2⁵³−1)
**MUST** be rejected. Values above that bound are not exactly representable in
every implementation's numeric type, and an encoding that depends on the
implementation's numeric type is not canonical.

> Note. A widespread convenience — converting a number to text with the
> platform's default number-to-string function — violates **3.2.4** in at least
> one major runtime, where the integer 10²¹ renders as `1e+21`. Implementations
> **MUST** render digits themselves rather than relying on such a function.

### 3.3 Decimals

**3.3.1** A decimal has a **scale**: the number of fractional digits it is
carried at. The scale for every decimal in this version is **4**.

**3.3.2** A decimal is defined by a signed integer *numerator* `m`, where the
value is `m / 10⁴`. All encoding is performed on `m` using integer arithmetic
only.

**3.3.3** Where an implementation receives a binary floating-point value, it
**MUST** first obtain `m` as:

    m = sign(x) × round_half_away_from_zero( |x| × 10⁴ )

**3.3.4** `round_half_away_from_zero` **MUST** be applied to the absolute value,
and the sign reapplied afterwards. This is normative and is not a matter of
taste: two major runtimes disagree on how their built-in rounding function
handles a negative half. One rounds toward positive infinity, so −0.5 becomes
−0; the other rounds away from zero, so −0.5 becomes −1. Taking the absolute
value first removes the disagreement entirely.

**3.3.5** An implementation **MUST NOT** obtain the digits by calling a
platform fixed-point or locale-aware number formatter. Such functions have
agreed in testing at this scale, and agreement today is not a guarantee across
future versions of either platform. The integer path costs nothing and cannot
drift.

**3.3.6** From `m`, let `n = |m|`, and let the fractional part be `n mod 10⁴`
rendered as exactly four ASCII digits with leading zeros.

**3.3.7** Trailing zeros of that four-digit fractional part **MUST** be removed.
If the fractional part becomes empty, the decimal point **MUST** be removed and
the value is encoded as an integer per §3.2.

**3.3.8** The integer part is `n div 10⁴`, encoded per §3.2.

**3.3.9** The `-` prefix is present if and only if `m < 0` **and** `n ≠ 0`.
Negative zero is therefore encoded as `0`, never `-0`.

**3.3.10** `|m|` **MUST NOT** exceed 9007199254740991, per §3.2.5.

**3.3.11** Worked values, all normative:

| Input | `m` | Encoding |
|---|---|---|
| `0.42` | 4200 | `0.42` |
| `0.4200` | 4200 | `0.42` |
| `120.05` | 1200500 | `120.05` |
| `7` | 70000 | `7` |
| `0.0` | 0 | `0` |
| `-0.0` | 0 | `0` |
| `-7.5` | −75000 | `-7.5` |
| `-3.14159` | −31416 | `-3.1416` |
| `0.00005` | 1 | `0.0001` |
| `-0.00005` | −1 | `-0.0001` |
| `0.00001` | 0 | `0` |

**3.3.12** As **3.3.11** shows, a magnitude below 5×10⁻⁵ encodes as `0`. This
is a deliberate loss of precision below the declared scale, not a defect: the
scale is a property of the format and a producer **MUST NOT** submit a value
whose meaning depends on digits beyond it.

### 3.4 Strings

**3.4.1** A string is delimited by `"` (U+0022).

**3.4.2** Before encoding, the string **MUST** be normalised to Unicode
Normalisation Form C (NFC). The same text entered from different input methods
can arrive in different normalisations, and without this rule such inputs would
produce different digests for identical text.

**3.4.3** A string containing an unpaired surrogate code unit **MUST** be
rejected. It is not representable in UTF-8.

**3.4.4** These characters **MUST** be escaped, using exactly these sequences:

| Character | Escape |
|---|---|
| U+0022 quotation mark | `\"` |
| U+005C reverse solidus | `\\` |
| U+0008 backspace | `\b` |
| U+0009 tab | `\t` |
| U+000A line feed | `\n` |
| U+000C form feed | `\f` |
| U+000D carriage return | `\r` |

**3.4.5** Any other character in U+0000–U+001F **MUST** be escaped as `\u00XX`
with **lowercase** hexadecimal digits.

**3.4.6** No other character may be escaped. In particular U+002F solidus is
**NOT** escaped; U+007F is **NOT** escaped; U+2028 and U+2029 are **NOT**
escaped; and no non-ASCII character is escaped — it is emitted as literal UTF-8.

**3.4.7** `\u` escapes with uppercase hexadecimal digits, and any escape not
listed in **3.4.4** or **3.4.5**, are invalid encodings.

---

## 4. Containers

### 4.1 Objects

**4.1.1** An object is `{`, then zero or more members separated by `,`, then `}`.
An empty object is `{}`.

**4.1.2** A member is a key encoded as a string per §3.4, then `:`, then the
value.

**4.1.3** Members **MUST** be ordered by comparing the **UTF-8 byte sequences**
of their NFC-normalised keys, byte by byte as unsigned values; if one is a prefix
of the other, the shorter sorts first.

**4.1.4** An implementation **MUST NOT** order keys using a string comparison
that operates on UTF-16 code units. Such a comparison disagrees with **4.1.3**
for any key containing a character above U+FFFF: it places such characters
before U+E000–U+FFFF, whereas byte order places them after. One major runtime's
default sort behaves this way, so this is a live hazard rather than a
hypothetical one.

**4.1.5** Duplicate keys **MUST** be rejected.

**4.1.6** There is no distinction between an absent member and a member whose
value is null, because **the payload shape in §5 is total**: every specified key
is always present, and an unset value is explicitly `null`. An implementation
**MUST** reject a payload with a missing or an unexpected key.

### 4.2 Arrays

**4.2.1** An array is `[`, then zero or more values separated by `,`, then `]`.
An empty array is `[]`.

**4.2.2** Array order is significant and **MUST** be preserved exactly as given.
Where the order of a particular array is not semantically meaningful, §6 states
how it is canonicalised; that canonicalisation happens before encoding.

---

## 5. Identifiers

**5.1** A **key** is an identifier naming a question. Keys match
`^[a-z][a-z0-9_]{0,63}$`.

**5.2** This restriction is deliberate. Keys are the most structurally important
strings in the payload, and constraining them removes normalisation, ordering and
escaping as sources of divergence for exactly the strings that must never
diverge. Human-readable text is unconstrained and lives in labels.

**5.3** A payload containing a key outside **5.1** **MUST** be rejected.

---

## 6. The payload

**6.1** The payload is a single object. Its members are listed below **in
canonical order** (§4.1.3), which is also the order they appear in the encoded
output.

```
{
  "answers":         object   §6.4
  "assurance":       string   §6.2
  "canon":           string   §6.3
  "channel":         string   §6.2.1
  "device_ref":      string | null
  "flow":            string   §6.3
  "identity_method": string
  "ink":             object   §6.7
  "operator_ref":    string | null
  "path":            array    §6.6
  "questions":       object   §6.5
  "signer_role":     string | null
  "subject_ref":     string | null
  "submitted_at":    string   §6.8
  "template":        object   §6.9
}
```

**6.1.1** All fifteen members are always present (§4.1.6).

**6.2** `assurance` is one of `plain`, `sealed`, `signed`, `timestamped`,
`qualified`. It is inside the payload so that a record states its own level
rather than depending on a database column that may have moved on.

**6.2.1** `channel` names the **medium through which the form was presented** —
an opaque identifier chosen by the host, such as a supervised kiosk, an ordinary
browser session, a chat application, or a voice line. It is never null; a host
with one medium still names it.

**6.2.2** It is in the payload for the same reason the question text is (§6.5.1):
the record must be self-sufficient. A form typed into a chat application and one
signed on a supervised device in a waiting room are materially different
evidence, and `identity_method` alone does not distinguish them — it says how the
person was identified, not what they were looking at. A record that cannot state
its own medium is incomplete, and no column outside the digest can repair that.

**6.2.3** `channel` carries no semantics for this specification. It is not
interpreted, validated against a list, or used to derive behaviour. What a host
may present through a given medium is a matter for the host, not for the
encoding.

**6.3** `canon` is `canon-v1` and `flow` is the flow specification version the
path was produced under. Both are inside the payload for the same reason: the
bytes must be self-describing, so that a reader holding only the bytes and the
specifications can verify and render them without consulting any table.

**6.4** `answers` maps a key (§5.1) to an answer value. Only questions on the
traversed path appear. Per-type encoding:

| Question type | Answer value |
|---|---|
| `boolean`, `consent` | `true` or `false` |
| `text`, `long_text` | string |
| `number` | integer (§3.2) or decimal (§3.3) |
| `scale` | integer |
| `date` | string, `YYYY-MM-DD` |
| `time` | string, `HH:MM` |
| `select_one` | string — the option's `value` |
| `select_many` | array of option `value` strings, **sorted per §4.1.3** |
| `ranking` | array of option `value` strings, **in the respondent's order** |
| `grid` | object mapping row key (§5.1) to a `select_one` or `select_many` value |
| `attachment` | string — an opaque reference supplied by the host |
| `signature` | does not appear in `answers`; the geometry is in `ink` (§6.7) |
| `statement` | does not appear in `answers`; it solicits nothing |

**6.4.1** `select_many` is sorted because its order carries no meaning, and two
encodings of the same answer would otherwise produce two digests. `ranking` is
not sorted because its order *is* the answer. This distinction is normative.

**6.4.2** A key appears in `answers` **if and only if** it appears in `path`
(§6.6) with outcome `answered` **and** its type is neither `statement` nor
`signature`. Those two types solicit no stored value: a statement presents text,
and a signature's geometry is recorded in `ink`. A payload violating this
biconditional **MUST** be rejected.

**6.4.3** A key on the path with outcome `skipped`, `refused` or `presented`
**MUST NOT** appear in `answers`. Distinguishing those three from each other is
the reason the path is recorded at all (§6.6.2), and duplicating a value into
`answers` for them would destroy the distinction.

**6.5** `questions` maps a key to what the respondent was shown:

```
{ "gate":    "optional" | "required" | "blocking",
  "hint":    string | null,
  "label":   string,
  "options": [ { "label": string, "value": string }, ... ] | null,
  "type":    string }
```

**6.5.1** `questions` carries the **text** the respondent saw, not only
identifiers. Without it the digest would secure a mapping such as
`{"q7": true}`, which by itself means nothing. Carrying the text makes the
record self-sufficient: it does not depend on the definition table being
unaltered.

**6.5.2** `options` carries the option **labels** as well as their values, and
`gate` and `hint` are carried too. A question whose option text or guidance
changed between versions would otherwise be unprovable, and guidance text can
be load-bearing in a dispute.

**6.5.3** `options` is an ordered array. Presentation order is what the
respondent saw and is therefore part of the record; where order was randomised,
the array reflects the order actually presented.

**6.5.4** `options` is `null` for a type that has none.

**6.6** `path` is an ordered array of the nodes presented, in the order
presented:

```
{ "edge":     integer,
  "outcome":  "answered" | "skipped" | "refused" | "presented",
  "question": key }
```

**6.6.0** The four outcomes are exhaustive and distinct. `answered` — a value
was given. `skipped` — the node was shown and passed over. `refused` — the
respondent declined to answer. `presented` — the node solicits no answer and was
displayed; this is the only outcome permitted for a `statement`, and the only
outcome a `statement` may carry.

**6.6.1** `edge` is the zero-based ordinal of the edge taken out of this node,
as ordered in the definition. It is **never null**: `flow-v1.md` requires every
node to be total, so an edge is always selected — including the edge that ends
the traversal by targeting a terminal.

**6.6.1.1** Recording the ordinal even for the edge that ends the traversal is
deliberate. A flow may have more than one terminal — a screener that stops early
on an exclusion reaches a different ending from one that runs to completion — and
which terminal was reached is part of the record. The terminal's identity is
recoverable from the last step's question and edge ordinal, so no separate member
is needed.

**6.6.1.2** An ordinal is used rather than a database identifier so that the
payload contains nothing whose meaning depends on a row that may be archived.

**6.6.2** The path is in the payload because without it a blank answer is
ambiguous between *not shown*, *shown and skipped*, and *shown and refused*.
Years later that ambiguity is the whole dispute. It matters at `plain` too: a
response rate means nothing if it cannot be established how many people were
asked.

**6.6.3** Every key in `answers` **MUST** appear in `path` with outcome
`answered`, per the biconditional in §6.4.2.

**6.6.4** A key appears in `ink` **if and only if** it appears in `path` with
outcome `answered` and its type is `signature`.

**6.6.5** A key **MUST NOT** appear more than once in `path`. This version has no
representation for a node presented twice; loops are excluded by `flow-v1.md`.

**6.7** `ink` maps a signature question's key to captured geometry:

```
{ "h":       integer,
  "strokes": [ [ [x, y], ... ], ... ],
  "w":       integer }
```

**6.7.1** `x` and `y` are decimals per §3.3, normalised to the range 0 to 1
inclusive. Values outside that range **MUST** be rejected.

**6.7.2** Coordinates are normalised rather than expressed in pixels so that the
geometry can be redrawn faithfully at any size and is not bound to one device.

**6.7.3** `w` and `h` are the integer dimensions of the surface the signature was
drawn on, retained only so that the original aspect ratio can be reproduced.

**6.7.4** No dynamic property is recorded — no pressure, no per-sample timing, no
velocity, no tilt. This version has no field for them. Adding one is a new canon
version, not a change to this one; records written under this version remain
two-element points and continue to verify.

**6.7.5** `ink` is `{}` when there is no signature.

**6.7.6** Point reduction, if any, **MUST** be applied before encoding. Encoding
one set of points and storing another, or reducing a second time after the
digest is taken, invalidates the record.

**6.8** `submitted_at` is `YYYY-MM-DDTHH:MM:SS.sssZ`: exactly three fractional
digits, always UTC, always the literal `Z`. A numeric offset **MUST** be
rejected. Sub-second precision finer than milliseconds **MUST** be truncated,
never rounded, because rounding can carry into the next second.

**6.8.1** `submitted_at` is the moment of completion as observed by the producer.
It is not evidence of that time (§1.3); a separate server-observed time and any
third-party timestamp are recorded outside the payload.

**6.9** `template` is `{ "slug": string, "version": integer }`, identifying the
definition version the respondent answered. `slug` matches §5.1. `version` is a
positive integer.

---

## 7. Digest and algorithm tagging

**7.1** The digest is computed over the encoded bytes exactly as produced by §2
through §6, with no trailing newline and no framing.

**7.2** For this version the algorithm is SHA-256.

**7.3** A digest is recorded together with an **algorithm identifier**. Its text
form is the lowercase algorithm name, `:`, and the lowercase hexadecimal digest —
for example `sha256:` followed by 64 hexadecimal characters.

**7.4** Tagging is required from the first record ever written, not from the day
a second algorithm is needed. Retention periods for this class of record are
measured in decades, and an untagged digest cannot be migrated: there is no
correct way to interpret a bare digest column once more than one algorithm is in
use.

**7.5** Adding an algorithm is **additive**. A record's bytes are immutable, so a
new digest is computed over the same bytes and recorded alongside the existing
one. A digest is never replaced and bytes are never re-encoded.

---

## 8. Verification

**8.1** To verify a record: read the stored bytes, compute the digest named by
the stored algorithm identifier, and compare it to the stored digest.

**8.2** Verification **MUST NOT** reconstruct the bytes from parsed answers,
from a definition, or from any other source. The bytes are the record; anything
else is a reconstruction, and a reconstruction that has drifted produces a
false failure — or worse, a false success.

**8.3** Reading a record for display parses the stored bytes. Rendering
**MUST NOT** consult the current definition, because the definition may have
moved on and the record must show what the respondent actually saw.

---

## 9. Producers, and the obligations of a receiving server

**9.0** The **producer** is whatever builds the bytes. Two topologies are
equally legitimate and this specification is indifferent between them:

**9.0.1 Client-side production.** An interactive client builds the bytes and the
digest at the moment of completion, then transmits both. This is required where
the medium demands offline operation, and it is what makes it possible to assert
that the bytes correspond to what was on the screen at that moment.

**9.0.2 Server-side production.** The server builds the bytes from answers it
collected, and there is no client digest at all. This is the **only** possible
topology for a medium that hosts no code of ours — a chat application, a
messaging gateway, a voice line, or any interface reached through a third
party's client. §9.1 to §9.4 then do not apply: there is nothing to compare
against, because the producer and the verifier are the same process.

**9.0.3** A record does not state which topology produced it, and does not need
to. The bytes are identical either way, which is the point of specifying them.
What the medium was is recorded in `channel` (§6.2.1), and how much weight that
medium's evidence carries is a judgement for the reader, not a property of the
encoding.

**9.1** Where a client supplied the payload (§9.0.1), the server **MUST** compute
the digest over the received bytes itself and compare. A digest supplied by a
client detects transport corruption and nothing else.

**9.2** A server **MUST NOT** trust a client-supplied digest as the stored
digest. A modified client could otherwise store content that does not match its
digest.

**9.3** A server **SHOULD** independently re-encode the received payload under
this specification and compare the result with the received bytes, as a
conformance check on the client.

**9.4** Where **9.3** finds a difference, the server **MUST** record the record
as received and raise an operational alarm reporting client drift. It **MUST
NOT** reject the submission. A conformance bug in a client must not cause the
loss of a completed form; the received bytes remain internally consistent with
their digest and are still a valid record of what was submitted.

---

## 10. Storage requirements

**10.1** The bytes **MUST** be stored as opaque binary.

**10.2** They **MUST NOT** be stored in a structured-JSON column type. Such
types normalise their content on write — reordering keys, discarding duplicate
keys and reformatting numbers — which destroys the exact byte sequence the
digest was taken over. A structured column may hold a *projection* of the same
data for querying, but never the canonical bytes.

**10.3** Where a projection is stored alongside the bytes, the two are written in
one transaction, and the projection is never a source for verification (§8.2).
The apparent duplication is deliberate and is not to be optimised away.

**10.4** Encrypting the byte column specifically is **NOT RECOMMENDED**:
it complicates verification and future migration for little gain over encryption
at the volume or database level.

---

## 11. Change policy

**11.1** This document is frozen on publication and is never edited afterwards.

**11.2** A change is a new version — `canon-v2` — published as a separate
document with its own vector set.

**11.3** An implementation **MUST** retain every published version for as long as
any record written under it exists, and **MUST** select the version named by the
record's own `canon` member (§6.3).

**11.4** A conformance vector is never edited. Where a vector and an
implementation disagree, the implementation is wrong until an accepted decision
record establishes otherwise.

---

## 12. Rejected alternatives

**12.1 A general canonical-JSON scheme (RFC 8785).** Correct, and rejected for
one reason: it introduces a dependency that must remain byte-stable for the
entire retention period, which is measured in decades. This document's scope is
narrower — one payload shape, one scale, a constrained key alphabet — so
specifying it directly is both smaller and immune to a third party's future
decisions.

**12.2 Storing the payload in a structured-JSON column and re-serialising on
demand.** See §10.2. It cannot work, because such columns do not preserve the
byte sequence.

**12.3 A platform fixed-point number formatter.** See §3.3.5. Tested
implementations agree at this scale today; the integer path costs nothing and
does not depend on that continuing to be true.

**12.4 The platform's default rounding function.** See §3.3.4. Two major
runtimes disagree on negative halves. Measured, not assumed.

**12.5 Recording signature dynamics.** See §6.7.4. The dispute such data would
answer is not the dispute that occurs in practice, and collecting stroke dynamics
in order to identify a person raises a data-protection question with no
offsetting benefit for records of this class. The extension path is open as a
new canon version.

**12.6 A rendered document as the stored format.** A rendered page answers "what
did this person see" less reliably than the canonical bytes do, at the cost of
file infrastructure for a few kilobytes of data. A rendering is produced on
demand from the bytes.

---

## Appendix A — worked example

An informative illustration. The normative statements are the clauses above; the
authoritative examples are the conformance vectors.

Input, presented in an arbitrary order with mixed normalisation:

    template  slug "intake", version 3
    assurance sealed, channel kiosk
    subject   "s_41c9", operator "op_7", device "kiosk-2"
    identity  session
    questions weight  — number,  required, label "Weight in kg"
              allergy — boolean, required, label "Any drug allergies?"
    answers   weight 72.5, allergy true
    path      allergy (edge 0, answered), weight (edge 0, answered)
    ink       none
    submitted 2026-09-07T11:02:04.318Z

Encoded output, as a single line with no whitespace, shown wrapped here for
readability only:

    {"answers":{"allergy":true,"weight":72.5},"assurance":"sealed",
    "canon":"canon-v1","channel":"kiosk","device_ref":"kiosk-2",
    "flow":"flow-v1","identity_method":"session","ink":{},
    "operator_ref":"op_7","path":[{"edge":0,"outcome":"answered",
    "question":"allergy"},{"edge":0,"outcome":"answered",
    "question":"weight"}],"questions":{"allergy":{"gate":"required",
    "hint":null,"label":"Any drug allergies?","options":null,
    "type":"boolean"},"weight":{"gate":"required","hint":null,
    "label":"Weight in kg","options":null,"type":"number"}},
    "signer_role":null,"subject_ref":"s_41c9",
    "submitted_at":"2026-09-07T11:02:04.318Z",
    "template":{"slug":"intake","version":3}}

Note in particular: `answers` precedes `assurance` and both precede `canon`, by
byte order (§4.1.3); `72.5` is encoded per §3.3.7 with its trailing zeros
removed; `ink` is `{}` rather than absent (§6.7.5); `hint` and `options` are
present and `null` rather than omitted (§4.1.6); `channel` sorts between
`canon` and `device_ref` by byte order; and the last step carries edge
`0` — the ordinal of its default edge to the terminal — rather than null
(§6.6.1).

---

## Appendix B — clause index for vectors

Every conformance vector cites the clause it exercises. A clause with no vector
citing it is a gap in the corpus; a vector citing no clause is either testing
something this document does not require, or has found something it should.

| Area | Clauses |
|---|---|
| Integers | 3.2.1–3.2.5 |
| Decimals | 3.3.1–3.3.12 |
| Strings and escaping | 3.4.1–3.4.7 |
| Objects and key order | 4.1.1–4.1.6 |
| Arrays | 4.2.1–4.2.2 |
| Keys | 5.1–5.3 |
| Payload shape | 6.1–6.3 (incl. 6.2.1–6.2.3) |
| Answers per type | 6.4–6.4.3 |
| Questions | 6.5–6.5.4 |
| Path | 6.6–6.6.5 (incl. 6.6.1.1–6.6.1.2) |
| Ink | 6.7–6.7.6 |
| Timestamps | 6.8–6.8.1 |
| Template | 6.9 |
| Digest and tagging | 7.1–7.5 |
| Verification | 8.1–8.3 |
| Producers and server obligations | 9.0–9.4 |
