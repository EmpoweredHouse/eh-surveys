# Choosing a level

The assurance level is declared **per definition**, it cannot be raised on a
record after the fact, and it decides what your records will be able to prove
for as long as you keep them. It is the decision this library asks you to make
on purpose.

Every `elixir` block below is executed in CI against `eh_surveys` alone.

## Ask what you would have to prove, not what sounds safest

One application legitimately runs a `:plain` satisfaction survey beside a
`:signed` consent. Declaring everything at the top of the ladder is not caution;
it is a timestamp authority's invoice attached to a question about car parking.
Declaring everything at the bottom is the opposite mistake, and it is the one
that is discovered late.

Five levels, and the library will tell you what each costs:

```elixir
alias EhSurveys.{Assurance, Config, Definition, FieldType, Grant, Ink, Question, Runner, Submission}

[:plain, :sealed, :signed, :timestamped, :qualified] = Assurance.levels()

%{external_service: :none, cost_per_document: :zero, config_keys: []} =
  Assurance.cost_profile(:sealed)

%{
  external_service: :timestamp_authority,
  cost_per_document: :non_zero,
  config_keys: [:timestamp_client]
} = Assurance.cost_profile(:timestamped)

:signed = Assurance.highest_free()
true = Assurance.satisfies?(:timestamped, :sealed)
false = Assurance.satisfies?(:sealed, :signed)
```

The first three are entirely free and entirely in the core: nothing about
signing is an optional package. Only the top two cost money, and neither is in
the core.

## What each one adds

**`:plain`** — the answer is stored. No canonical bytes, no digest. Use it when
the worst case of the record being wrong is an inaccurate report.

**`:sealed`** — canonical bytes, a tagged digest, append-only rows and immutable
versions. This is the first level at which you can hand somebody the bytes and
have them check, six years later, that nothing has changed. It costs nothing.
If you are hesitating between this and `:plain`, take this one.

**`:signed`** — everything sealed has, plus a captured signature with a
`signer_role` and an `identity_method`. It proves a declaration of intent,
attributable through **your** identity process.

**`:timestamped`** — an RFC 3161 token over the digest, with an archived
certificate chain. It proves the content existed no later than a stated moment.
It needs a timestamp authority and it costs money per document.

**`:qualified`** — a qualified electronic signature, for written form under
eIDAS. A documented seam in this version, not an implementation.

## What a level does **not** prove

`README.md` has the short form and `docs/design.md` §1.1 the full one, and this
section deliberately restates neither. What follows is the part you have to act
on.

**Nothing below `:timestamped` says anything about *when*.** A `:sealed`
record's `submitted_at` is a field your own server wrote, and a digest over it
proves only that the field has not changed since. If the dispute you are
preparing for is "this was signed after the fact", nothing free answers it.

**No level proves who held the pen.** The signature is geometry; the library
records no pressure, no timing and no velocity, and none of those would identify
a person anyway. Attribution comes from your identity process, and
`identity_method` is where you write down which one — required at every level,
with no default, because a library cannot supply a process but can refuse to let
the field be forgotten.

**`:timestamped` does not say the authority was in good standing.** It says the
content existed no later than the stated moment. Whether the authority's
certificate had been revoked by then is a fact nothing here archives, and
`docs/adr/0031` says why and what to do instead.

**A perfect digest over a fabricated record is a perfect proof of a
fabrication.** The ladder secures the content against later change. It says
nothing about whether the content was true when it was recorded.

A legal document that needs to say any of this to a reader should point at this
section rather than restate it. Four copies of a claim about what a proof covers
is three opportunities for them to disagree.

## The two questions that get conflated

`assurance` is what this library **provides**. `signature_required` is what the
rule governing your document **demands**. They are different fields because they
are different questions, and publication checks the one relation between them.

```elixir
questions = [
  %Question{
    key: "understood",
    label: "Have you read the information sheet?",
    gate: :blocking,
    type: %FieldType.Boolean{}
  },
  %Question{
    key: "agree",
    label: "Do you consent?",
    gate: :blocking,
    type: %FieldType.Consent{}
  }
]

edges = %{
  "understood" => [%{target: {:node, "agree"}}],
  "agree" => [%{target: {:terminal, "done"}}]
}

form = fn level, rule, extra_questions, extra_edges ->
  {:ok, draft} =
    Definition.new(
      slug: "consent_form",
      kind: :consent,
      assurance: level,
      signature_required: rule
    )

  %{
    draft
    | questions: questions ++ extra_questions,
      entry: "understood",
      edges: Map.merge(edges, extra_edges)
  }
end

{:error, errors} = Definition.publish(form.(:sealed, :wet_ink, [], %{}))

[{message, opts}] = for {:signature_required, error} <- errors, do: error
true = message =~ "physical requirement that no assurance level satisfies"
:wet_ink = opts[:rule]
```

A document demanding wet ink cannot be honoured at **any** level, because that
requirement is physical. Better to be told at authoring time than at the desk.

Note the shape of that read. `publish/2` reports **every** problem at once,
keyed the way a changeset keys them, because an author fixing a form wants all
of one kind rather than the first — and two errors can share a key. So filter by
key (`for {:signature_required, error} <- errors`) rather than reaching for
`Keyword.get/2`, which answers with the first and hides the rest.

## `:signed` checks its own promise

