# studio — a form is built, then filled, then checked

Somebody builds a definition over the JSON API, somebody else fills it in on a
screen, and a third person checks the record afterwards. All fifteen field types
are drawn, and the signature is one of them.

```bash
mix demo
```

You need PostgreSQL, as `examples/headless` and `examples/kiosk` do, and the
same `EH_SURVEYS_DATABASE_URL`:

```bash
docker compose up -d
```

From the repository root, and it is the same one service the other examples
use: already running is already enough.

To click through it yourself, `mix phx.server` and open
`http://127.0.0.1:4042` — the builder. It links to a fill, and the fill links to
the record.

## Why this example exists, which is not "to show you the types"

`docs/adr/0035` accepted a fifth example and refused the obvious reason for it.
"A reader should see all fifteen types in one place" is a request for a
catalogue, and a catalogue is a product — the thing ADR 0016 declined to ship
and `docs/adr/0032` warns an example can quietly become. An authoring UI is the
most tempting thing in this repository to depend on, and it carries no version
matrix, no compatibility promise, and may be deleted without ceremony.

What this is for instead: **three claims the repository made and nothing ran.**

| the claim | where it was written | what runs it here |
|---|---|---|
| a definition posted and read back is the same document | `EhSurveys.Authoring.Params`, `EhSurveys.Web.Json.question/1` | the builder posts, reads back, and compares |
| a host puts a file behind an `attachment` and the record keeps a reference | `EhSurveys.FieldType.Attachment`, `docs/design.md` §6 | `Studio.Attachments`, and the record checked for bytes |
| a host posts an RFC 3161 request over the wire | `docs/adr/0030` | `Studio.Timestamps`, when you point it at an authority |

The first two were **false when written**. There was no route that read a
definition back — `M40` added two. There was no `AttachmentStore` behaviour,
though two documents named one — `docs/adr/0035` decided it is a seam the host
fills and corrected both. Neither was found by reading the code.

A fourth thing turned up on the way: the frontend contract could not draw a
`grid` or a `scale` at all, because `EhSurveys.Descriptor.Field` carried no
`config`. `M39` and `docs/adr/0036`.

A fifth: nothing could draw a page the respondent had already passed, so a Back
button could not be written against this library at all — although
`spec/flow-v1.md` §6.4.1 keeps a draft's answers precisely for a respondent who
"changes a gating answer and **returns**". `M41` added the read and
`docs/adr/0038` says why it is a read: a draft whose position moved backwards
completes into a record missing answers nobody took back.

## What it shows

**Fifteen render clauses and no fallback.** `examples/kiosk` has four clauses
and sends everything else to `<input type="text">`, which is how six types
stayed unexercised across four examples that all appeared to render them. Here
a type this screen does not know **raises**. `test/coverage_test.exs` reads
`packages/eh_surveys/lib/eh_surveys/field_type/` and compares it with the
clauses, so a sixteenth type turns this example red without anybody
remembering.

**A Back button, and the fill does not move behind it.** The screen asks
`EhSurveys.Fill.page_at/3` for a page already answered and remembers what it is
showing; the draft is untouched, so `descriptor/2` still answers where the
respondent had got to. Changing an answer there reroutes through the ordinary
write path and puts them back where they were. Which page "back" is comes from
the descriptor's own path rather than from anything this screen tracks, which
is why it keeps working a second and third time.

**Three fields are drawn from the type's own declaration.** A `grid`'s
`options` are its **columns**; its rows are what was asked and live in
`config`. A `scale` keeps its whole range there, so this one is `0..10` rather
than the default `1..5` — a screen that guessed would be visibly wrong. A
`ranking` declares `top_n` of two over four options, so a screen reading only
`options` would invite an answer `cast/2` refuses every time.

**Authoring goes over HTTP; filling does not.** The builder posts to
`EhSurveys.Web.Router` because the round-trip claim is about a *decoded body* —
a builder holding structs would cover the same screens and prove nothing. The
fill screen calls `EhSurveys.Fill` directly, as `examples/kiosk` does, because
that half's claim is about a descriptor.

**The router is mounted in a Phoenix router**, which `examples/headless` does
from a `Plug.Router`. ADR 0019 says those are the same act. One thing does
change, and it cost an hour: `EhSurveys.Web.Router` reads the **raw** body, so
`StudioWeb.Endpoint` keeps `Plug.Parsers` off the forwarded path. A stock
Phoenix endpoint parses first, and the router then answers `422 slug is
required` to a request that carried one. `docs/traps.md` 107.

**Publication's refusals are caused, not described.** A `:signed` definition
with no blocking `signature` question is refused — a draft may hold it, which
is the part worth seeing, because an author is allowed to be half way through.
A guard that splits a page is refused by name. And two warnings come back
**without** blocking, because a terminal is reachable with a `:required`
question unanswered and a form that cannot express a refusal either loses it or
lies about it.

