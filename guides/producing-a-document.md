# Producing a document

Turning a finished record into something a person can read — and knowing what
that thing may and may not claim.

Every `elixir` block below is executed in CI against `eh_surveys` alone.

## The record is not the document, and that is the whole of it

`docs/design.md` §6 holds that **a rendered document is not the stored format**.
The record is canonical bytes and a digest; a PDF, an HTML page or a printed
sheet is a **derived view** of it, the way a CSV export is. Deriving one is a
product decision — page size, letterhead, which fields to show, what language —
and a library making it for you would be a library you have to fight the first
time somebody in legal asks for a different footer.

So there is no renderer here and no PDF backend, and `docs/adr/0016` gives the
second reason, which is the one that settles it: a PDF backend needs a runtime
**outside the BEAM** — a browser, `wkhtmltopdf`, or a PDF writer to maintain
forever. The moment the library owns one, every consumer maintains it, including
the ones who only ever wanted a web page.

What you get instead is the record as data, and it is enough.

## A record is self-sufficient

This is the claim the whole design rests on, so it is worth watching it hold.
`canon-v1` §6.5.1 puts the **text the respondent saw** inside the payload —
label, hint, gate, option labels in presentation order — so a reader holding only
the bytes and the specification can render the record without consulting any
table.

```elixir
alias EhSurveys.{Definition, Evidence, FieldType, Grant, Question, Runner}

{:ok, draft} =
  Definition.new(
    slug: "discharge_summary",
    kind: :consent,
    assurance: :sealed,
    signature_required: :none
  )

draft = %{
  draft
  | questions: [
      %Question{
        key: "collected_by",
        label: "Who is collecting the prescription?",
        gate: :blocking,
        type: %FieldType.SelectOne{
          options: [
            %FieldType.Option{value: "patient", label: "The patient"},
            %FieldType.Option{value: "relative", label: "A relative or friend"}
          ]
        }
      },
      %Question{
        key: "notes",
        label: "Anything the pharmacist should know?",
        gate: :optional,
        type: %FieldType.LongText{}
      }
    ],
    entry: "collected_by",
    edges: %{
      "collected_by" => [%{target: {:node, "notes"}}],
      "notes" => [%{target: {:terminal, "done"}}]
    }
}

{:ok, published, _warnings} = Definition.publish(draft)
{:ok, grant} = Grant.new(identity_method: "counter_staff")

{:ok, _descriptor, state} = Runner.start(published, grant, channel: "desk", ttl: {:hours, 1})
{:ok, _descriptor, state} = Runner.answer(state, "collected_by", "relative")
{:ok, _descriptor, state} = Runner.outcome(state, "notes", :refused)
{:ok, record} = Runner.complete(state, id: "record_1")
```

`Evidence.of/1` hands that record over as data: the bytes, the digest, and a
projection in presentation order.

```elixir
bundle = Evidence.of(record)

"discharge_summary" = bundle.payload.template.slug
1 = bundle.payload.template.version
:sealed = bundle.payload.assurance
"desk" = bundle.payload.channel
"counter_staff" = bundle.payload.identity_method

[collected_by, notes] = bundle.payload.steps

"Who is collecting the prescription?" = collected_by.label
:answered = collected_by.outcome
"relative" = collected_by.value

[%{"label" => "The patient", "value" => "patient"}, %{"label" => "A relative or friend", "value" => "relative"}] =
  collected_by.options

"Anything the pharmacist should know?" = notes.label
:refused = notes.outcome
nil = notes.value
```

Two things there are the point of the whole exercise.

**The option's label is in the record**, not just `"relative"`. Re-word that
option next year and this record still says what this person was offered. §6.5.2
is explicit that option labels can be load-bearing in a dispute.

**A refusal is in the record as a refusal.** Not as a blank, not as `nil` on its
own: `outcome: :refused` beside `value: nil`. A document that printed an empty
line there would be dropping a fact somebody may need.

## Rendering it is about twenty lines

Really. `examples/plain/lib/plain/render.ex` is twenty-four lines including the
HTML escaper, and a test counts them so the claim stays a measurement. The shape
is: walk `bundle.payload.steps`, print each `label`, print the `value` — through
the option list when there is one, so the reader sees the label rather than the
stored value — and print the outcome for a step that was not answered.

