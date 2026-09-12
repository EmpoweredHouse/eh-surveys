defmodule EhSurveys.DefinitionTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Config
  alias EhSurveys.Definition
  alias EhSurveys.FieldType
  alias EhSurveys.Question
  alias EhSurveys.Section

  doctest Definition

  # A client that satisfies the behaviour and is never called: `publish/2`
  # checks that the configured module *is* a client (`EhSurveys.Config.usable?/2`),
  # so an empty module no longer passes the gate — which is the point of it.
  defmodule FakeTimestampClient do
    @moduledoc false
    @behaviour EhSurveys.Timestamp.Client

    @impl EhSurveys.Timestamp.Client
    def request(_der, _opts), do: {:error, :not_this_test}
  end

  @plain EhSurveys.TestDefinition.content() ++
           [slug: "satisfaction", kind: :survey, assurance: :plain, signature_required: :none]
  # `signed_content/0` rather than `content/0`: `:signed` promises a captured
  # signature, so a form with only a boolean is refused above `:sealed`.
  @signed EhSurveys.TestDefinition.signed_content() ++
            [slug: "consent", kind: :consent, assurance: :signed, signature_required: :handwritten]

  # The public surface, listed so that adding a function is a deliberate act.
  # The freezing test below applies every one of these to a published version.
  @public_api [
    checksum: 1,
    draft?: 1,
    draft_from: 1,
    duplicate: 2,
    new: 1,
    publish: 1,
    publish: 2,
    published?: 1,
    restore: 2,
    signature_rules: 0,
    subject_rules: 0
  ]

  describe "construction" do
    test "@enforce_keys covers every field that must be a decision" do
      for key <- [:slug, :kind, :assurance, :signature_required] do
        attrs = Keyword.delete(@signed, key)

        assert_raise ArgumentError, fn -> Definition.new(attrs) end
      end
    end

    test "a level and a signature rule are decisions, not defaults" do
      assert_raise ArgumentError, fn -> struct!(Definition, slug: "intake", kind: :survey) end
    end

    test "the fields that do default say what their default means" do
      {:ok, definition} = Definition.new(@plain)

      assert definition.version == 1
      assert definition.status == :draft
      assert definition.validity == nil
      assert definition.retention == nil
      assert definition.subject_required == :either
    end

    test "subject_required defaults rather than being enforced, unlike the four" do
      # The enforced keys are enforced because none has a defensible default.
      # `:either` is one: it is a real answer — the author did not constrain
      # the respondent's identity — and it is what every definition written
      # before the member existed meant.
      {:ok, definition} = Definition.new(Keyword.delete(@plain, :subject_required))

      assert definition.subject_required == :either
      assert :either in Definition.subject_rules()
    end

    test "subject_required is one of three, and anything else is refused" do
      assert Definition.subject_rules() == [:required, :forbidden, :either]

      for rule <- Definition.subject_rules() do
        assert {:ok, _} = Definition.new(Keyword.put(@plain, :subject_required, rule))
      end

      assert {:error, errors} = Definition.new(Keyword.put(@plain, :subject_required, :maybe))
      assert {"must be one of %{rules}", [rules: rules]} = errors[:subject_required]
      assert rules == [:required, :forbidden, :either]
    end

    test "assurance is a field on the definition, not global configuration" do
      {:ok, plain} = Definition.new(@plain)
      {:ok, signed} = Definition.new(@signed)

      {:ok, published_plain, []} = Definition.publish(plain)
      {:ok, published_signed, []} = Definition.publish(signed)

      assert published_plain.assurance == :plain
      assert published_signed.assurance == :signed
      refute published_plain.checksum == published_signed.checksum
    end

    test "rejects a slug that is not an identifier, per canon-v1 §5.1" do
      for slug <- ["Intake", "intake form", "1intake", "", "_intake", String.duplicate("a", 65)] do
        assert {:error, errors} = Definition.new(Keyword.put(@plain, :slug, slug))
        assert {"must match %{pattern}", _opts} = errors[:slug]
      end

      assert {:ok, _} = Definition.new(Keyword.put(@plain, :slug, String.duplicate("a", 64)))
      assert {:ok, _} = Definition.new(Keyword.put(@plain, :slug, "a_1"))
    end

    test "rejects a kind that is not an identifier atom, and never interprets one" do
      assert {:error, errors} = Definition.new(Keyword.put(@plain, :kind, "consent"))
      assert {"must be an atom matching %{pattern}", _} = errors[:kind]

      assert {:error, errors} = Definition.new(Keyword.put(@plain, :kind, nil))
      assert {"must be an atom matching %{pattern}", _} = errors[:kind]

      assert {:ok, _} = Definition.new(Keyword.put(@plain, :kind, :whatever_the_host_calls_it))
    end

    test "rejects an unknown assurance level and an unknown signature rule" do
      assert {:error, errors} = Definition.new(Keyword.put(@plain, :assurance, :notarised))
      assert {"must be one of %{levels}", [levels: levels]} = errors[:assurance]
      assert levels == EhSurveys.Assurance.levels()

      assert {:error, errors} = Definition.new(Keyword.put(@plain, :signature_required, :maybe))
      assert {"must be one of %{rules}", [rules: rules]} = errors[:signature_required]
      assert rules == Definition.signature_rules()
    end

    test "rejects malformed validity and retention, and accepts their absence" do
      assert {:error, errors} = Definition.new(Keyword.put(@plain, :validity, {:days, 0}))
      assert {"must be nil or %{shape}", [shape: "{:days, positive integer}"]} = errors[:validity]

      assert {:error, errors} = Definition.new(Keyword.put(@plain, :retention, {:statutory, "7"}))
      assert {"must be nil or %{shape}", _} = errors[:retention]

      assert {:ok, _} = Definition.new(Keyword.put(@plain, :validity, {:days, 30}))
      assert {:ok, _} = Definition.new(Keyword.put(@plain, :retention, {:statutory, 7}))
    end

    test "rejects a version that is not a positive integer" do
      assert {:error, errors} = Definition.new(Keyword.put(@plain, :version, 0))
      assert {"must be a positive integer", []} = errors[:version]
    end

    test "publication fields cannot be supplied" do
      assert {:error, errors} =
               Definition.new(
                 @plain ++
                   [
                     status: :published,
                     published_at: DateTime.utc_now(),
                     published_by: "someone",
                     checksum: "d2-sha256:0"
                   ]
               )

      assert Keyword.keys(errors) == [:status, :published_at, :published_by, :checksum]

      for {_field, {message, []}} <- errors do
        assert message == "is set by publish/2 and cannot be supplied"
      end
    end

    test "published?/1 and draft?/1 are opposites" do
      {:ok, draft} = Definition.new(@plain)
      {:ok, published, []} = Definition.publish(draft)

      assert Definition.draft?(draft)
      refute Definition.published?(draft)
      assert Definition.published?(published)
      refute Definition.draft?(published)
    end
  end

  describe "publish/2" do
    test "freezes a draft and records who published it, when" do
      {:ok, draft} = Definition.new(@plain)
      at = ~U[2026-09-07 09:30:00Z]

      {:ok, published, []} = Definition.publish(draft, published_at: at, published_by: "op-1")

      assert published.status == :published
      assert published.published_at == at
      assert published.published_by == "op-1"
      assert is_binary(published.checksum)
    end

    test "defaults published_at to now and published_by to nobody in particular" do
      {:ok, draft} = Definition.new(@plain)
      {:ok, published, []} = Definition.publish(draft)

      assert DateTime.diff(DateTime.utc_now(), published.published_at, :second) <= 5
      assert published.published_by == nil
    end

    # The one combination that is incoherent rather than merely unenforceable,
    # and the case the reservation named as the one this milestone must answer.
    # Checked here by ADR 0027's rule: a property of the form is checked while
    # the author can still fix it, not with a respondent waiting at a desk.
    test "refuses a form demanding anonymity at a level that demands a signatory" do
      for level <- [:signed, :timestamped] do
        attrs =
          @signed
          |> Keyword.put(:assurance, level)
          |> Keyword.put(:subject_required, :forbidden)

        {:ok, draft} = Definition.new(attrs)

        assert {:error, errors} = Definition.publish(draft)
        assert {message, options} = errors[:subject_required]
        assert message =~ "needs a signatory this library can name"
        assert options[:rule] == :forbidden
        assert options[:level] == level
      end
    end

    # Both fixes are legitimate and the library does not know which the author
    # meant, so the message names the two halves and prescribes neither.
    test "the refusal names both halves, because either is a legitimate fix" do
      {:ok, draft} = Definition.new(Keyword.put(@signed, :subject_required, :forbidden))

      assert {:error, errors} = Definition.publish(draft)
      assert {message, _options} = errors[:subject_required]
      assert message =~ "publish below"
      assert message =~ "drop the demand for anonymity"
    end

    test "permits anonymity below the signed tiers, which is what it is for" do
      attrs =
        @plain
        |> Keyword.put(:subject_required, :forbidden)

      {:ok, draft} = Definition.new(attrs)

      assert {:ok, published, _warnings} = Definition.publish(draft)
      assert published.subject_required == :forbidden
    end

    test "permits a demand for a subject at any level, which contradicts none of them" do
      for {attrs, level} <- [{@plain, :plain}, {@signed, :signed}] do
        {:ok, draft} = Definition.new(Keyword.put(attrs, :subject_required, :required))

        assert {:ok, published, _warnings} = Definition.publish(draft)
        assert published.assurance == level
        assert published.subject_required == :required
      end
    end

    test "refuses to publish an already published version, naming the way forward" do
      {:ok, draft} = Definition.new(@plain)
      published = published_or_raise(draft)

      assert {:error, errors} = Definition.publish(published)

      assert {"version %{version} is already published; edit it with draft_from/1", [version: 1]} =
               errors[:status]
    end

    test "re-checks values on a hand-built struct rather than trusting new/1 ran" do
      hand_built = struct!(Definition, Keyword.put(@plain, :slug, "Not A Slug"))

      assert {:error, errors} = Definition.publish(hand_built)
      assert {"must match %{pattern}", _} = errors[:slug]
    end

    test "refuses :timestamped with no timestamp client, naming key and fallback" do
      {:ok, draft} =
        Definition.new(Keyword.merge(@signed, assurance: :timestamped))

      assert {:error, errors} = Definition.publish(draft, config: Config.resolve())

      assert {"level %{level} needs %{key} configured; configure it or drop to %{drop_to}", opts} =
               errors[:assurance]

      assert opts[:level] == :timestamped
      assert opts[:key] == :timestamp_client
      assert opts[:drop_to] == :signed
    end

    test "publishes :timestamped once the client is configured" do
      {:ok, draft} = Definition.new(Keyword.merge(@signed, assurance: :timestamped))
      config = Config.resolve(timestamp_client: FakeTimestampClient)

      assert {:ok, published, []} = Definition.publish(draft, config: config)
      assert published.assurance == :timestamped
    end

    test "refuses a timestamp client that is not one, and says what it must implement" do
      # The hole this closes: `Config.configured?/2` asks only whether a key is
      # non-nil, so before `M30` named the behaviour this published.
      {:ok, draft} = Definition.new(Keyword.merge(@signed, assurance: :timestamped))

      for given <- [42, "MyApp.Timestamps", EhSurveys.Integrity, %{}] do
        config = Config.resolve(timestamp_client: given)

        assert {:error, errors} = Definition.publish(draft, config: config)

        assert {"level %{level} needs %{key} to implement %{behaviour}, and %{given} does not",
                opts} = errors[:assurance]

        assert opts[:level] == :timestamped
        assert opts[:key] == :timestamp_client
        assert opts[:behaviour] == EhSurveys.Timestamp.Client
        assert opts[:given] == given
      end
    end

    test "tells a missing client apart from a wrong one, because the fixes differ" do
      {:ok, draft} = Definition.new(Keyword.merge(@signed, assurance: :timestamped))

      assert {:error, missing} = Definition.publish(draft, config: Config.resolve())

      assert {:error, wrong} =
               Definition.publish(draft, config: Config.resolve(timestamp_client: 42))

      {missing_message, _} = missing[:assurance]
      {wrong_message, _} = wrong[:assurance]

      assert missing_message =~ "configured"
      assert wrong_message =~ "implement"
      refute missing_message == wrong_message
    end

    # `M45`, and the pair is the whole of it. This level was refused for want of
    # `:qualified_signer` and **published** once any module at all was named
    # there, because the key names no behaviour to check — after which every
    # completed fill sealed a record claiming a level nothing delivered, inside
    # the signed payload where `canon-v1` freezes it. `docs/adr/0039`.
    test "refuses :qualified whatever is configured, because the seal is not produced" do
      {:ok, draft} = Definition.new(Keyword.merge(@signed, assurance: :qualified))

      for config <- [Config.resolve(), Config.resolve(qualified_signer: __MODULE__)] do
        assert {:error, errors} = Definition.publish(draft, config: config)

        assert {"%{level} promises a seal this library does not produce, so no " <>
                  "configuration reaches it; publish at %{instead} or lower",
                opts} = errors[:assurance]

        assert opts == [level: :qualified, instead: :timestamped]
      end
    end

    # The refusal must not offer a remedy that is not one: naming the key would
    # send an author to configure their way out of something configuration does
    # not reach, which is exactly what the old message did.
    test "and the refusal neither names the key nor tells anybody to configure it" do
      {:ok, draft} = Definition.new(Keyword.merge(@signed, assurance: :qualified))

      assert {:error, [assurance: {message, opts}]} =
               Definition.publish(draft, config: Config.resolve(qualified_signer: __MODULE__))

      refute message =~ "configured"
      refute opts[:key] == :qualified_signer
      assert length(Definition.publish(draft, config: Config.resolve()) |> elem(1)) == 1
    end

    # `M45` criterion 3 asked that a record already sealed at `:qualified` still
    # load and verify, "by a route that does not publish". There is no such
    # route and there is no longer any route at all: `Draft.new/1` refuses a
    # definition that is not published, `freeze/2` is private, and publication
    # now refuses the level — so the state cannot be reached, which is the
    # milestone working rather than a gap in it. The milestone file records the
    # criterion as unmeetable and says why.
    #
    # What is asserted instead is the thing the criterion was protecting: the
    # refusal lives in `publish/2` and the sealing path does not consult it.
    # `EhSurveys.Submission` and `EhSurveys.Integrity` are untouched by `M45`,
    # the frozen corpus still passes unchanged, and a record at the highest
    # level this library **does** produce still seals and verifies.
    test "sealing is untouched at the highest level this library produces" do
      definition =
        EhSurveys.Store.Conformance.Fixtures.definition(
          assurance: :signed,
          signature_required: :handwritten
        )

      {:ok, published, _warnings} = Definition.publish(definition, config: Config.resolve())
      record = EhSurveys.Store.Conformance.Fixtures.record(published)

      assert EhSurveys.Submission.assurance(record) == :signed
      assert EhSurveys.Submission.verify(record) == :ok
    end

    # The rung stays in the ladder. `spec/canon-v1.md` describes five levels and
    # a record sealed at this one before the refusal existed keeps verifying as
    # one — declared and unreachable is not the same as absent.
    test "the level is still one of the five, and still describes what it would cost" do
      assert :qualified in EhSurveys.Assurance.levels()
      refute EhSurveys.Assurance.produced?(:qualified)
      assert EhSurveys.Assurance.produced?(:timestamped)
      assert EhSurveys.Assurance.cost_profile(:qualified).external_service == :trust_provider
    end

    test "the error carries interpolation values, not a formatted string" do
      {:ok, draft} = Definition.new(Keyword.merge(@signed, assurance: :timestamped))

      assert {:error, [assurance: {message, opts}]} = Definition.publish(draft)

      assert message =~ "%{key}"
      refute message =~ "timestamp_client"
      assert opts[:key] == :timestamp_client

      # A host formats it in the host's own domain, and can translate it.
      formatted =
        Enum.reduce(opts, message, fn {key, value}, acc ->
          String.replace(acc, "%{#{key}}", to_string(value))
        end)

      assert formatted ==
               "level timestamped needs timestamp_client configured; " <>
                 "configure it or drop to signed"
    end

    test "refuses a document that demands a signature below :signed" do
      for {rule, level} <- [{:electronic, :plain}, {:handwritten, :sealed}] do
        {:ok, draft} =
          Definition.new(Keyword.merge(@signed, signature_required: rule, assurance: level))

        assert {:error, errors} = Definition.publish(draft)

        assert {"%{level} cannot capture a signature; %{rule} needs at least %{needed}", opts} =
                 errors[:assurance]

        assert opts == [level: level, rule: rule, needed: :signed]
      end
    end

    test "refuses wet ink at every level, because the requirement is physical" do
      for level <- EhSurveys.Assurance.levels() do
        {:ok, draft} =
          Definition.new(Keyword.merge(@signed, signature_required: :wet_ink, assurance: level))

        config = Config.resolve(timestamp_client: FakeTimestampClient, qualified_signer: __MODULE__)

        assert {:error, errors} = Definition.publish(draft, config: config)

        assert {"%{rule} is a physical requirement that no assurance level satisfies",
                [rule: :wet_ink]} = errors[:signature_required]
      end
    end

    test "a document demanding no signature publishes at any level" do
      {:ok, draft} = Definition.new(@plain)
      assert {:ok, _published, []} = Definition.publish(draft)
    end

    test "warns without refusing when the level is below the previous version's" do
      {:ok, first} = Definition.new(Keyword.merge(@signed, assurance: :signed))
      {:ok, previous, []} = Definition.publish(first)

      {:ok, next} =
        Definition.new(
          Keyword.merge(@signed, assurance: :sealed, signature_required: :none, version: 2)
        )

      assert {:ok, published, warnings} = Definition.publish(next, previous: previous)
      assert published.status == :published

      assert [
               assurance: {"%{level} is lower than version %{version}, which is %{previous}", opts}
             ] = warnings

      assert opts == [level: :sealed, version: 1, previous: :signed]
    end

    test "does not warn when the level is held or raised" do
      {:ok, first} = Definition.new(Keyword.merge(@plain, assurance: :sealed))
      {:ok, previous, []} = Definition.publish(first)

      for {level, base} <- [{:sealed, @plain}, {:signed, @signed}] do
        {:ok, next} =
          Definition.new(Keyword.merge(base, slug: "satisfaction", assurance: level, version: 2))

        assert {:ok, _published, []} = Definition.publish(next, previous: previous)
      end
    end

    test "refuses a previous version of another slug, or a version that does not advance" do
      {:ok, first} = Definition.new(@plain)
      {:ok, previous, []} = Definition.publish(first)

      {:ok, other} = Definition.new(Keyword.put(@plain, :slug, "other"))
      assert {:error, errors} = Definition.publish(other, previous: previous)

      assert {"is version %{version} of %{slug}", [version: 1, slug: "satisfaction"]} =
               errors[:previous]

      {:ok, same_version} = Definition.new(@plain)
      assert {:error, errors} = Definition.publish(same_version, previous: previous)

      assert {"must be past version %{version}, which is published", [version: 1]} =
               errors[:version]
    end
  end

  describe "the publish options nobody validated" do
    # publish/2 is the one moment a definition is frozen forever, which makes
    # its options the worst place to take a value on trust.

    test "a :config that is not a %Config{} is an error, not a FunctionClauseError" do
      {:ok, draft} = Definition.new(@plain)

      for config <- [%{}, [timestamp_client: FakeTimestampClient], :default] do
        assert Definition.publish(draft, config: config) ==
                 {:error, [config: {"must be an %{struct}", [struct: Config]}]}
      end
    end

    test "a :previous that is not a definition is refused" do
      {:ok, draft} = Definition.new(@plain)

      for previous <- [:v1, %{slug: "satisfaction", version: 1}, 1] do
        assert Definition.publish(draft, previous: previous) ==
                 {:error, [previous: {"must be an %{struct}, or absent", [struct: Definition]}]}
      end
    end

    test "a :previous that was never published is refused" do
      # It could otherwise block a publish on the version rule, and silence or
      # invent the assurance-lowered warning against a level never in force.
      {:ok, unpublished} = Definition.new(Keyword.merge(@plain, assurance: :signed, version: 3))
      {:ok, next} = Definition.new(Keyword.put(@plain, :version, 4))

      assert Definition.publish(next, previous: unpublished) ==
               {:error, [previous: {"is a draft; only a published version precedes another", []}]}
    end

    test "a :published_at that is not a DateTime is refused" do
      {:ok, draft} = Definition.new(@plain)

      for published_at <- ["yesterday", ~D[2026-09-07], 0] do
        assert Definition.publish(draft, published_at: published_at) ==
                 {:error, [published_at: {"must be a %{struct}", [struct: DateTime]}]}
      end
    end

    test "an explicit nil :published_at is refused, not silently defaulted" do
      {:ok, draft} = Definition.new(@plain)

      # Keyword.get_lazy/3 returns a stored nil rather than evaluating its
      # default, so this used to freeze a published definition whose
      # publication time was nil. An absent option still means "now".
      assert Definition.publish(draft, published_at: nil) ==
               {:error, [published_at: {"must be a %{struct}", [struct: DateTime]}]}

      assert {:ok, published, []} = Definition.publish(draft)
      assert %DateTime{} = published.published_at
    end

    test "a :published_by that is not an opaque reference is refused" do
      {:ok, draft} = Definition.new(@plain)

      for published_by <- ["", :op_1, 7] do
        assert Definition.publish(draft, published_by: published_by) ==
                 {:error, [published_by: {"must be an opaque reference, or absent", []}]}
      end
    end

    test "and the valid ones still publish" do
      {:ok, draft} = Definition.new(@plain)

      assert {:ok, published, []} =
               Definition.publish(draft,
                 config: Config.resolve(),
                 previous: nil,
                 published_at: ~U[2026-09-07 09:00:00Z],
                 published_by: "op-1"
               )

      assert published.published_at == ~U[2026-09-07 09:00:00Z]
      assert published.published_by == "op-1"
    end
  end

  describe "freezing" do
    test "no public function mutates a published version" do
      {:ok, draft} = Definition.new(@signed)
      {:ok, published, []} = Definition.publish(draft, published_by: "op-1")

      results = [
        Definition.publish(published),
        Definition.draft_from(published),
        Definition.restore(published, 3),
        Definition.duplicate(published, "other")
      ]

      for result <- results do
        case result do
          {:error, _errors} -> :ok
          {:ok, %Definition{} = returned} -> assert Definition.draft?(returned)
          {:ok, %Definition{} = returned, _warnings} -> assert Definition.draft?(returned)
        end
      end

      # The published version itself is what it was, field for field.
      assert published == %Definition{
               slug: "consent",
               kind: :consent,
               assurance: :signed,
               signature_required: :handwritten,
               version: 1,
               status: :published,
               validity: nil,
               retention: nil,
               published_at: published.published_at,
               published_by: "op-1",
               checksum: published.checksum,
               questions: published.questions,
               entry: published.entry,
               edges: published.edges
             }

      assert Definition.checksum(published) == published.checksum
    end

    # The reservation's third symptom: two hosts running one published version,
    # disagreeing about what it demands, with nothing to tell them apart. It is
    # answered only if the member is inside the serialisation.
    test "checksum/1 tells two versions apart by subject_required alone" do
      {:ok, either} = Definition.new(@plain)
      {:ok, required} = Definition.new(Keyword.put(@plain, :subject_required, :required))
      {:ok, forbidden} = Definition.new(Keyword.put(@plain, :subject_required, :forbidden))

      checksums = Enum.map([either, required, forbidden], &Definition.checksum/1)

      assert length(Enum.uniq(checksums)) == 3
    end

    test "the public surface is exactly what the freezing test covers" do
      exported =
        Definition.__info__(:functions)
        |> Enum.reject(fn {name, _arity} -> name in [:__struct__] end)
        |> Enum.sort()

      assert exported == Enum.sort(@public_api),
             """
             The public surface changed. Every function taking a definition must
             be considered against the freezing rule — a published version is
             never mutated — and then listed in @public_api.
             """
    end
  end

  describe "draft_from/1" do
    test "yields an editable draft at the next version, leaving the original alone" do
      {:ok, draft} = Definition.new(@signed)
      {:ok, published, []} = Definition.publish(draft, published_by: "op-1")

      {:ok, next} = Definition.draft_from(published)

      assert next.slug == published.slug
      assert next.version == published.version + 1
      assert next.status == :draft
      assert next.published_at == nil
      assert next.published_by == nil
      assert next.checksum == nil

      assert published.status == :published
      assert published.version == 1
      assert published.published_by == "op-1"
      assert is_binary(published.checksum)
    end

    test "refuses a draft, which is already editable" do
      {:ok, draft} = Definition.new(@plain)
      assert Definition.draft_from(draft) == {:error, [status: {"is already a draft", []}]}
    end
  end

  describe "restore/2" do
    test "keeps the slug and takes the version past the one now published" do
      {:ok, draft} = Definition.new(@plain)
      {:ok, v1, []} = Definition.publish(draft)

      {:ok, restored} = Definition.restore(v1, 7)

      assert restored.slug == "satisfaction"
      assert restored.version == 8
      assert restored.status == :draft
      assert restored.checksum == nil
      assert v1.version == 1
    end

    test "restoring the version that is current is publishing the next one" do
      {:ok, draft} = Definition.new(@plain)
      {:ok, v1, []} = Definition.publish(draft)

      assert {:ok, restored} = Definition.restore(v1, 1)
      assert restored.version == 2
    end

    test "refuses a draft, a non-version, and a version behind the one restored" do
      {:ok, draft} = Definition.new(@plain)
      {:ok, v3, []} = Definition.publish(%{draft | version: 3})

      assert Definition.restore(draft, 2) ==
               {:error, [status: {"only a published version can be restored", []}]}

      assert Definition.restore(v3, 0) ==
               {:error, [current_version: {"must be a positive integer", []}]}

      assert Definition.restore(v3, "4") ==
               {:error, [current_version: {"must be a positive integer", []}]}

      assert Definition.restore(v3, 2) ==
               {:error,
                [
                  current_version:
                    {"is behind version %{version}, which is being restored", [version: 3]}
                ]}
    end
  end

  describe "duplicate/2" do
    test "takes a new slug and resets the version to 1" do
      {:ok, draft} = Definition.new(Keyword.put(@signed, :version, 4))
      {:ok, v4, []} = Definition.publish(draft, published_by: "op-1")

      {:ok, copy} = Definition.duplicate(v4, "consent_paediatric")

      assert copy.slug == "consent_paediatric"
      assert copy.version == 1
      assert copy.status == :draft
      assert copy.published_at == nil
      assert copy.published_by == nil
      assert copy.checksum == nil

      # Everything declared is carried over; only identity and publication move.
      assert copy.kind == v4.kind
      assert copy.assurance == v4.assurance
      assert copy.signature_required == v4.signature_required
    end

    test "duplicates a draft as readily as a published version" do
      {:ok, draft} = Definition.new(@plain)
      assert {:ok, copy} = Definition.duplicate(draft, "satisfaction_short")
      assert copy.version == 1
    end

    test "refuses the source's own slug, and an invalid one" do
      {:ok, draft} = Definition.new(@plain)

      assert Definition.duplicate(draft, "satisfaction") ==
               {:error, [slug: {"is the source's own slug; a new version is draft_from/1", []}]}

      assert {:error, errors} = Definition.duplicate(draft, "Not A Slug")
      assert {"must match %{pattern}", _} = errors[:slug]
    end
  end

  describe "checksum/1" do
    test "is stable, tagged with its serialisation and algorithm" do
      {:ok, draft} = Definition.new(@plain)

      assert Definition.checksum(draft) == Definition.checksum(draft)
      assert ["d4", "sha256", digest] = String.split(Definition.checksum(draft), ["-", ":"])
      assert String.length(digest) == 64
      assert digest =~ ~r/^[0-9a-f]{64}$/
    end

    test "changes with every member it covers" do
      {:ok, base} = Definition.new(@plain)
      baseline = Definition.checksum(base)

      changes = [
        {:slug, "satisfaction_two"},
        {:version, 2},
        {:kind, :form},
        {:assurance, :sealed},
        {:signature_required, :electronic},
        {:validity, {:days, 30}},
        {:retention, {:statutory, 7}},
        {:sections, [%Section{title: "About you"}]}
      ]

      digests =
        for {field, value} <- changes do
          changed = Definition.checksum(struct!(base, [{field, value}]))
          refute changed == baseline, "#{field} is not in the checksum"
          changed
        end

      assert length(Enum.uniq(digests)) == length(changes)
    end

    test "covers which section a question is in, not only that sections exist" do
      {:ok, question} =
        Question.new(%{key: "a", label: "A", gate: :optional, type: %FieldType.Boolean{}})

      {:ok, base} = Definition.new(@plain)
      base = %{base | questions: [question], sections: [%Section{title: "About you"}]}
      moved = %{base | questions: [%{question | section: 0}]}

      refute Definition.checksum(base) == Definition.checksum(moved)
    end

    test "ignores the circumstances of publication, which are not the definition" do
      {:ok, draft} = Definition.new(@plain)

      {:ok, first, []} =
        Definition.publish(draft, published_at: ~U[2026-01-01 00:00:00Z], published_by: "op-1")

      {:ok, second, []} =
        Definition.publish(draft, published_at: ~U[2026-06-01 12:00:00Z], published_by: "op-2")

      assert first.checksum == second.checksum
      assert Definition.checksum(draft) == first.checksum
    end

    test "distinguishes members that would collide under a careless serialisation" do
      {:ok, a} = Definition.new(Keyword.merge(@plain, slug: "a_b", kind: :c))
      {:ok, b} = Definition.new(Keyword.merge(@plain, slug: "a", kind: :b_c))

      refute Definition.checksum(a) == Definition.checksum(b)
    end
  end

  defp published_or_raise(draft) do
    {:ok, published, _warnings} = Definition.publish(draft)
    published
  end
end