**The whole assurance ladder, published for real.** `docs/design.md` §1
describes five levels and this example used to publish at one of them. The
builder now offers all five and reads what each costs from
`EhSurveys.Assurance.cost_profile/1` rather than restating it. Three publish
with nothing configured; `:timestamped` and `:qualified` are refused naming the
key they want.

`:qualified` is refused for a different reason from `:timestamped`, and the
difference is the whole of `M45`. It **used to publish**, given any module at
all as its signer, because that key names no behaviour for the library to
check — and a record then sealed claiming `qualified` with nothing qualified
behind it, inside the signed bytes where `canon-v1` freezes it. This example is
what found that. `docs/adr/0039` shut the door: publication refuses the level
whatever is configured, because configuring a key is not a remedy for a seal
that is not produced. The demo now shows the refusal holding against a
configured signer.

Dropping the form to `:plain` moves its own promise too. `signature_required`
is the definition saying a handwritten signature will be provable, and the
library refuses that pair below `:signed` — so the body drops to `"none"` and
the `signature` question stays. Lowering a level is not a setting.

**Three roles in one application, and the refusals between them.** The author
builds and reads nothing; the respondent fills and reads nothing back,
including their own answers once sealed; a third party reads the record. The
second refusal is the one that surprises and `examples/headless` records it
too: designing a form is not a reason to see the answers.

**The attachment seam, filled once.** `Studio.Attachments` is content-addressed
local disk and is the thing a host swaps for S3 — `put/2` becomes a
`PutObject`, `fetch/1` a signed URL, and nothing above it changes because the
answer is an opaque reference. There is deliberately no behaviour to implement:
`docs/adr/0035` decided the library would never call one.

**The signature is reduced once, on the way in.** Never on the way out, and
never twice — encoding one set of points and storing another invalidates the
record (`spec/canon-v1.md` §6.7.6). The verification screen redraws it at two
sizes, neither of which is the one it was captured at.

## Timestamping, and why no authority is named in the code

`:timestamped` is wired and **no provider appears under `lib/`**. ADR 0030
measured this: the protocol is free and a token from a public authority
verifies through the same eight checks as any other, but what money buys is a
trust anchor somebody else will accept. A free authority runs its own root,
which is in no operating-system trust store, is not a qualified trust service
under eIDAS, and undertakes nothing about existing in thirty years. That record
ends by naming no provider and recommending none, so neither does this.

Two variables, no defaults:

```bash
STUDIO_TSA_URL=https://freetsa.org/tsr \
STUDIO_TSA_ANCHORS=/path/to/their-root.pem \
  mix demo
```

`freetsa.org` is one thing you may type, with that caveat attached. The anchors
are separate and required because `EhSurveys.Tsa.stamp/2` will not take them
from the response — *a self-signed certificate that arrived with the thing it
vouches for vouches for nothing*. Trusting a root is the host's undertaking and
not an example's to make.

With neither set, the demo checks the **refusal**: a `:timestamped` definition
is turned down until a client is configured. That is a check rather than a
skip, and it is the branch CI runs — a gate that needs a third party is a gate
that goes red on somebody else's Tuesday.

## What CI does not run, and it is one file

`priv/static/pad.js` — the canvas that turns a finger on glass into normalised
coordinates. It is byte-for-byte `examples/kiosk`'s, and running it needs a
browser, which is the runtime outside the BEAM that ADR 0016 retired the PDF
milestone to avoid. Its server half, `Studio.Pad`, is tested; the canvas is
not, and this paragraph is here so it does not look tested.

Everything else is executed. `Phoenix.LiveViewTest` drives `StudioWeb.FillLive`
server-side through all fifteen types, and `mix demo` runs the whole loop
against a real database and a real socket.

## Files

    lib/studio/catalogue.ex      the definition, as the JSON a builder posts
    lib/studio/client.ex         :httpc, because these are real requests
    lib/studio/access.ex         three roles, and the two refusals between them
    lib/studio/channel.ex        what a browser form sends, and what a type means
    lib/studio/attachments.ex    the seam a host swaps for S3
    lib/studio/timestamps.ex     a real TSQ, when you point it at an authority
    lib/studio/pad.ex            the signature pad's server half
    lib/studio_web/endpoint.ex   where Plug.Parsers is kept off the router
    lib/studio_web/router.ex     three screens, and the library router mounted
    lib/studio_web/build_live.ex the builder: post, read back, publish
    lib/studio_web/fill_live.ex  fifteen clauses and no fallback
    lib/studio_web/verify_live.ex  the record, re-hashed and redrawn
    priv/static/pad.js           the canvas — the one file CI does not execute
    lib/studio.ex                the run
