# kiosk — a supervised device

A tablet on a counter, running one consent form at `:signed`. This directory
holds three things ADR 0016 and ADR 0006 refused to put in the library, and each
was refused with an argument rather than a preference:

| retired | what it is here | why it is not the library's |
|---|---|---|
| `M28` | `Kiosk.Session`, `Kiosk.Sessions`, `Kiosk.Registry` | delivery is a loop around pure functions, and the loop is the host's (ADR 0005) |
| `M06` | `Kiosk.Pad`, `priv/static/pad.js` | a signature pad is UI, and the frontend contract is data (ADR 0006) |
| `M25` | `KioskWeb.FillLive` | published it would buy a version matrix and a compatibility promise for components a host is expected to replace |

```bash
mix demo
```

You need PostgreSQL, as `examples/headless` does, and the same
`EH_SURVEYS_DATABASE_URL`:

```bash
docker compose up -d
```

From the repository root, and it is the same one service the other examples
use: already running is already enough.

To click through it yourself, `mix phx.server` and open
`http://127.0.0.1:4041/devices/any_name_you_like`.

## The claim this example exists to check

**A crash costs the respondent nothing, and that is a property of where the
draft lives — not of a process the library supplies.**

`Kiosk.Session` holds four things: a device reference, an operator, a subject
and the identifier of a draft. Every move goes through `EhSurveys.Fill`, which
loads the draft, makes one move and writes it back, so the answers are a row
before the reply reaches the screen. `mix demo` kills the session mid-fill,
attaches a new one to the same device, and the respondent is where they were.

The counterfactual is in `test/kiosk_test.exs`, because a resume that would have
worked anyway proves nothing: the same fill driven through `EhSurveys.Runner` —
pure, in memory, writing nowhere — leaves no row for anything to come back to.

## What else it shows

**`:signed` needs two things at once, and they arrive from different places.**
`subject_ref` is on the grant, because attribution is supplied once when the
fill opens. `signer_role` arrives at completion, because it is the capacity the
person acted in and that is not known until they have signed.

**Publication checks the level's own promise.** `:signed` promises a captured
signature, and only a `:blocking` node is one a route cannot pass unanswered —
so a `:signed` definition that declares no blocking `signature` question is
refused at authoring time rather than discovered at the counter.

**A statement is a node, not a heading.** "Please read the leaflet" is text
somebody may later have to prove they were shown, so it is a `statement` node
that carries its label into the payload and appears on the path as `presented`.
A section title would not reach the record at all. ADR 0026.

**A reprompt writes nothing.** The screen sends `"maybe"` to a yes-or-no
question; `Kiosk.Channel` says ask again; the draft's version token does not
move and the path gains no step.

**Reduction happens once, before the digest.** A pen at sixty hertz gives about
three hundred points for a signature that twenty-four describe as well.
`Kiosk.Pad` reduces on the way in — never on the way out, and never twice,
because encoding one set of points and storing another invalidates the record
(`canon-v1` §6.7.6). The demo prints what the reduction cost.

**Coordinates are normalised, not pixels.** The run redraws the stored
signature at 120×40 and at 960×320, neither of which is the size it was
captured at. A capture in pixels is refused.

**A blocking question offers no way to decline**, because the gate travels in
the descriptor and the screen reads it rather than guessing.

## What CI does not run, and it is one file

`priv/static/pad.js` — the canvas that turns a finger on glass into normalised
coordinates. Running it needs a browser, and a browser in the build is the
runtime outside the BEAM that ADR 0016 retired the PDF milestone to avoid. Its
server half, `Kiosk.Pad`, is tested; the canvas is not, and this paragraph is
here so it does not look tested.

Every other **event** is executed. `Phoenix.LiveViewTest` drives
`KioskWeb.FillLive` server-side — mount, answer, reprompt, sign, complete —
with no browser, no bundler, no `assets/` directory and nothing downloaded at
build time. `phoenix.js` and `phoenix_live_view.js` ship prebuilt in their own
packages' `priv/static`, and `KioskWeb.Endpoint` serves them from there.

That is not the same as "everything is executed", and this paragraph used to
say it was. `Phoenix.LiveViewTest` is not a browser: it reads an element's
`phx-value-*` attributes and sends them, where a browser overwrites the `value`
key with the element's own — so from `M31` until `M43` every `boolean`,
`consent` and `select_one` question here was **unanswerable on a screen** while
these tests were green over it. Trap 110. What a test can hold is the markup,
and `test/fill_live_test.exs` now holds it; what found the defect was somebody
opening the page.

## Files

    lib/kiosk/session.ex     the GenServer: about a hundred lines, and yours to copy
    lib/kiosk/sessions.ex    the DynamicSupervisor, and the two ways a session starts
    lib/kiosk/registry.ex    one session per device, and the gap between a death and a deregistration
    lib/kiosk/channel.ex     what a tablet can present, and what it asks again about
    lib/kiosk/pad.ex         the signature pad's server half
    lib/kiosk/access.ex      a kiosk fills forms and reads nothing
    lib/kiosk/form.ex        the consent form, at :signed
    lib/kiosk_web/fill_live.ex  the reference LiveView
    priv/static/pad.js       the canvas — the one file CI does not execute
    lib/kiosk.ex             the run
