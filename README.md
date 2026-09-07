# eh-surveys

Surveys and forms for Elixir: versioned definitions, answer-driven branching,
delta-fill for returning respondents — and an **optional** tier of evidentiary
guarantees for the forms that need to be provable.

> **Status: pre-alpha, and nothing here is usable yet.** The specifications
> were written before the code, deliberately, because the canonical byte
> encoding cannot be changed once records exist. They are now frozen, and the
> implementation has started: definitions and the assurance ladder exist, the
> canonicaliser does not. See `IMPLEMENTATION.md`.

## The idea

Most forms just need to be collected. Some need to be *provable* — that the
content has not changed since it was signed, that a specific person signed it,
that it existed no later than a stated moment. Those are different problems with
different costs, so they are different levels rather than one product:

| Level | Adds | External service | Cost per document |
|---|---|---|---|
| `:plain` | nothing | none | zero |
| `:sealed` | canonical bytes, tagged hash, append-only, immutable versions | none | zero |
| `:signed` | a captured signature with a signer role and identity method | none | zero |
| `:timestamped` | an RFC 3161 token, under a legal presumption of time and integrity | a timestamp authority | **non-zero** |
| `:qualified` | a qualified electronic signature | a trust provider | non-zero |

`:plain` through `:signed` are entirely free — no vendor, no per-document fee, no
account. Only the top two cost money, and they live in packages you never have to
install. The level is declared **per definition**, so one application can run a
`:plain` satisfaction survey next to a `:signed` consent.

## What this is not

There is no builder UI, and there are no response charts. This is the engine such
a product is built on: everyone using it builds their own frontend, so the
contract is a serialisable render descriptor plus a JSON API, and the LiveView
components are a deliberately basic reference implementation.

**It is an Elixir library**, and the payload is produced server-side. The
specifications and the conformance corpus in `spec/` are deliberately
language-neutral, so an implementation in another language can conform and prove
it — but this project does not ship one. See `docs/adr/0006`.

**If you need to collect a few answers and read them in a spreadsheet, use a
hosted form product.** It is free and finished. Use this when a form has to be
versioned, branched, offline-capable, self-hosted or provable — ideally more than
one of those.

## Licence

Apache-2.0.
