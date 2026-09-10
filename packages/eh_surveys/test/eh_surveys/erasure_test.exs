defmodule EhSurveys.ErasureTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Access
  alias EhSurveys.Config
  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.Erasure
  alias EhSurveys.FieldType
  alias EhSurveys.Grant
  alias EhSurveys.MemoryStore
  alias EhSurveys.Question
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Submission

  doctest Erasure

  @filled ~U[2024-02-29 09:00:00Z]
  @erased ~U[2026-06-01 12:00:00Z]

  defmodule Officer do
    @moduledoc false
    @behaviour Access

    # Grants everything to one context and nothing to any other, so that "a
    # refusal wrote nothing" is a property this suite can count rows on.
    @impl Access
    def authorize({_action, _reference}, :officer) do
      Grant.new(identity_method: "staff_sso", operator_ref: "staff_7")
    end

    def authorize({action, _reference}, _context), do: {:error, {:not_an_officer, action}}
  end

  setup do
    %{
      ordinary: document(:plain, retention: nil),
      statutory: document(:plain, retention: {:statutory, 7}),
      sealed: document(:sealed, retention: nil)
    }
  end

  defp document(assurance, opts) do
    {:ok, definition} =
      Definition.new(
        [
          slug: "consent",
          kind: :consent,
          assurance: assurance,
          signature_required: :none,
          questions: questions(),
          entry: "agree",
          edges: %{
            "agree" => [%{target: {:node, "notes"}}],
            "notes" => [%{target: {:terminal, "done"}}]
          }
        ] ++ opts
      )

    # A blocking question in front of a terminal is what a consent form is, and
    # the analyzer warns about it. The warning is not this suite's subject.
    {:ok, published, _warnings} = Definition.publish(definition)

    %{draft: definition, definition: published, submission: record(published, "sub_1")}
  end

  defp questions do
    {:ok, agree} =
      Question.new(%{
        key: "agree",
        label: "Do you agree?",
        gate: :blocking,
        type: %FieldType.Consent{}
      })

    {:ok, notes} =
      Question.new(%{
        key: "notes",
        label: "Anything else?",
        gate: :optional,
        type: %FieldType.Text{}
      })

    [agree, notes]
  end

  defp record(published, id) do
    {:ok, submission} =
      Submission.complete(filled(published), [definition: published] ++ completion(id))

    submission
  end

  defp filled(published) do
    {:ok, draft} =
      Draft.new(%{
        definition: published,
        questions: published.questions,
        ttl: {:hours, 1},
        started_at: @filled,
        subject_ref: "s_41c9"
      })

    {:ok, draft} = Draft.put_answer(draft, "agree", true, now: @filled)
    {:ok, draft} = Draft.put_answer(draft, "notes", "penicillin allergy", now: @filled)

    draft
  end

  defp completion(id) do
    [
      path: [
        %{question: "agree", edge: 0, outcome: :answered},
        %{question: "notes", edge: 0, outcome: :answered}
      ],
      channel: "kiosk",
      identity_method: "session",
      flow_version: "flow-v1",
      submitted_at: @filled,
      received_at: @filled,
      id: id
    ]
  end

  describe "erase/2 at :plain" do
    test "produces a tombstone naming the record and the ground", %{ordinary: ordinary} do
      assert {:ok, tombstone} =
               Erasure.erase(ordinary.submission,
                 definition: ordinary.definition,
                 ground: "erasure requested by the subject",
                 erased_at: @erased
               )

      assert tombstone.submission_id == "sub_1"
      assert tombstone.definition_slug == "consent"
      assert tombstone.definition_version == 1
      assert tombstone.assurance == :plain
      assert tombstone.submitted_at == @filled
      assert tombstone.received_at == @filled
      assert tombstone.erased_at == @erased
      assert tombstone.ground == "erasure requested by the subject"
    end

    test "with no digest, because a :plain record has none", %{ordinary: ordinary} do
      # There were never any bytes, so there is nothing to prove about them.
      # The fact and the reference remain. Every tombstone this library writes
      # is this one (ADR 0022); the member carries a digest only where a host
      # erased a sealed record with its own database authority.
      {:ok, tombstone} =
        Erasure.erase(ordinary.submission,
          definition: ordinary.definition,
          ground: "a ground",
          erased_at: @erased
        )

      assert tombstone.digest == nil
    end

    test "carrying no answers, no ink and no bytes", %{ordinary: ordinary} do
      {:ok, tombstone} =
        Erasure.erase(ordinary.submission,
          definition: ordinary.definition,
          ground: "a ground",
          erased_at: @erased
        )

      # The content is gone. This is the assertion that matters: a tombstone
      # that carried the answers would be an erasure that erased nothing.
      printed = inspect(tombstone, limit: :infinity)

      refute printed =~ "penicillin"
      refute printed =~ "s_41c9"
      refute printed =~ "agree"

      fields = tombstone |> Map.from_struct() |> Map.keys() |> Enum.sort()

      assert fields == [
               :assurance,
               :definition_slug,
               :definition_version,
               :digest,
               :erased_at,
               :ground,
               :received_at,
               :submission_id,
               :submitted_at
             ]
    end

    test "defaults erased_at to now", %{ordinary: ordinary} do
      {:ok, tombstone} =
        Erasure.erase(ordinary.submission, definition: ordinary.definition, ground: "a ground")

      assert DateTime.diff(DateTime.utc_now(), tombstone.erased_at, :second) <= 5
    end
  end

  describe "erase/2 refuses a sealed record" do
    test "naming the level, and never lapsing", %{sealed: sealed} do
      assert {:error, [assurance: {message, values}]} =
               Erasure.erase(sealed.submission,
                 definition: sealed.definition,
                 ground: "erasure requested by the subject",
                 erased_at: @erased
               )

      assert values[:level] == :sealed
      assert message =~ "is not erased in place"
      assert message =~ "the module documentation"

      # A template, so a host renders it in its own domain.
      assert message =~ "%{level}"

      # Waiting does not help, which is the difference from a retention.
      assert {:error, [assurance: _same]} =
               Erasure.erase(sealed.submission,
                 definition: sealed.definition,
                 ground: "a ground",
                 erased_at: ~U[2099-01-01 00:00:00Z]
               )
    end

    test "before it asks whether the record has an id", %{sealed: sealed} do
      # The refusal that never lapses is reported first: leading with a
      # retention date, or with an id, would send a host looking for a fix that
      # does not exist.
      unstored = %{sealed.submission | id: nil}

      assert {:error, [assurance: _reason]} =
               Erasure.erase(unstored, definition: sealed.definition, ground: "a ground")
    end

    test "and the moduledoc says what a host answers instead" do
      {:docs_v1, _line, _lang, _format, %{"en" => moduledoc}, _meta, _docs} =
        Code.fetch_docs(Erasure)

      # ADR 0022: the refusal is defensible only alongside the routes that are
      # open, and the EDPB position is that a system may not answer an erasure
      # request with its own storage model. So the three moves are documented
      # where somebody meeting the refusal will read them.
      assert moduledoc =~ "not \"the storage does not support that\""
      assert moduledoc =~ "Unlink"
      assert moduledoc =~ "Wait, with a date"
      assert moduledoc =~ "authority the application does not have"
    end
  end

  describe "statutory retention refuses" do
    test "with a reason naming the years and the date it lapses", %{statutory: statutory} do
      assert {:error, [retention: {message, opts}]} =
               Erasure.erase(statutory.submission,
                 definition: statutory.definition,
                 ground: "erasure requested by the subject",
                 erased_at: @erased
               )

      assert message =~ "overrides the erasure until then"
      assert opts[:years] == 7
      assert opts[:until] == ~U[2031-02-28 09:00:00Z]

      # A template, so the host can put it in front of the person who asked.
      assert message =~ "%{until}"
    end

    test "and permits the erasure once the obligation has lapsed", %{statutory: statutory} do
      assert {:ok, tombstone} =
               Erasure.erase(statutory.submission,
                 definition: statutory.definition,
                 ground: "a ground",
                 erased_at: ~U[2031-03-01 00:00:00Z]
               )

      assert tombstone.erased_at == ~U[2031-03-01 00:00:00Z]
    end

    test "the boundary is the moment itself", %{statutory: statutory} do
      lapses = ~U[2031-02-28 09:00:00Z]

      assert {:error, _reason} =
               Erasure.erase(statutory.submission,
                 definition: statutory.definition,
                 ground: "a ground",
                 erased_at: DateTime.add(lapses, -1, :second)
               )

      assert {:ok, _tombstone} =
               Erasure.erase(statutory.submission,
                 definition: statutory.definition,
                 ground: "a ground",
                 erased_at: lapses
               )
    end
  end

  describe "retained_until/2" do
    test "counts calendar years, not 365-day blocks", %{statutory: statutory} do
      # Seven years from a leap day is the same day seven years later, and
      # 29 February 2031 does not exist — so it clamps to the 28th rather than
      # drifting into March.
      assert Erasure.retained_until(statutory.definition, @filled) == ~U[2031-02-28 09:00:00Z]

      # A 365-day approximation would have landed here instead, a day and a
      # half early after two leap years.
      refute Erasure.retained_until(statutory.definition, @filled) ==
               DateTime.add(@filled, 7 * 365 * 86_400, :second)
    end

    test "an ordinary date keeps its day and month" do
      %{definition: definition} = document(:plain, retention: {:statutory, 3})

      assert Erasure.retained_until(definition, ~U[2026-09-07 09:00:00Z]) ==
               ~U[2029-09-07 09:00:00Z]
    end

    test "is nil where no retention is declared", %{ordinary: ordinary} do
      assert Erasure.retained_until(ordinary.definition, ordinary.submission) == nil
      assert Erasure.retained_until(ordinary.definition, @filled) == nil
    end

    test "takes a record as readily as a moment", %{statutory: statutory} do
      assert Erasure.retained_until(statutory.definition, statutory.submission) ==
               Erasure.retained_until(statutory.definition, @filled)
    end

    test "and refuses something that is neither", %{statutory: statutory} do
      assert_raise ArgumentError, ~r/is neither/, fn ->
        Erasure.retained_until(statutory.definition, "2031-02-28")
      end
    end
  end

  describe "erase/2 refusals" do
    test "a ground is required, because a tombstone must answer why", %{ordinary: ordinary} do
      for ground <- [nil, "", :requested] do
        assert {:error, [ground: {message, []}]} =
                 Erasure.erase(ordinary.submission,
                   definition: ordinary.definition,
                   ground: ground
                 )

        assert message =~ "cannot answer why"
      end
    end

    test "the definition must be the one the record was made against", %{ordinary: ordinary} do
      {:ok, other} =
        EhSurveys.TestDefinition.new(
          slug: "other",
          kind: :survey,
          assurance: :plain,
          signature_required: :none
        )

      {:ok, published, []} = Definition.publish(other)

      assert {:error, [definition: {message, opts}]} =
               Erasure.erase(ordinary.submission, definition: published, ground: "a ground")

      assert message =~ "this record was made against"
      assert opts[:other] == "consent"
    end

    test "an unpublished definition, or none at all", %{ordinary: ordinary} do
      {:ok, unpublished} =
        EhSurveys.TestDefinition.new(
          slug: "consent",
          kind: :consent,
          assurance: :plain,
          signature_required: :none
        )

      assert {:error, [definition: {"must be published", []}]} =
               Erasure.erase(ordinary.submission, definition: unpublished, ground: "a ground")

      assert {:error, [definition: {"must be an %{struct}", _opts}]} =
               Erasure.erase(ordinary.submission, definition: nil, ground: "a ground")
    end

    test "a record that identifies nothing cannot leave a tombstone", %{ordinary: ordinary} do
      # A tombstone answers "a record existed and is gone". A :plain record has
      # no digest, so with no id it would leave one that names nothing.
      unstored = %{ordinary.submission | id: nil}

      assert {:error, [submission: {message, [plain: :plain]}]} =
               Erasure.erase(unstored, definition: ordinary.definition, ground: "a ground")

      assert message =~ "identify nothing"
    end

    test "an erased_at that is not a DateTime", %{ordinary: ordinary} do
      assert {:error, [erased_at: {"must be a %{struct}", [struct: DateTime]}]} =
               Erasure.erase(ordinary.submission,
                 definition: ordinary.definition,
                 ground: "a ground",
                 erased_at: "today"
               )
    end
  end

  describe "execute/2" do
    test "authorises, deletes the record and writes the tombstone", %{ordinary: ordinary} do
      opts = stored(ordinary)

      assert {:ok, tombstone} =
               Erasure.execute("sub_1", Keyword.merge(opts, ground: "asked", erased_at: @erased))

      assert tombstone.submission_id == "sub_1"
      assert tombstone.ground == "asked"

      # The record is gone, and the tombstone is what remains.
      assert {:error, :not_found} = MemoryStore.fetch_submission("sub_1", opts)
      assert {:ok, ^tombstone} = MemoryStore.fetch_tombstone("sub_1", opts)
    end

    test "is idempotent: a second erasure answers with the stored tombstone", %{
      ordinary: ordinary
    } do
      opts = stored(ordinary)
      erase = Keyword.merge(opts, ground: "asked", erased_at: @erased)

      assert {:ok, tombstone} = Erasure.execute("sub_1", erase)
      assert {:ok, ^tombstone} = Erasure.execute("sub_1", erase)
    end

    test "an id naming neither a record nor a tombstone is not found", %{ordinary: ordinary} do
      opts = stored(ordinary)

      assert {:error, :not_found} =
               Erasure.execute("nonesuch", Keyword.put(opts, :ground, "asked"))
    end

    test "a refusal writes nothing", %{ordinary: ordinary} do
      opts = stored(ordinary)
      refused = Keyword.merge(opts, context: :anybody_else, ground: "asked")

      assert {:error, {:unauthorized, {:denied, {:not_an_officer, :erase}}}} =
               Erasure.execute("sub_1", refused)

      assert {:ok, _still_there} = MemoryStore.fetch_submission("sub_1", opts)
      assert {:error, :not_found} = MemoryStore.fetch_tombstone("sub_1", opts)
    end

    test "it asks {:erase, id}, and not one of the other nine", %{ordinary: ordinary} do
      defmodule Recorder do
        @moduledoc false
        @behaviour Access

        @impl Access
        def authorize(action, _context) do
          send(self(), {:asked, action})
          Grant.new(identity_method: "staff_sso", operator_ref: "staff_7")
        end
      end

      opts = stored(ordinary)

      {:ok, _tombstone} =
        Erasure.execute(
          "sub_1",
          Keyword.merge(opts, ground: "asked", config: Config.resolve(access: Recorder))
        )

      assert_received {:asked, {:erase, "sub_1"}}
      refute_received {:asked, _other}
    end

    test "a sealed record is refused, and is still there afterwards", %{sealed: sealed} do
      opts = stored(sealed)

      assert {:error, {:validation, [assurance: {message, _values}]}} =
               Erasure.execute("sub_1", Keyword.put(opts, :ground, "asked"))

      assert message =~ "is not erased in place"
      assert {:ok, _still_there} = MemoryStore.fetch_submission("sub_1", opts)
    end

    test "an unlapsed retention is refused with the date", %{statutory: statutory} do
      opts = stored(statutory)

      assert {:error, {:validation, [retention: {_message, values}]}} =
               Erasure.execute(
                 "sub_1",
                 Keyword.merge(opts, ground: "asked", erased_at: @erased)
               )

      # A stored moment carries six fractional digits, so the date is compared
      # as a moment rather than by equality of two structs.
      assert DateTime.compare(values[:until], ~U[2031-02-28 09:00:00Z]) == :eq
      assert {:ok, _still_there} = MemoryStore.fetch_submission("sub_1", opts)
    end

    test "a superseded record conflicts, and the chain is erased newest first", %{
      ordinary: ordinary
    } do
      opts = stored(ordinary)

      {:ok, _correction} =
        MemoryStore.put_submission(
          correction(ordinary.definition, ordinary.submission, "sub_2"),
          opts
        )

      erase = Keyword.merge(opts, ground: "asked", erased_at: @erased)

      assert {:error, {:conflict, :already_superseded}} = Erasure.execute("sub_1", erase)

      assert {:ok, _successor} = Erasure.execute("sub_2", erase)
      assert {:ok, _predecessor} = Erasure.execute("sub_1", erase)
    end

    test "a read that conflicts travels back untouched", %{ordinary: ordinary} do
      # Not every failure to read a record is `:not_found`, and the one that is
      # not must not be mistaken for "already erased".
      defmodule Conflicting do
        @moduledoc false

        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)
        def fetch_submission(_id, _opts), do: {:error, {:conflict, :stale}}
      end

      opts = stored(ordinary)

      assert {:error, {:conflict, :stale}} =
               Erasure.execute("sub_1", Keyword.merge(opts, store: Conflicting, ground: "asked"))
    end

    test "a store answering with a fifth thing raises, naming it", %{ordinary: ordinary} do
      defmodule Fifth do
        @moduledoc false

        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)
        def fetch_submission(_id, _opts), do: :maybe
      end

      opts = stored(ordinary)

      assert_raise ArgumentError, ~r/answered :maybe/, fn ->
        Erasure.execute("sub_1", Keyword.merge(opts, store: Fifth, ground: "asked"))
      end
    end
  end

  describe "what this module does not do" do
    test "erase/2 deletes nothing, and the module says which function does" do
      {:docs_v1, _line, _lang, _format, %{"en" => moduledoc}, _meta, _docs} =
        Code.fetch_docs(Erasure)

      assert moduledoc =~ "Two functions, and only one of them touches a store"
      assert moduledoc =~ "There is no\ndatabase in it"

      names = Erasure.__info__(:functions) |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> Enum.sort()
      assert names == [:erase, :execute, :retained_until]
    end
  end

  defp stored(%{draft: draft, submission: submission}) do
    {:ok, table} = MemoryStore.start_link()

    opts = [
      store: MemoryStore,
      table: table,
      loaders: Fixtures.loaders(),
      context: :officer,
      config: Config.resolve(access: Officer)
    ]

    {:ok, _draft} = MemoryStore.put_definition(draft, opts)
    # This suite builds a `:plain` consent form deliberately — it is the form
    # the publish-time warning exists for — so publishing it warns. That the
    # warning fires is asserted in `EhSurveys.DefinitionTest`; here it would
    # only be noise in front of what erasure does.
    {:ok, _published, _warnings} = MemoryStore.publish_definition("consent", 1, opts)
    {:ok, _stored} = MemoryStore.put_submission(submission, opts)

    opts
  end

  defp correction(definition, previous, id) do
    opts = [definition: definition, reason: "a typo"] ++ completion(id)
    {:ok, correction} = Submission.correct(previous, filled(definition), opts)

    correction
  end
end