`:signed` promises a captured signature, and only a `:blocking` node is one a
route cannot pass unanswered. So a `:signed` definition that declares no
blocking `signature` question is refused — the level's promise checked where it
can still be fixed.

```elixir
{:error, errors} = Definition.publish(form.(:signed, :handwritten, [], %{}))

[{message, opts}] = for {:assurance, error} <- errors, do: error
true = message =~ "promises a captured signature"
:signed = opts[:level]
"signature" = opts[:type]
```

Declare one and it publishes:

```elixir
signature = [
  %Question{
    key: "signature",
    label: "Please sign here.",
    gate: :blocking,
    type: %FieldType.Signature{}
  }
]

signature_edges = %{
  "agree" => [%{target: {:node, "signature"}}],
  "signature" => [%{target: {:terminal, "done"}}]
}

{:ok, signed, _warnings} =
  Definition.publish(form.(:signed, :handwritten, signature, signature_edges))

:signed = signed.assurance
```

Filling it needs two things at once, and they arrive from different places:
`subject_ref` on the **grant**, because attribution is supplied once when the
fill opens, and `signer_role` at **completion**, because it is the capacity the
person acted in and that is not known until they have signed.

```elixir
{:ok, grant} = Grant.new(identity_method: "staff_witnessed", subject_ref: "person_41")

{:ok, _descriptor, state} = Runner.start(signed, grant, channel: "desk", ttl: {:hours, 1})
{:ok, _descriptor, state} = Runner.answer(state, "understood", true)
{:ok, _descriptor, state} = Runner.answer(state, "agree", true)

# Geometry, and only geometry: strokes of `[x, y]` points with both
# coordinates normalised to 0..1, plus the surface they were drawn on so the
# aspect ratio can be reproduced. No pressure, no timing, no velocity.
{:ok, ink} = Ink.new(%{strokes: [[[0.1, 0.4], [0.6, 0.7]]], w: 640, h: 200})
{:ok, _descriptor, state} = Runner.sign(state, "signature", ink)

{:error, errors} = Runner.complete(state, id: "record_no_role")
true = Keyword.has_key?(errors, :signer_role)

{:ok, record} = Runner.complete(state, id: "record_1", signer_role: "subject")
"subject" = record.signer_role
"person_41" = Submission.context(record).subject_ref
```

## A form can demand a subject, or refuse one

The level decides this for you from `:signed` upwards: a signature whose
signatory cannot be named is not a documentary-form signature, so an anonymous
grant is refused there. Below that, both answers are legal and the form says
which it wants — `subject_required`, beside `signature_required` and meaning
the same kind of thing.

```elixir
{:ok, whistleblowing, _warnings} =
  Definition.publish(%{form.(:sealed, :none, [], %{}) | subject_required: :forbidden})

{:ok, named} = Grant.new(identity_method: "oauth", subject_ref: "person_41")
{:error, errors} = Grant.check(named, whistleblowing)
true = Keyword.has_key?(errors, :subject_ref)

{:ok, nobody} = Grant.new(identity_method: "public")
:ok = Grant.check(nobody, whistleblowing)
```

Demanding anonymity at `:signed` or above contradicts the level, so publication
refuses it while you can still choose which half to change:

```elixir
{:error, errors} =
  Definition.publish(%{form.(:signed, :handwritten, signature, signature_edges)
                       | subject_required: :forbidden})

true = Keyword.has_key?(errors, :subject_required)
```

The check is **presence**. The library sees whether a `subject_ref` is there
and nothing about whether it names anybody, so `subject_ref: "anonymous"`
satisfies `:required`. It is a demand recorded in the definition — inside its
checksum, so two hosts cannot read one published version two ways — and not a
security control. ADR 0040 says why that is still worth having.

## A missing configuration is caught at authoring, not at the desk

`:timestamped` needs a timestamp client, and the time to find out that nobody
configured one is while a form is being authored — not while a respondent waits.

```elixir
{:error, errors} =
  Definition.publish(form.(:timestamped, :handwritten, signature, signature_edges),
    config: Config.resolve([])
  )

[{message, opts}] = for {:assurance, error} <- errors, do: error
true = message =~ "configure it or drop to"
:timestamp_client = opts[:key]
:signed = opts[:drop_to]
```

The refusal names the key to set **or** the level to drop to, because those are
the only two things a person reading it can do. It also checks the configured
module against the contract rather than only against `nil`: a module that
implements nothing is the same discovery one step later.

## Moving between levels

**Raising** is allowed on a new definition version. Existing records keep the
level they were made at — `Assurance.below_current/2` lists which ones are
behind — because a record's level is a fact about how it was made.

**Lowering** is allowed and warns at publish. It is a legitimate thing to do and
it is also the kind of thing somebody should be told they did.

**Raising a record** is impossible. Not unimplemented: impossible. A `:plain`
record has no canonical bytes because none were ever produced, and re-encoding
today's rows would digest today's projection rather than what the respondent
saw. `guides/getting-started.md` has the runnable version of that.

So the level you can change cheaply is the one on the *next* version of the
form. The one you are stuck with is the one on the records you already have.

## If you are still unsure

Take `:sealed`. It costs nothing, it needs nothing configured, it is in the core,
and it is the difference between "our database says so" and "here are the bytes,
check them yourself". Move up when you can name the dispute you are preparing
for.
