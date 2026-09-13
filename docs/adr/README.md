# ADRs

One file per decision: `NNNN-short-title.md`. The rejected alternatives carried
in from prior research get one each, so their reasons outlive the person who
made them.

**A closed record keeps its text.** A superseded sentence inside an accepted ADR
is corrected *elsewhere* — in `docs/design.md`, or in the ADR that supersedes
it — and never edited in place, because a record says what was decided *when*.
`docs/adr/0021` and `docs/adr/0027` carry sentences that are no longer true
about `identity_method`, deliberately.

This index is **generated** by `scripts/adr-index.py` from the records' own
headers, and `--check` fails when it is stale. Edit a record, not this file.

| # | Decision | Date | Status | What else the header says |
|---|---|---|---|---|
| [0001](0001-monorepo-not-umbrella.md) | A monorepo of sibling mix projects, not a mix umbrella | 2026-09-07 | accepted | — |
| [0002](0002-package-names.md) | Package names, and their availability | 2026-09-07 | accepted | — |
| [0003](0003-numeric-and-ordering-rules-pinned-by-measurement.md) | Numeric and ordering rules pinned by measurement, not by assumption | 2026-09-07 | accepted | Affects: `spec/canon-v1.md` §3.2–3.4, §4.1 |
| [0004](0004-record-the-delivery-medium.md) | The record states its own delivery medium | 2026-09-07 | accepted | Affects: `spec/canon-v1.md` §6.2.1, §9.0 |
| [0005](0005-a-pure-driver-not-a-delivery-plugin-surface.md) | A pure driver, not a delivery plugin surface | 2026-09-07 | accepted | — |
| [0006](0006-the-library-is-elixir-the-spec-is-language-neutral.md) | The library is Elixir; only the specification is language-neutral | 2026-09-07 | accepted | Supersedes part of the plan's phase 1 |
| [0007](0007-one-legal-gate-enum-not-a-mode-and-a-flag.md) | The legal gate is one enum, not a mode plus a tablet flag | 2026-09-07 | accepted | Amends `docs/design.md` §1.4 |
| [0008](0008-a-questions-description-is-its-hint.md) | A question's description is its hint, and "required" is its gate | 2026-09-07 | accepted | Concerns `M09` |
| [0009](0009-a-guard-may-reference-a-sibling-branch.md) | A guard may reference a node on a sibling branch | 2026-09-08 | accepted | Concerns `M13` |
| [0010](0010-publish-the-content-that-was-analyzed.md) | Publish the content that was analyzed | 2026-09-08 | accepted | Concerns `M14` |
| [0011](0011-author-defined-order-without-shuffle.md) | Author-defined order without shuffle | 2026-09-08 | accepted | Concerns `M15` |
| [0012](0012-lock-record-owners-before-mutation.md) | Lock record owners before mutation | 2026-09-08 | accepted | Concerns `M16` |
| [0013](0013-a-field-type-says-how-it-is-stored.md) | A field type says how it is stored | 2026-09-09 | accepted | Concerns `M17` |
| [0014](0014-a-store-answers-in-four-ways-and-reads-its-own-writes.md) | A store answers in four ways, and reads its own writes | 2026-09-09 | accepted | Concerns `M17` |
| [0015](0015-the-library-asks-and-the-host-answers.md) | The library asks and the host answers | 2026-09-09 | accepted | Concerns `M18` |
| [0016](0016-a-survey-engine-not-one-applications-feature-set.md) | A survey engine, not one application's feature set | 2026-09-09 | accepted | Retires `M23`, `M24`, `M25`, `M27`, `M28` · Amends `docs/design.md` §2.2, §5 and §6, and adds §0 · Extends the test in ADR 0006 |
| [0017](0017-a-tally-is-not-an-analytics-engine.md) | A tally is not an analytics engine | 2026-09-09 | accepted | Amends `docs/design.md` §2.7 · Concerns `M35` |
| [0018](0018-signing-is-core-there-is-no-sign-package.md) | Signing is core; there is no `eh_surveys_sign` | 2026-09-09 | accepted | Supersedes one package name in ADR 0002 · Amends `README.md`'s architecture diagram |
| [0019](0019-the-http-surface-is-eh-surveys-web.md) | The HTTP surface is `eh_surveys_web`, and it is a router, not a server | 2026-09-09 | accepted | Corrects one consequence of ADR 0018 · Concerns `M19` and `M35` |
| [0020](0020-a-terminal-reached-is-not-consent-to-seal.md) | A terminal reached is not consent to seal | 2026-09-09 | accepted | Corrects `docs/design.md` §4 · Concerns `M19` |
| [0021](0021-nine-actions-and-a-fill-that-is-not-a-read.md) | Nine actions, and authoring is three of them | 2026-09-09 | accepted | Amends `docs/design.md` §3 · Concerns `M19` and `M35` |
| [0022](0022-erasure-refuses-a-sealed-record.md) | Erasure refuses a sealed record, and says what to do instead | 2026-09-10 | accepted | Rewrites `docs/design.md` §2.6 · Concerns `M20`, `M22` and `M35` |
| [0023](0023-a-tenth-action-and-two-sweeps-that-ask-nothing.md) | A tenth action, and two sweeps that ask nothing | 2026-09-10 | accepted | Extends ADR 0021 · Amends `docs/design.md` §2.5, §3 and §5 · Concerns `M20` and `M35` |
| [0024](0024-a-read-is-scoped-by-the-grant.md) | A read is scoped by the grant, and widening it is written by hand | 2026-09-10 | accepted | Amends `docs/design.md` §2.7 and §3 · Concerns `M35` |
| [0025](0025-ecto-is-a-driver-not-a-schema-layer.md) | Ecto is a driver, not a schema layer | 2026-09-10 | accepted | Concerns `M16`, `M17` |
| [0026](0026-a-section-groups-questions-and-the-record-does-not-know.md) | A section groups questions, and the record does not know | 2026-09-10 | accepted | Amends `docs/design.md` §2.2 · Concerns `M36` |
| [0027](0027-signed-is-checked-where-it-can-still-be-fixed.md) | `:signed` is checked where it can still be fixed | 2026-09-10 | accepted | Amends `docs/design.md` §1.1, §1.2 and §1.4 · Concerns `M21` |
| [0028](0028-an-export-is-its-own-authority-and-the-bytes-are-the-record.md) | An export is its own authority, and the bytes are the record | 2026-09-10 | accepted | Amends `docs/design.md` §2.7 and §4 · Extends ADR 0021 and ADR 0023 · Concerns `M22` |
| [0029](0029-a-carried-answer-must-not-make-the-new-record-lie.md) | A carried answer must not make the new record lie | 2026-09-10 | accepted | Amends `docs/design.md` §2.2, and adds §4.2 · Concerns `M26` |
| [0030](0030-rfc-3161-on-the-beam.md) | RFC 3161 on the BEAM: go, and the seam falls at transport | 2026-09-10 | accepted | proposed by the implementer, ratified by the maintainer, which is the only way a decades-long undertaking gets taken · Records the `M29` gate · Narrows one word in ADR 0016 · Amends `docs/design.md` §1, §1.1 and §2.2 · Concerns `M30` |
| [0031](0031-timestamped-says-what-it-proves.md) | `:timestamped` says what it proves, and the archive is beside the token | 2026-09-11 | accepted | Records the three decisions `docs/milestones/M30` reserved, and three it did not · Amends `docs/design.md` §1, §1.1, §1.2 and §2.2, and `README.md`'s ladder table · Extends ADR 0030 · Concerns `M30` |
| [0032](0032-an-example-is-a-host-not-a-package.md) | An example is a host, not a package | 2026-09-11 | accepted | Records what `examples/` is, what it may cost, and what may depend on it · Extends ADR 0016 · Concerns `M31` |
| [0033](0033-the-trap-list-is-a-document-with-an-owner.md) | The trap list is a document with an owner | 2026-09-11 | accepted | Records where the accumulated list of traps lives, and what checks it · Concerns `docs/traps.md` |
| [0034](0034-the-neutrality-gate-keeps-the-half-it-owns.md) | The neutrality gate keeps the half it owns | 2026-09-11 | accepted | Records why `neutrality.sh` no longer fails when no denylist is configured · Corrects `CLAUDE.md` and `CONTRIBUTING.md` · Retires trap 12 |
| [0035](0035-a-fifth-example-and-the-attachment-seam-is-not-a-behaviour.md) | A fifth example, and the attachment seam is not a behaviour | 2026-09-11 | accepted | Takes the go/no-go ADR 0032 reserved on the number of examples, and decides what `AttachmentStore` is · Amends `docs/design.md` §6 · Extends ADR 0032 · Concerns `M37` |
| [0036](0036-the-descriptor-carries-the-types-config.md) | The descriptor carries the type's config, and it is the whole config | 2026-09-11 | accepted | Records why `EhSurveys.Descriptor.Field` gains `config` · Amends `docs/design.md` §4 · Concerns `M39`, and `M37` for where it was found |
| [0037](0037-a-definition-read-asks-to-edit.md) | A definition can be read back, and the read asks to edit | 2026-09-11 | accepted | Records the two routes that read a definition and which action they ask · Concerns `M40`, and `M37` for where it was found |
| [0038](0038-going-back-is-a-view-and-not-a-position.md) | Going back is a view, and the draft does not move | 2026-09-11 | accepted | Records the read `M41` adds and the position setter it rejects · Concerns `M41`, and `M37` for where it was found |
| [0039](0039-the-top-rung-is-refused-rather-than-warned-about.md) | The top rung is refused at publication, not warned about | 2026-09-12 | accepted | Narrows `docs/design.md` §6 · Concerns `M45`, and `M44` for the demonstration that found it |
| [0040](0040-a-form-may-demand-a-subject-or-refuse-one.md) | A form may demand a subject, or refuse one, and the check is presence | 2026-09-13 | accepted | Extends `docs/design.md` §3 · Concerns `M42` |
| [0041](0041-the-diagrams-are-not-rendered-in-ci.md) | The diagrams are not rendered in CI, and the README says so | 2026-09-13 | accepted | Concerns `M46` |
