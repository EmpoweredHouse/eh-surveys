# 0018 — Signing is core; there is no `eh_surveys_sign`

Date: 2026-09-09 · Status: accepted · Supersedes one package name in ADR 0002
· Amends `README.md`'s architecture diagram

## Context

ADR 0002 reserved `eh_surveys_sign` beside `eh_surveys_tsa` and separated them
deliberately: "Signing is free; qualified timestamping requires a paid
third-party service and carries ASN.1 machinery. A consumer who wants
handwritten signatures and no vendor bill must not acquire an RFC 3161 client in
their dependency tree." That reasoning is right and is not in question here.

The package it implies is empty. Ask what would be inside it. `:signed` adds a
captured signature with a `signer_role` and an `identity_method`, with no
external service and zero cost per document (§1). The geometry is
`EhSurveys.Ink`, and §1.2 already decided that the canonicaliser, the integrity
functions and ink geometry stay **in core** even though only `:sealed`+ invoke
them — they are dependency-free and small, and "hiding them behind a package
boundary would mean the free tier's most useful capability needs an install". The
signature field is a `FieldType`, dispatched through a protocol. The legal gate
is one column (ADR 0007). Every part of signing is already in the core,
correctly, for reasons recorded before this ADR.

So the package would hold nothing while continuing to tell every reader of the
architecture diagram that the middle rung of the ladder is an add-on. That
implication is the real cost: someone deciding whether this library fits counts
the packages a signed consent form needs, and gets the wrong number.

## The decision

There is no `eh_surveys_sign`, now or later. Signing is core and free, and the
diagram says so by listing two optional packages rather than three:
`eh_surveys_postgres` for persistence, `eh_surveys_tsa` for the paid top rung.

`:qualified` stays what §6 already calls it — a documented seam, not a package.
If a trust provider is ever integrated it becomes a package named at that point,
for work that exists.

## Consequences

ADR 0002's availability check stays as history. A name checked as available and
then not used costs nothing, and the record of what was checked when is worth
keeping; `eh_surveys_render` and `eh_surveys_oban` from that same list are dead
for a different reason, since ADR 0016 retired the work rather than the name.
`eh_surveys_phoenix` was in that sentence too, and should not have been — the
JSON API is `M19` and was never retired. ADR 0019 corrects it and names the
package.

Two optional packages remain, and one of them exists.
