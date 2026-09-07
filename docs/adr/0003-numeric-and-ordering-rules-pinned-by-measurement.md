# 0003 — Numeric and ordering rules pinned by measurement, not by assumption

Date: 2026-09-07 · Status: accepted · Affects: `spec/canon-v1.md` §3.2–3.4, §4.1

## Context

A prior technical study supplied a reference canonicalisation routine and warned
that an error in it "surfaces only years later, when every historical digest
stops verifying". Before freezing the encoding, three of its behaviours were
measured across the two runtimes that will implement this specification.

## What was measured, and what was found

**1. Default key sorting is not code-point ordering.** One runtime's default
string sort compares UTF-16 code units. For a key containing a character above
U+FFFF this disagrees with byte order: the sort places such characters *before*
U+E000–U+FFFF, byte order places them *after*. Two implementations sorting "the
obvious way" would therefore emit members in different orders.

→ §4.1.3 specifies ordering over **UTF-8 byte sequences**, and §4.1.4 explicitly
forbids a UTF-16 code-unit comparison.

**2. Default number-to-string emits exponential notation.** In one runtime the
integer 10²¹ renders as `1e+21`, and its integer predicate returns true for it,
so a naive implementation takes the integer path and emits a form no canonical
encoding may contain.

→ §3.2.4 forbids exponential notation and §3.2.5 caps magnitude at 2⁵³−1, which
is inside the range where every implementation is exact.

**3. Default rounding disagrees on negative halves.** This is the significant
one. One runtime's rounding function rounds halves toward positive infinity
(−0.5 → −0); the other rounds halves away from zero (−0.5 → −1). Measured on
0.5, ±1.5, ±2.5 and ±0.00005, the two disagree on every negative case.

Coordinates are non-negative so they never reach it, but a numeric answer can be
negative — a temperature, a delta, a laboratory value — so the defect is
reachable in ordinary use.

→ §3.3.3 and §3.3.4 require the magnitude to be rounded and the sign reapplied
afterwards, which removes the disagreement. Verified: with that rule both
runtimes agree on every case above and on full canonical text for −0.00005,
−3.14159, 120.05, −0.0 and −7.5.

**4. Fixed-point formatters agreed — and are still forbidden.** The two
runtimes' fixed-point formatters produced identical output at scale 4 for ten
values including several classic rounding traps. §3.3.5 nonetheless requires the
scaled-integer path, because agreement today is not a guarantee across future
versions of either platform and the integer path costs nothing.

## Decision

Pin all four rules normatively in `canon-v1.md`, and record the measurements
here rather than only in a terminal session, because in five years the question
"why is this written so awkwardly" will be asked by someone who cannot re-derive
the answer from the code.

## Consequence

The specification is stricter than its reference implementation, and that
implementation would fail three of its own conformance vectors. That is the
intended outcome of specifying before implementing.
