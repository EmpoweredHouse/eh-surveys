# 0035 — A fifth example, and the attachment seam is not a behaviour

Date: 2026-09-11 · Status: accepted · Takes the go/no-go ADR 0032 reserved on
the number of examples, and decides what `AttachmentStore` is · Amends
`docs/design.md` §6 · Extends ADR 0032 · Concerns `M37`

## Context

ADR 0032 wrote down what `examples/` is and left one thing open on purpose:

> **How many examples there should be.** Four, named by `examples/README.md`
> before any of them existed. A fifth is a decision somebody takes in writing,
> and the reason to be slow about it is in ADR 0016's own history: this plan
> grew by absorbing one more obviously-right thing at a time.

This is that decision, and the reason to be slow applies to it by name. A fifth
example is obviously right. So was every milestone ADR 0016 retired.

What prompted it: the four examples render nine of the fifteen field types
between them, and none of them lets anybody **author**. `Kiosk.Form` hardcodes
its consent form and publishes it like a seed; `Kiosk.Access` refuses all three
authoring actions on a device deliberately; `KioskWeb.FillLive` renders
`statement`, `boolean`/`consent`, `select_one` and `signature` and sends
everything else to a generic text input. A reader asking *which type do I use
for this, and how do I check the signature verified* assembles the answer from
three directories and a moduledoc.

That framing is the trap, and naming it is half of this record. "A reader should
be able to see all the types in one place" is a request for a **catalogue**, and
a catalogue is a product. It is the justification that ends in
`eh_surveys_liveview` with a version matrix, by the exact route ADR 0032
described: an example gets copied, somebody improves it, somebody else wants the
improvement. An authoring UI is the most depend-able thing this repository could
contain, because it would be the most useful one.

So the question is not whether a studio would be nice. It is whether there is a
claim this repository makes that nothing executes, and that only a host can
execute.

## The evidence, which is ADR 0032's own

ADR 0032 closes on a paragraph it introduces as *evidence that this is the shape
of value examples have*: `EhSurveys.Web.Router`'s documentation showed a host
mounting it with `Plug.Router`'s `forward/2`; that macro calls `init/1` at
compile time and stores the result in a module attribute, and
`EhSurveys.Web.Options.validate!/1` returned an anonymous function in it, so the
documented mount did not compile. Ninety-five tests missed it because every one
of them mounts the way a test mounts. **The suite proves the router; only a host
proves the mount.**

That shape has recurred three times, and nobody went looking for any of them.

**1. `EhSurveys.AttachmentStore` does not exist.** Two documents describe it —
`packages/eh_surveys/lib/eh_surveys/field_type/attachment.ex` and
`docs/design.md` §6 — and `grep -rn "defmodule EhSurveys.AttachmentStore"
packages/` finds nothing. It has been false since it was written, for the same
reason the LiveView sentences were false until `M31`: nothing host-shaped ever
needed to put a file anywhere, because `attachment` is one of the six types no
example renders. A type nobody renders has nowhere to store a file, and a
document about where files go stays unread.

**2. `EhSurveys.Authoring.Params` asserts a round trip that nothing executes.**
Its moduledoc: *a definition posted and then read back carries the same two
members, so a builder edits what it was given.* That is a property of the
decoder, the encoder and the store agreeing, and the only thing that tests it is
a builder. There isn't one.

**3. ADR 0030 located the RFC 3161 seam at transport, and nothing crosses it.**
`eh_surveys_tsa` builds and verifies tokens and performs no HTTP by design —
that was `M29`'s missed argument, *where the request bytes are posted*. Nothing
in this tree posts a TSQ from a host, so the seam is described and
undemonstrated.

Three claims, one of which has already produced a wrong document. That is a
different argument from "a reader would like a catalogue", and it is the one
this record acts on.

## Decision

### 1. There is a fifth example, and it is not a catalogue

`examples/studio` is accepted, as `M37`, under ADR 0032's five rules unchanged.

**Its purpose is to execute claims this repository makes and nothing runs** —
not to display the type set. The distinction is operative rather than
rhetorical, because it decides what the example is obliged to contain:

- The fifteen render branches **follow** from the purpose instead of motivating
  it. Six types are unexecuted anywhere outside unit tests and `attachment` is
  the one that already cost a wrong document, so covering the set is how the
  claims get executed rather than a target of its own.
- **A branch earns its place by executing a claim, not by completing a set.** If
  `canon-v2` adds a sixteenth type and no claim about it is unexecuted, this
  example is not obliged to grow. A catalogue would be; a proof is not.
- The authoring half goes over the JSON API rather than the Elixir API, because
  claim 2 is about a decoded body. An example that authored from structs would
  cover the same screens and prove nothing.

**ADR 0032's rule 4 is what makes this affordable.** An example may be deleted,
without deprecation or ceremony. If the studio becomes a product — if somebody
asks for it as a package, or a version matrix appears around it — the remedy is
already written and requires no new decision.

### 2. The attachment seam is the host's, and it is not a behaviour

`EhSurveys.AttachmentStore` **will not be declared.** Both sentences describing
it are corrected in this commit to say what is true: an `attachment` answer is
an opaque reference the host supplies, the host puts the file wherever it likes,
and nothing in this library opens, reads, moves or deletes one.

The drift is traceable and worth recording, because it was one word.
`docs/milestones/M09` wrote *"constraints live where the file lives, behind the
host's `AttachmentStore`"* — a name for a thing the **host** owns, which is
correct and stays, because a closed record keeps its text. The two documents
that came after rendered it as *"an `AttachmentStore` behaviour — with no shipped
implementation, stated explicitly rather than implied"*, which reads as a module
this library declares and does not populate. Nobody decided that; a possessive
became an article.

