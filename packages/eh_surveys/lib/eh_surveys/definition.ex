defmodule EhSurveys.Definition do
  @moduledoc """
  A survey definition: a draft you may edit, or a published version you may not.

  A definition is identified by `slug` and `version`. Publishing freezes a
  version forever, because a completed fill is pinned to the version it was
  made against and a historical answer must never change meaning. There is
  therefore no function that edits a published definition. Changing one means
  producing a new draft from it — `draft_from/1` — and publishing that as the
  next version.

  ## The lifecycle

      new/1 ──▶ draft ──publish/2──▶ published ──draft_from/1──▶ draft
                                          │
                                          ├──restore/2───▶ draft (same slug, next version)
                                          └──duplicate/2─▶ draft (new slug, version 1)

  `restore/2` brings an old version back as the next version rather than
  reviving it in place: the old version stays exactly as it was answered.
  `duplicate/2` starts a new document from an existing one, and takes a new
  slug because a slug is an identity, not a name.

  ## What must be decided rather than defaulted

  `@enforce_keys` covers `:slug`, `:kind`, `:assurance` and
  `:signature_required`. Each is a decision with no defensible default, so the
  struct refuses to be built without one — a construction guarantee instead of
  a validation rule that runs later, or does not.

  `:validity` and `:retention` do default, to `nil`, and `nil` has a defined
  meaning in both cases: no validity period, and no statutory retention. Those
  are the common cases and they are not silent. `:subject_required` defaults
  for the same reason: `:either` is a real answer rather than a missing one —
  the author did not constrain the respondent's identity and the host decides
  per fill — and it is what every definition written before the member existed
  meant.

  ## Assurance and the legal gate are two questions

  `assurance` is what this library **provides** (`EhSurveys.Assurance`).
  `signature_required` is what the document's governing rule **demands**. They
  are orthogonal, and publishing checks the one relation between them: a
  document that demands a signature cannot be honoured below `:signed`, and a
  document that demands wet ink cannot be honoured at any level, because that
  requirement is physical.

  Publishing also checks what the **level itself** promises. `:signed` and
  above promise a captured signature, so the definition must declare a
  `signature` question that a route cannot pass unanswered — one whose gate is
  `:blocking` (`EhSurveys.Gate`, `flow-v1` §6.2.3). An `:optional` signature at
  `:signed` is a promise the respondent may decline to keep, and this is the
  last moment the author can still fix it.

  It does **not** follow that every `:signed` record carries a signature. A
  form whose blocking consent routes a declination to a terminal never reaches
  the signature, and that record — asked, and said no — is the one a dispute
  turns on. The graph expresses it; `EhSurveys.Submission` does not refuse it.

  A form at `:plain` that holds a `consent` or a `signature` question is
  **warned** about rather than refused, because nobody declared what the form
  is for and this library is not the arbiter of which forms are evidential.

  ## What the form demands about who answered

  `subject_required` is the third question of the same kind. `assurance` is
  what this library provides, `signature_required` is what the governing rule
  demands about a signature, and `subject_required` is what it demands about
  the respondent's identity: `:required`, `:forbidden`, or `:either`, which is
  the default and means the author did not say.

  **It is a recorded demand and not a security control**, and the difference
  matters because the second is a guarantee nobody can honour here. This
  library owns no identity: it can see whether a `subject_ref` is present and
  it can see nothing whatever about whether that string names a person, so
  `subject_ref: "anonymous"` satisfies `:required` and a host determined to
  defeat the declaration will defeat it. What the member buys is the same thing
  `signature_required` buys — a demand for wet ink cannot be enforced either.
  The demand travels with the published version, sits inside its checksum, and
  two hosts running one version cannot quietly disagree about what it asks for.
  A demand nobody wrote down is a demand that gets forgotten.

  It governs `subject_ref` and nothing else. `operator_ref` and `device_ref`
  are not the respondent — the staff member who unlocked a kiosk is not the
  person answering — and `identity_method` stays required at every level,
  because a form that admits anonymous respondents still records how it
  admitted them.

  Publication refuses the one combination that contradicts itself: `:forbidden`
  at `:signed` or above, where the level already demands a signatory the
  library can name. The two fill-time rules are `EhSurveys.Grant.check/2`'s,
  where the level's own refusal already lives.

  ## Content and publication

  `questions` holds Question structs, `entry` names the first question, and
  `edges` maps question keys to ordered lists of edge attributes. Draft content
  may be incomplete; `Flow.Analysis.run/1` validates the whole definition at
  publication. Every question must have edges and every edge source must have
  a question. No outcome belongs in a definition: statement outcomes are
  checked when a fill traverses it.

  `sections` holds `EhSurveys.Section` structs in an ordered list, and a
  question's `section` is the ordinal of the one it shares a page with. The
  ordinal is the section's identity — there is no key — and the order questions
  are asked in stays the graph's (`flow-v1` §10.3). What a section may group is
  checked at publication with everything else: its members must form one
  unguarded linear chain, because a page is only well defined where no edge
  inside it decides whether the next question is reached.

  Everything here is pure: storage and cache ownership belong to the host
  integration. See `Flow.Analysis` for the limits of publish-time analysis.
  """

  alias EhSurveys.Assurance
  alias EhSurveys.Config
  alias EhSurveys.FieldType
  alias EhSurveys.Key
  alias EhSurveys.Question
  alias EhSurveys.Section

  @enforce_keys [:slug, :kind, :assurance, :signature_required]

  defstruct [
    :slug,
    :kind,
    :assurance,
    :signature_required,
    :published_at,
    :published_by,
    :checksum,
    version: 1,
    status: :draft,
    validity: nil,
    retention: nil,
    subject_required: :either,
    questions: [],
    entry: nil,
    edges: %{},
    sections: []
  ]

  @signature_rules [:none, :electronic, :handwritten, :wet_ink]

  @subject_rules [:required, :forbidden, :either]

  # The two field types that make a form one which asks somebody to agree or to
  # sign. This is a structural signal, deliberately, and never `kind`: `kind` is
  # a host classification this library does not interpret, and a rule keyed on
  # it would miss every host that names the same thing differently.
  @asking [FieldType.Consent, FieldType.Signature]

  @checksum_serialisation "d4"

  @checksum_algorithm "sha256"

  @type status :: :draft | :published

  @typedoc """
  What the document's governing rule demands. Not what the library provides.

    * `:none` — no signature is required.
    * `:electronic` — any electronic signature satisfies the rule, including a
      recorded consent.
    * `:handwritten` — drawn geometry is required; a tablet capture satisfies it.
    * `:wet_ink` — a physical signature on paper. No assurance level satisfies
      this, and publishing refuses it rather than implying otherwise.
  """
  @type signature_rule :: :none | :electronic | :handwritten | :wet_ink

  @typedoc """
  What the form demands about the respondent's identity. Not a claim about who
  a `subject_ref` names, which this library cannot see.

    * `:required` — a fill must carry a `subject_ref`.
    * `:forbidden` — a fill must not. The form promised anonymity.
    * `:either` — the author did not say, and the host decides per fill. The
      default, and what every definition written before this member meant.

  """
  @type subject_rule :: :required | :forbidden | :either

  @typedoc "How long a completed fill stays valid. `nil` means indefinitely."
  @type validity :: nil | {:days, pos_integer()}

  @typedoc """
  A retention obligation that outranks an erasure request. `nil` means none.
  """
  @type retention :: nil | {:statutory, pos_integer()}

  @typedoc """
  An error in the shape a changeset uses: a field, a message, and the values
  the message interpolates. The message is never pre-formatted, so a host
  translates it in the host's own domain.
  """
  @type error :: {atom(), {String.t(), keyword()}}

  @type t :: %__MODULE__{
          slug: String.t(),
          kind: atom(),
          assurance: Assurance.level(),
          signature_required: signature_rule(),
          published_at: DateTime.t() | nil,
          published_by: String.t() | nil,
          checksum: String.t() | nil,
          version: pos_integer(),
          status: status(),
          validity: validity(),
          retention: retention(),
          subject_required: subject_rule(),
          questions: [EhSurveys.Question.t()],
          entry: String.t() | nil,
          edges: map(),
          sections: [Section.t()]
        }

  @doc """
  Every signature rule a definition may declare.

  ## Examples

      iex> EhSurveys.Definition.signature_rules()
      [:none, :electronic, :handwritten, :wet_ink]

  """
  @spec signature_rules() :: [signature_rule()]
  def signature_rules, do: @signature_rules

  @doc """
  Every subject rule a definition may declare.

  ## Examples

      iex> EhSurveys.Definition.subject_rules()
      [:required, :forbidden, :either]

  """
  @spec subject_rules() :: [subject_rule()]
  def subject_rules, do: @subject_rules

  @doc """
  Builds a draft.

  Raises `ArgumentError` when an enforced key is missing, and returns errors
  for values it cannot accept. Publication fields cannot be supplied: a
  definition becomes published by being published.

  ## Examples

      iex> {:ok, definition} = EhSurveys.Definition.new(
      ...>   slug: "intake",
      ...>   kind: :consent,
      ...>   assurance: :signed,
      ...>   signature_required: :handwritten
      ...> )
      iex> {definition.status, definition.version, definition.checksum}
      {:draft, 1, nil}

      iex> EhSurveys.Definition.new(
      ...>   slug: "Intake Form",
      ...>   kind: :consent,
      ...>   assurance: :plain,
      ...>   signature_required: :none
      ...> )
      {:error, [slug: {"must match %{pattern}", [pattern: "^[a-z][a-z0-9_]{0,63}$"]}]}

  """
  @spec new(keyword() | map()) :: {:ok, t()} | {:error, [error()]}
  def new(attrs) do
    definition = struct!(__MODULE__, attrs)

    case validate(definition) ++ validate_unpublished(definition) do
      [] -> {:ok, definition}
      errors -> {:error, errors}
    end
  end

  @doc """
  Whether this definition is a frozen published version.

  ## Examples

      iex> {:ok, draft} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> EhSurveys.Definition.published?(draft)
      false

  """
  @spec published?(t()) :: boolean()
  def published?(%__MODULE__{status: status}), do: status == :published

  @doc """
  Whether this definition is an editable draft.

  ## Examples

      iex> {:ok, draft} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> EhSurveys.Definition.draft?(draft)
      true

  """
  @spec draft?(t()) :: boolean()
  def draft?(%__MODULE__{} = definition), do: not published?(definition)

  @doc """
  Publishes a draft, freezing it.

  Returns `{:ok, published, warnings}`. Warnings are in the same shape as
  errors and never block: lowering the assurance level below the previous
  version's is legitimate, and also the kind of thing somebody should be told
  they did.

  The checks that refuse:

    * the definition is a draft, and its values are acceptable
    * the level's external service is configured — `:timestamped` with no
      timestamp client is refused **here**, naming the key to set and the
      level to drop to. Discovering that while a respondent waits at a desk
      is the wrong time, so it is never deferred to completion
    * the legal gate is satisfiable at the declared level
    * the level itself is satisfiable by the form — `:signed` and above need a
      `signature` question whose gate is `:blocking`, because that is the only
      gate a route cannot pass unanswered
    * the previous version, when given, agrees on slug and precedes this one

  The warnings, which never block:

    * the level is lower than the previous version's
    * the form asks somebody to consent or to sign and is stored at `:plain`,
      which proves nothing about what it holds and cannot be raised afterwards

  ## Options

    * `:config` — an `EhSurveys.Config` struct. Defaults to
      `EhSurveys.Config.resolve/1`, which is the one place the application
      environment is read.
    * `:previous` — the previously published version of this slug, or `nil`.
      Persistence lands in `M17`; until then the caller supplies it.
    * `:published_at` — defaults to now, in UTC.
    * `:published_by` — an opaque host reference for whoever published it.

  ## Examples

      iex> {:ok, draft} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :sealed, signature_required: :none)
      iex> question = %EhSurveys.Question{key: "a", label: "A", gate: :optional, type: %EhSurveys.FieldType.Boolean{}}
      iex> draft = %{draft | questions: [question], entry: "a", edges: %{"a" => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, published, []} = EhSurveys.Definition.publish(draft)
      iex> {published.status, String.starts_with?(published.checksum, "d4-sha256:")}
      {:published, true}

      iex> {:ok, draft} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :consent, assurance: :timestamped,
      ...>   signature_required: :handwritten)
      iex> question = %EhSurveys.Question{key: "a", label: "Sign here", gate: :blocking, type: %EhSurveys.FieldType.Signature{}}
      iex> draft = %{draft | questions: [question], entry: "a", edges: %{"a" => [%{target: {:terminal, "done"}}]}}
      iex> EhSurveys.Definition.publish(draft)
      {:error,
       [
         assurance: {"level %{level} needs %{key} configured; configure it or drop to %{drop_to}",
          [level: :timestamped, key: :timestamp_client, drop_to: :signed]}
       ]}

  """
  @spec publish(t(), keyword()) :: {:ok, t(), [error()]} | {:error, [error()]}
  def publish(definition, opts \\ [])

  def publish(%__MODULE__{} = definition, opts) do
    previous = Keyword.get(opts, :previous)

    with {:ok, config} <- take_config(opts) do
      analysis = EhSurveys.Flow.Analysis.run(definition)

      errors =
        analysis.errors ++
          validate_publishable(definition) ++
          validate(definition) ++
          validate_options(opts) ++
          validate_level_produced(definition) ++
          validate_configured(definition, config) ++
          validate_gate_satisfiable(definition) ++
          validate_level_satisfiable(definition) ++
          validate_subject_declarable(definition) ++
          validate_previous(definition, previous)

      case errors do
        [] -> {:ok, freeze(definition, opts), warnings(definition, previous) ++ analysis.warnings}
        errors -> {:error, errors}
      end
    end
  end

  @doc """
  A new editable draft of a published version, as the next version.

  The published version is untouched: it is returned to nobody and modified
  nowhere. Elixir makes that true by construction, and the suite asserts it
  anyway, because the property is the point of the module.

  ## Examples

      iex> {:ok, draft} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> question = %EhSurveys.Question{key: "a", label: "A", gate: :optional, type: %EhSurveys.FieldType.Boolean{}}
      iex> draft = %{draft | questions: [question], entry: "a", edges: %{"a" => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, published, []} = EhSurveys.Definition.publish(draft)
      iex> {:ok, next} = EhSurveys.Definition.draft_from(published)
      iex> {next.slug, next.version, next.status, published.version}
      {"intake", 2, :draft, 1}

  """
  @spec draft_from(t()) :: {:ok, t()} | {:error, [error()]}
  def draft_from(%__MODULE__{} = definition) do
    if published?(definition) do
      {:ok, unpublish(definition, definition.slug, definition.version + 1)}
    else
      {:error, [status: {"is already a draft", []}]}
    end
  end

  @doc """
  Brings a superseded version back as a draft for the next version.

  The slug is kept — it is the same document — and the version is one past the
  version currently published, which the caller supplies because this module
  reads no database. The old version stays exactly as it was answered, which
  is why restoring is a new version rather than a revival in place.

  ## Examples

      iex> {:ok, draft} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> question = %EhSurveys.Question{key: "a", label: "A", gate: :optional, type: %EhSurveys.FieldType.Boolean{}}
      iex> draft = %{draft | questions: [question], entry: "a", edges: %{"a" => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, v1, []} = EhSurveys.Definition.publish(draft)
      iex> {:ok, restored} = EhSurveys.Definition.restore(v1, 4)
      iex> {restored.slug, restored.version, restored.status}
      {"intake", 5, :draft}

  """
  @spec restore(t(), pos_integer()) :: {:ok, t()} | {:error, [error()]}
  def restore(%__MODULE__{} = definition, current_version) do
    errors =
      cond do
        not published?(definition) ->
          [status: {"only a published version can be restored", []}]

        not (is_integer(current_version) and current_version > 0) ->
          [current_version: {"must be a positive integer", []}]

        current_version < definition.version ->
          [
            current_version:
              {"is behind version %{version}, which is being restored",
               [version: definition.version]}
          ]

        true ->
          []
      end

    case errors do
      [] -> {:ok, unpublish(definition, definition.slug, current_version + 1)}
      errors -> {:error, errors}
    end
  end

  @doc """
  A new document under a new slug, as a draft at version 1.

  A copy under the same slug would be a new version of the same document, not
  a new document, so the slug must differ. Whether the source was a draft or a
  published version makes no difference to the copy.

  ## Examples

      iex> {:ok, draft} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> {:ok, copy} = EhSurveys.Definition.duplicate(draft, "intake_paediatric")
      iex> {copy.slug, copy.version, copy.status}
      {"intake_paediatric", 1, :draft}

      iex> {:ok, draft} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> EhSurveys.Definition.duplicate(draft, "intake")
      {:error, [slug: {"is the source's own slug; a new version is draft_from/1", []}]}

  """
  @spec duplicate(t(), String.t()) :: {:ok, t()} | {:error, [error()]}
  def duplicate(%__MODULE__{} = definition, new_slug) do
    errors =
      cond do
        not Key.valid?(new_slug) -> [slug: identifier_error()]
        new_slug == definition.slug -> [slug: duplicate_slug_error()]
        true -> []
      end

    case errors do
      [] -> {:ok, unpublish(definition, new_slug, 1)}
      errors -> {:error, errors}
    end
  end

  @doc """
  The checksum of a definition: a tagged digest over a canonical serialisation
  of its declared members.

  **It is not load-bearing.** Nothing verifies a submission with it. A
  submission carries its own question text (`spec/canon-v1.md` §6.5.1), so a
  record is verifiable without the definition it was made against, and a
  checksum that disagreed with a stored record would say nothing about that
  record's integrity. What it is for is narrower and honest: detecting that two
  definition rows claiming to be the same version are not.

  It is **not** the `canon-v1` encoding. That encoding is for payloads, is
  frozen, and implemented in `M11`; this serialisation is internal, which is why
  the checksum names it: `d4-sha256:<hex>`. M14 changed the tag when content
  joined the serialisation, M36 changed it again when sections did, and M42
  again for `subject_required`. Old d1, d2 and d3 checksums remain identified
  by their own tags, which is what makes the scheme additive: a version
  published last year still says what it was hashed with, and still verifies
  under it.

  Covered: `slug`, `version`, `kind`, `assurance`, `signature_required`,
  `subject_required`, `validity`, `retention`, `questions` (including field
  configuration and each one's section), `entry`, ordered `edges` and ordered
  `sections`. Encoding is
  deterministic Erlang external term format, internal to this library; it is
  not a cross-language canon. Not covered: `status`, `published_at`,
  `published_by`, and the checksum itself — publication circumstances are not
  the definition.

  ## Examples

      iex> {:ok, a} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> {:ok, b} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :sealed, signature_required: :none)
      iex> EhSurveys.Definition.checksum(a) == EhSurveys.Definition.checksum(a)
      true
      iex> EhSurveys.Definition.checksum(a) == EhSurveys.Definition.checksum(b)
      false

  """
  @spec checksum(t()) :: String.t()
  def checksum(%__MODULE__{} = definition) do
    digest =
      definition
      |> serialise()
      |> then(&:crypto.hash(:sha256, &1))
      |> Base.encode16(case: :lower)

    "#{@checksum_serialisation}-#{@checksum_algorithm}:#{digest}"
  end

  # Internal tagged ETF encoding. This is not the frozen submission canon.
  # Deterministic map order and an explicit member list exclude publication
  # circumstances and include every question configuration and edge ordinal.
  defp serialise(definition) do
    members =
      Map.take(definition, [
        :slug,
        :version,
        :kind,
        :assurance,
        :signature_required,
        :subject_required,
        :validity,
        :retention,
        :questions,
        :entry,
        :edges,
        :sections
      ])

    [@checksum_serialisation, "\n", :erlang.term_to_binary(members, [:deterministic])]
  end

  defp freeze(%__MODULE__{} = definition, opts) do
    published = %{
      definition
      | status: :published,
        published_at: Keyword.get_lazy(opts, :published_at, fn -> DateTime.utc_now() end),
        published_by: Keyword.get(opts, :published_by)
    }

    %{published | checksum: checksum(published)}
  end

  defp unpublish(%__MODULE__{} = definition, slug, version) do
    %{
      definition
      | slug: slug,
        version: version,
        status: :draft,
        published_at: nil,
        published_by: nil,
        checksum: nil
    }
  end

  # Two producers, and the second is the reason this function is reached at all
  # on a first publication: `lowered/2` has nothing to compare against there,
  # and `unproven/1` needs no predecessor to have something to say.
  defp warnings(%__MODULE__{} = definition, previous) do
    lowered(definition, previous) ++ unproven(definition)
  end

  defp lowered(%__MODULE__{}, nil), do: []

  defp lowered(%__MODULE__{} = definition, %__MODULE__{} = previous) do
    if Assurance.compare(definition.assurance, previous.assurance) == :lt do
      [
        assurance:
          {"%{level} is lower than version %{version}, which is %{previous}",
           [level: definition.assurance, version: previous.version, previous: previous.assurance]}
      ]
    else
      []
    end
  end

  # The unstated case. `validate_gate_satisfiable/1` refuses the requirement an
  # author declared; here nobody declared one, and the library must not decide
  # on their behalf — it cannot know what a form is for, and a satisfaction
  # survey asking for consent to be contacted is a real and correct `:plain`
  # form. So it warns, and it says only what it can see.
  #
  # `:plain` is the whole of the level condition, not "below `:signed`".
  # `docs/design.md` §1 has `:plain` proving that an answer is stored and
  # `:sealed` proving the content has not changed, so a `:sealed` consent form
  # is a good consent record and warning about it would amount to saying that a
  # consent needs a signature — a legal claim, and not this library's.
  #
  # `retention` is deliberately not in the predicate. It decides whether the
  # record is kept; the level decides whether it means anything, and the
  # message names the level. A `:plain` record with a statutory retention is
  # refused erasure with a date and is still mutable and undigested.
  defp unproven(%__MODULE__{assurance: assurance} = definition) do
    with true <- Assurance.level?(assurance),
         false <- Assurance.satisfies?(assurance, :sealed),
         [_first | _rest] = keys <- asking_keys(definition) do
      [assurance: unproven_message(assurance, keys, definition.retention)]
    else
      _otherwise -> []
    end
  end

  # Two messages, because one of the three consequences is not always true.
  # Mutability and the impossibility of sealing later hold at `:plain`
  # whatever else the definition says; erasability does not, since
  # `EhSurveys.Erasure` refuses a record a statutory retention still covers and
  # refuses it with a date. Saying "can be erased" over a declared retention
  # would be the warning contradicting the module that answers the question.
  #
  # The predicate is still the level alone: which of these is said changes,
  # whether anything is said does not.
  defp unproven_message(level, keys, nil) do
    {"%{level} stores an answer and proves nothing about it, and %{keys} ask somebody " <>
       "to consent or to sign; a record made at %{level} can be changed and erased, " <>
       "and cannot be raised to %{seals} afterwards", [level: level, keys: keys, seals: :sealed]}
  end

  defp unproven_message(level, keys, _retention) do
    {"%{level} stores an answer and proves nothing about it, and %{keys} ask somebody " <>
       "to consent or to sign; a record made at %{level} can be changed, and cannot be " <>
       "raised to %{seals} afterwards", [level: level, keys: keys, seals: :sealed]}
  end

  # Matched on the field-type struct rather than dispatched through the
  # protocol, and written as a comprehension so that anything in `questions`
  # which is not a question is passed over: this runs beside `Flow.Analysis`
  # rather than after it, so the content it reads may still be malformed.
  defp asking_keys(%__MODULE__{questions: questions}) do
    for %Question{key: key, type: %module{}} <- List.wrap(questions),
        module in @asking,
        do: key
  end

  defp validate(%__MODULE__{} = definition) do
    Enum.concat([
      validate_slug(definition),
      validate_version(definition),
      validate_kind(definition),
      validate_assurance(definition),
      validate_signature_required(definition),
      validate_subject_required(definition),
      validate_validity(definition),
      validate_retention(definition),
      validate_sections(definition)
    ])
  end

  defp validate_slug(%__MODULE__{slug: slug}) do
    if Key.valid?(slug), do: [], else: [slug: identifier_error()]
  end

  defp validate_version(%__MODULE__{version: version}) do
    if is_integer(version) and version > 0 do
      []
    else
      [version: {"must be a positive integer", []}]
    end
  end

  # `kind` is a host-chosen classification and this library never interprets it.
  # It is constrained to an identifier for two reasons that are not semantics:
  # it is a queryable column, and it is inside the checksum serialisation.
  defp validate_kind(%__MODULE__{kind: kind}) do
    if is_atom(kind) and not is_nil(kind) and Key.valid?(Atom.to_string(kind)) do
      []
    else
      [kind: {"must be an atom matching %{pattern}", [pattern: Key.pattern()]}]
    end
  end

  defp validate_assurance(%__MODULE__{assurance: assurance}) do
    if Assurance.level?(assurance) do
      []
    else
      [assurance: {"must be one of %{levels}", [levels: Assurance.levels()]}]
    end
  end

  defp validate_signature_required(%__MODULE__{signature_required: rule}) do
    if rule in @signature_rules do
      []
    else
      [signature_required: {"must be one of %{rules}", [rules: @signature_rules]}]
    end
  end

  defp validate_subject_required(%__MODULE__{subject_required: rule}) do
    if rule in @subject_rules do
      []
    else
      [subject_required: {"must be one of %{rules}", [rules: @subject_rules]}]
    end
  end

  defp validate_validity(%__MODULE__{validity: nil}), do: []

  defp validate_validity(%__MODULE__{validity: {:days, days}}) when is_integer(days) and days > 0,
    do: []

  defp validate_validity(%__MODULE__{}) do
    [validity: {"must be nil or %{shape}", [shape: "{:days, positive integer}"]}]
  end

  defp validate_retention(%__MODULE__{retention: nil}), do: []

  defp validate_retention(%__MODULE__{retention: {:statutory, years}})
       when is_integer(years) and years > 0,
       do: []

  defp validate_retention(%__MODULE__{}) do
    [retention: {"must be nil or %{shape}", [shape: "{:statutory, positive integer}"]}]
  end

  # The shape of the sections themselves. Whether a question's ordinal names
  # one of them, and whether the questions it groups can share a page at all,
  # are structural questions about the whole definition and belong to
  # `Flow.Analysis` with the rest of them.
  defp validate_sections(%__MODULE__{sections: sections}) when is_list(sections) do
    Enum.flat_map(Enum.with_index(sections), fn {section, position} ->
      for {field, {message, opts}} <- Section.validate(section) do
        {field, {message, opts ++ [section: position]}}
      end
    end)
  end

  defp validate_sections(%__MODULE__{}) do
    [sections: {"must be an ordered list of %{struct}", [struct: Section]}]
  end

  defp validate_unpublished(%__MODULE__{} = definition) do
    published = [
      status: definition.status != :draft,
      published_at: not is_nil(definition.published_at),
      published_by: not is_nil(definition.published_by),
      checksum: not is_nil(definition.checksum)
    ]

    for {field, true} <- published do
      {field, {"is set by publish/2 and cannot be supplied", []}}
    end
  end

  defp validate_publishable(%__MODULE__{} = definition) do
    if published?(definition) do
      [
        status:
          {"version %{version} is already published; edit it with draft_from/1",
           [version: definition.version]}
      ]
    else
      []
    end
  end

  # Two refusals rather than one, because "you have not configured this" and
  # "what you configured is not that" send a reader to different files. The
  # second exists because `Config.configured?/2` asks only whether a key is
  # non-`nil`, so until `M30` named `EhSurveys.Timestamp.Client` a definition at
  # `:timestamped` published against `timestamp_client: 42` — and then found out
  # at the moment a record was owed a token, which is the discovery this gate
  # exists to move earlier.
  defp validate_configured(%__MODULE__{assurance: assurance}, %Config{} = config) do
    # A level this library does not produce is refused by
    # `validate_level_produced/1`, and asking for its key as well would put two
    # errors on one definition — one of them telling the author to configure
    # their way out of something configuration does not reach.
    if Assurance.level?(assurance) and Assurance.produced?(assurance) do
      Enum.flat_map(
        Assurance.cost_profile(assurance).config_keys,
        &configured_key(config, assurance, &1)
      )
    else
      []
    end
  end

  defp configured_key(config, assurance, key) do
    cond do
      not Config.configured?(config, key) ->
        [
          {:assurance,
           {"level %{level} needs %{key} configured; configure it or drop to %{drop_to}",
            [level: assurance, key: key, drop_to: Assurance.highest_free()]}}
        ]

      not Config.usable?(config, key) ->
        [{:assurance, contract_error(assurance, key, Map.fetch!(config, key))}]

      true ->
        []
    end
  end

  # The match is an assertion rather than a branch: a key this library names no
  # contract for cannot fail `Config.usable?/2`, so reaching here with `:none`
  # would be a defect in that pair of functions and not a case to handle.
  defp contract_error(assurance, key, given) do
    {:ok, behaviour} = Config.contract(key)

    {"level %{level} needs %{key} to implement %{behaviour}, and %{given} does not",
     [level: assurance, key: key, behaviour: behaviour, given: given]}
  end

  # What the level promises, against what this library **produces** — as opposed
  # to `validate_level_satisfiable/1`, which asks what the *definition*
  # declares. `:qualified` promises a qualified electronic signature and
  # nothing here makes one, so it is refused at publication for `:wet_ink`'s
  # reason below: a promise nothing can keep should fail while somebody is
  # still authoring the form.
  #
  # Refused **whatever is configured**, which is the change `M45` made.
  # `:qualified_signer` names no behaviour, so until now any module at all
  # satisfied it and the definition published — after which every completed
  # fill sealed a record claiming a level nothing delivered. `canon-v1` §6.2
  # puts that claim inside the signed payload, where it is permanent and where
  # the frozen spec means it can never be corrected. `docs/adr/0039`.
  defp validate_level_produced(%__MODULE__{assurance: assurance}) do
    if Assurance.level?(assurance) and not Assurance.produced?(assurance) do
      [
        assurance:
          {"%{level} promises a seal this library does not produce, so no configuration " <>
             "reaches it; publish at %{instead} or lower",
           [level: assurance, instead: :timestamped]}
      ]
    else
      []
    end
  end

  # The one relation between what the rule demands and what the library
  # provides. Wet ink is satisfied by nothing here, and saying so at publish is
  # the only honest answer: the requirement is physical.
  defp validate_gate_satisfiable(%__MODULE__{signature_required: :wet_ink}) do
    [
      signature_required:
        {"%{rule} is a physical requirement that no assurance level satisfies", [rule: :wet_ink]}
    ]
  end

  defp validate_gate_satisfiable(%__MODULE__{signature_required: rule, assurance: assurance})
       when rule in [:electronic, :handwritten] do
    if Assurance.level?(assurance) and Assurance.satisfies?(assurance, :signed) do
      []
    else
      [
        assurance:
          {"%{level} cannot capture a signature; %{rule} needs at least %{needed}",
           [level: assurance, rule: rule, needed: :signed]}
      ]
    end
  end

  defp validate_gate_satisfiable(%__MODULE__{}), do: []

  # What the level promises, as opposed to what the rule demands. `:signed` and
  # above promise a captured signature, and only `:blocking` makes a node one a
  # route cannot pass unanswered (`flow-v1` §6.2.3) — so an `:optional` or
  # `:required` signature is a promise the respondent may decline to keep.
  #
  # Checked here rather than at completion, for the reason `docs/design.md`
  # §1.2 already gives for `:timestamped`: a declaration that cannot work
  # should fail while somebody is authoring the form. And checked about the
  # form rather than the record, because the alternative reading — a `:signed`
  # record must carry ink — would refuse to complete a declined consent that
  # terminated before the signature, which is the record a dispute turns on.
  defp validate_level_satisfiable(%__MODULE__{assurance: assurance, questions: questions}) do
    if Assurance.level?(assurance) and Assurance.satisfies?(assurance, :signed) do
      gates =
        for %Question{gate: gate, type: %FieldType.Signature{}} <- List.wrap(questions), do: gate

      cond do
        gates == [] -> [assurance: no_signature_error(assurance)]
        :blocking in gates -> []
        true -> [assurance: passable_signature_error(assurance, gates)]
      end
    else
      []
    end
  end

  defp no_signature_error(level) do
    {"%{level} promises a captured signature and this definition declares no %{type} question",
     [level: level, type: "signature"]}
  end

  defp passable_signature_error(level, gates) do
    {"%{level} promises a captured signature, and the %{type} questions here have only " <>
       "the gates %{gates}; a route may pass any of them unanswered, so at least one " <>
       "needs %{gate}",
     [level: level, type: "signature", gates: Enum.sort(Enum.uniq(gates)), gate: :blocking]}
  end

  # The one combination that is incoherent rather than merely unenforceable:
  # `:signed` and above already demand a signatory this library can name
  # (`EhSurveys.Grant.check/2`), so a form promising anonymity at one of those
  # levels contradicts itself. Checked here, by ADR 0027's rule, because it is
  # a property of the form and this is the last moment the author can fix it;
  # at fill time it would surface with a respondent already waiting.
  defp validate_subject_declarable(%__MODULE__{subject_required: :forbidden} = definition) do
    level = definition.assurance

    if Assurance.level?(level) and Assurance.satisfies?(level, :signed) do
      [
        subject_required:
          {"is %{rule}, and %{level} needs a signatory this library can name; " <>
             "either publish below %{signed} or drop the demand for anonymity",
           [rule: :forbidden, level: level, signed: :signed]}
      ]
    else
      []
    end
  end

  defp validate_subject_declarable(%__MODULE__{}), do: []

  defp validate_previous(%__MODULE__{}, nil), do: []

  defp validate_previous(%__MODULE__{} = definition, %__MODULE__{} = previous) do
    cond do
      not published?(previous) ->
        # A version nobody could answer is not a predecessor. Left unchecked, a
        # draft could both block a publish on the version rule and silence — or
        # invent — the assurance-lowered warning, against a level that was
        # never in force.
        [previous: {"is a draft; only a published version precedes another", []}]

      previous.slug != definition.slug ->
        [
          previous:
            {"is version %{version} of %{slug}", [version: previous.version, slug: previous.slug]}
        ]

      definition.version <= previous.version ->
        [
          version:
            {"must be past version %{version}, which is published", [version: previous.version]}
        ]

      true ->
        []
    end
  end

  defp validate_previous(%__MODULE__{}, _other) do
    [previous: {"must be an %{struct}, or absent", [struct: __MODULE__]}]
  end

  # The options are the last unvalidated input into the one moment a definition
  # is frozen forever, which makes them the worst place to accept a value
  # nobody checked.
  defp take_config(opts) do
    case Keyword.get(opts, :config) do
      nil -> {:ok, Config.resolve()}
      %Config{} = config -> {:ok, config}
      _other -> {:error, [config: {"must be an %{struct}", [struct: Config]}]}
    end
  end

  defp validate_options(opts) do
    published_at = Keyword.get(opts, :published_at)
    published_by = Keyword.get(opts, :published_by)

    Enum.concat([
      # `has_key?`, not `is_nil`: `Keyword.get_lazy/3` returns the stored value
      # when a key is present with `nil`, so `freeze/2` never reaches its
      # default and would publish a definition with no publication time at all.
      # An absent option means "default to now"; an explicit `nil` is a caller
      # who thinks they have a moment and does not.
      if not Keyword.has_key?(opts, :published_at) or match?(%DateTime{}, published_at) do
        []
      else
        [published_at: {"must be a %{struct}", [struct: DateTime]}]
      end,
      if is_nil(published_by) or (is_binary(published_by) and published_by != "") do
        []
      else
        [published_by: {"must be an opaque reference, or absent", []}]
      end
    ])
  end

  defp identifier_error do
    {"must match %{pattern}", [pattern: Key.pattern()]}
  end

  defp duplicate_slug_error do
    {"is the source's own slug; a new version is draft_from/1", []}
  end
end
