# 0004 — The record states its own delivery medium

Date: 2026-09-07 · Status: accepted · Affects: `spec/canon-v1.md` §6.2.1, §9.0

## Context

The design was audited against a delivery medium other than a browser — a chat
application, a messaging gateway, a voice line — before the conformance corpus
was frozen.

Most of it was already ready, and not by luck: a node is exactly one question
(`flow-v1` §3.1.1), so a strictly sequential medium is the simplest consumer of
the traversal rather than a special case; the render descriptor carries no
markup; and authorisation already accepts a third-party-verified identity.

Two things were not ready.

## Decision 1 — `channel` is a payload member

The payload had no member naming the medium. `identity_method` does not cover
it: it says how the person was identified, not what they were looking at. A form
typed into a chat application and one signed on a supervised device in a waiting
room are materially different evidence.

The payload's governing principle is that a record must not depend on a table to
be understood — the reason it carries question text rather than question ids. A
record that cannot state its own medium fails that principle, and no column
outside the digest can repair it.

`channel` is therefore inside the digest: an opaque host-chosen identifier, never
null, carrying no semantics for the encoding.

## Decision 2 — the producer may be the server

§9 was written as though a client always builds the payload and the server
verifies it. For a medium that hosts none of our code there is no client to
verify, and server-side production is the *only* possible topology.

§9.0 now names both topologies and is indifferent between them. The bytes are
identical either way, which is the point of specifying them, and a record does
not state which produced it.

## Consequence, and the reason this ADR exists

Both changes were free today and would have cost a new canon version tomorrow,
after the corpus was frozen. That is the substance of this record: the audit was
worth running not because a chat interface is planned, but because **a question
that costs a version number tomorrow costs nothing today**, and the only way to
find those is to ask what the design assumes while the assumptions are still
cheap to revise.

A third change is library work rather than specification and is tracked in the
plan: a channel declares which field types it can render, and dispatching a
definition to a channel that cannot render one is refused at dispatch rather
than discovered mid-conversation. It composes with the signature-category gate
instead of duplicating it — the gate asks what the document's governing rule
requires, the capability check asks what the medium can physically do.