Three reasons not to resolve it the other way.

**The library would never call it.** Compare `EhSurveys.Store`: nineteen
callbacks, every one of them invoked by library code, which is what makes the
contract real and the conformance suite possible. A behaviour nothing invokes
has no conformance suite because there is nothing to conform to — it is a doc
page with a compile-time check attached.

**Declaring one would buy a version matrix for that doc page.** A host writing
`@behaviour EhSurveys.AttachmentStore` acquires a compatibility surface:
adding a callback breaks every host at compile time, in a release whose notes
would have to explain a contract the library never exercised. ADR 0032's whole
argument for the LiveView reference living in `examples/` is that it carries no
such promise; declaring this would take one on for less.

**The library has already declined to have a shape here, deliberately.**
`attachment.ex` says the type carries no `max_bytes` and no accepted-media list,
because *a bound this library could not check would be a claim it could not
keep*. A behaviour **is** a shape — names, arities, error tuples, a lifetime
model implied by whether there is a `delete` — and choosing one would be the
same claim relocated. Whether a store is content-addressed, whether a reference
survives an erasure, whether deletion is the host's or the library's: every one
of those is answered by declaring a callback, and this library has no standing
to answer any of them.

**What a host is told instead**, positively, in ADR 0022's pattern rather than
as a shortfall: attachments are supported, the answer is the reference, put the
file where your infrastructure already puts files, and hand back the string.
`examples/studio` shows one way — a module whose callers a host replaces with S3
— and it is an example precisely because the choice is the host's.

## Alternatives rejected

**Extend `examples/kiosk` instead of adding a directory.** The cheapest option
and it was taken seriously. It fails on the claims: two of the three live in
authoring, `Kiosk.Access` refuses authoring on a device, and that refusal is
one of the things the kiosk exists to demonstrate — a tablet on a counter that
can edit the consent form is not a kiosk. Making it author would trade a true
demonstration for a false one.

**A guide rather than an example.** `guides.sh` executes every
```` ```elixir ```` block against the core alone. All three claims need HTTP, a
database or LiveView, so every block would have to be fenced as unrunnable,
which is the ceiling `M32` put a counter on for exactly this reason. A guide
that cannot run the thing it describes is prose.

**Record the six unrendered types in `docs/traps.md` and stop.** The cheapest
option that changes anything. It fails on what it would have missed: the trap
list records places where the obvious reading of an API is wrong, and nobody
had read this one — `AttachmentStore` was not a subtle trap, it was a module
that was not there. A list of things to be careful about is not a substitute for
running the code.

**Declare `EhSurveys.AttachmentStore` in the core and let the studio implement
it.** Rejected above on three grounds. Worth adding that it is the option that
looks like the smallest change and is the only one that is irreversible: a
published behaviour is a published contract, and ADR 0022's rule about sealed
rows has a sibling here — a name in a released package is claimed permanently.

**Ship an implementation.** Filesystem or object store, either of which is an
opinion about infrastructure in a package whose central claim is zero runtime
dependencies at every assurance level.

## What this does not decide

**Whether there is a sixth example.** Five, now. ADR 0032's reason to be slow is
unchanged and has acquired an instance: this record is the plan absorbing one
more obviously-right thing, and the argument that it is worth it rests on three
named unexecuted claims rather than on the example being good. A sixth needs its
own three.

**What `examples/studio` contains.** `M37`'s work order, whose criteria are
committed before its code because a criterion chosen to fit fifteen branches
that already render is not a criterion.

**Whether some later version has an attachment behaviour.** This record says the
seam is the host's, and it says why: there is no caller. A version that wants a
behaviour wants a caller first, and that is a different design with a different
record.

## Consequences

`docs/design.md` §6's "No file storage" bullet and
`EhSurveys.FieldType.Attachment`'s moduledoc are corrected in this commit, which
is the discipline `CLAUDE.md` requires: a contradiction of `docs/design.md` gets
an ADR **and** a correction to that document, never a note elsewhere.
`docs/milestones/M09` keeps its text and is the one of the three that was right.

Neither correction points a reader at `examples/studio`, and the omission is
deliberate: `docs/design.md` is path-checked, the directory does not exist yet,
and a sentence promising it would be false from the day it was written — which
is the defect ADR 0032 recorded about the LiveView sentences and is not worth
committing a second time in the record that cites it. `M37` adds the pointer to
both documents in the commit that creates the directory.

ADR 0032's "How many examples there should be" paragraph is **superseded by this
record rather than edited**. It says four and gives its reason; both were true
when written, and the index carries this file for whoever reads the paragraph
next.

The counted claim `examples` moves from four to five when the directory exists,
not when this record does — `scripts/docs-check.py` counts subdirectories, and
`README.md`, `examples/README.md` and eight ungated sentences change in `M37`'s
commit.

`scripts/examples.sh` grows a `studio` entry with its own check floor, `studio`
in `NEEDS_DATABASE`, and `Studio` in the forbidden-namespace alternation. The
third is the one worth naming: `M31`'s reservation recorded the
`packages/`-may-not-depend-on-`examples/` invariant as settled while nothing
enforced it, and the enforcement it eventually got is a regex listing four
names. A fifth name absent from that list leaves the invariant unenforced for
exactly the newest code.

One thing this record does **not** buy, and it is the one to watch: nothing here
prevents the studio from becoming the thing ADR 0032 refused. The purpose
statement above is a sentence in a document, and every false sentence this
project has found was also a sentence in a document. What actually holds is rule
1 — nothing under `examples/` is published, checked by a script — and rule 4,
that an example may be deleted. The argument is the guidance; the gate is the
guard.