```elixir
render = fn bundle ->
  Enum.map_join(bundle.payload.steps, "\n", fn step ->
    shown =
      case {step.outcome, step.options} do
        {:answered, nil} -> to_string(step.value)
        {:answered, options} -> Enum.find_value(options, step.value, &(&1["value"] == step.value && &1["label"]))
        {outcome, _options} -> "(#{outcome})"
      end

    "#{step.label}: #{shown}"
  end)
end

"""
Who is collecting the prescription?: A relative or friend
Anything the pharmacist should know?: (refused)\
""" = render.(bundle)
```

That is the whole idea. Yours will produce HTML or a PDF and will look nothing
like it, which is why it is in a guide and an example rather than in the library.

## What the document may claim, and what it may not

This section exists because a rendered document is the artefact a person
actually holds, and it is therefore the artefact that will over-claim.

**It may say what the record says.** The questions as they were asked, the
answers as they were given, the outcomes, the moment of completion, the
definition's slug and version, the assurance level, and the digest.

**It may not imply a proof the record does not carry.** Printing a digest on a
page proves nothing by itself: anybody can print a digest. What the digest is
good for is that somebody holding the **bytes** can recompute it. So if the
document is meant to be evidence, hand over the bytes with it — a sidecar file,
an attachment, a URL that serves them — and say plainly that the page is a
rendering and the bytes are the record.

**It must not present a `:plain` record as sealed.** A `:plain` record has no
bytes and no digest, and its bundle says so rather than failing:

```elixir
{:ok, plain_draft} =
  Definition.new(
    slug: "discharge_summary_plain",
    kind: :survey,
    assurance: :plain,
    signature_required: :none
  )

{:ok, plain, _warnings} =
  Definition.publish(%{plain_draft | questions: draft.questions, entry: draft.entry, edges: draft.edges})

{:ok, _descriptor, plain_state} = Runner.start(plain, grant, channel: "desk", ttl: {:hours, 1})
{:ok, _descriptor, plain_state} = Runner.answer(plain_state, "collected_by", "patient")
{:ok, _descriptor, plain_state} = Runner.outcome(plain_state, "notes", :skipped)
{:ok, plain_record} = Runner.complete(plain_state, id: "record_2")

plain_bundle = Evidence.of(plain_record)

nil = plain_bundle.bytes
nil = plain_bundle.digest
:not_sealed = Evidence.verify(plain_bundle)

true = is_list(plain_bundle.payload.steps)
```

The projection is whole either way — a `:plain` record has answers, a path and
the pinned question text, and all of that is real. What it does not have is a
proof, and a document that laid one out in the same typeface as a sealed record's
would be the honest half of the system undone by the printable half.

**The document is not the retention.** Keep the record. A rendering is
reproducible from it at any time, and a record reconstructed from a rendering is
not a record.

## Where the bytes come from

`Evidence.of/1` above is pure and asks nobody, because a caller holding a record
already holds every fact a bundle contains. Reading one **out of a store** is a
different thing and goes through a different door:

```elixir illustrative
{:ok, bundle} =
  EhSurveys.Evidence.export(record_id,
    store: MyApp.Surveys.Store,
    context: conn,
    repo: MyApp.Repo
  )
```

`export/2` asks `{:export_evidence, id}` — **not** `{:read, id}`, and not both.
It is the widest yes in the authorisation vocabulary: it hands out the answers,
the pinned question text, the signature geometry and the canonical bytes. Both
shipped `EhSurveys.Access` adapters refuse it, so no shipped configuration
exports anything, and a host granting it should know it is granting more than a
read. `examples/headless` does exactly this over HTTP and checks the digest
against the bytes on the way out.

## Signatures, when the document has one

The record carries geometry: strokes of `[x, y]` points with both coordinates
normalised to `0..1`, plus the width and height of the surface they were drawn
on. Not pixels — pixels bind a signature to one device, and normalised
coordinates can be redrawn faithfully at any size.

```elixir illustrative
{:ok, ink} = EhSurveys.Ink.from_payload(record.ink["signature"])
path = EhSurveys.Ink.to_svg_path(ink, 800, 250)
```

That is an SVG path, which drops straight into a page at whatever size the page
wants. `examples/kiosk` captures one and redraws it at two sizes neither of which
it was captured at.

Do not rasterise it into the record. A flat image has no text layer, no
accessibility and no determinism, and §6.7.2 is why the coordinates are the way
they are.

## What to read next

- **`examples/plain`** — the twenty-four-line renderer, run in CI.
- **`examples/headless`** — the export over HTTP, and the `404`-not-`403` that
  keeps a record's existence from leaking.
- **`guides/choosing-a-level.md`** — what the document is allowed to claim, one
  level at a time.
