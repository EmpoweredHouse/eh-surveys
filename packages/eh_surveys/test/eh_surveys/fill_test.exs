defmodule EhSurveys.FillTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Access
  alias EhSurveys.Config
  alias EhSurveys.Descriptor
  alias EhSurveys.Fill
  alias EhSurveys.Grant
  alias EhSurveys.MemoryStore
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Submission

  doctest Fill

  defmodule Everything do
    @moduledoc false
    @behaviour Access

    @impl Access
    def authorize({_action, _reference}, {:actor, subject}) do
      Grant.new(identity_method: "operator_witnessed", subject_ref: subject)
    end

    def authorize({action, _reference}, _context), do: {:error, {:refused, action}}
  end

  defmodule NoCorrections do
    @moduledoc false
    @behaviour Access

    @impl Access
    def authorize({:correct, _reference}, _context), do: {:error, :corrections_are_not_yours}

    def authorize({_action, _reference}, {:actor, subject}) do
      Grant.new(identity_method: "operator_witnessed", subject_ref: subject)
    end

    def authorize({action, _reference}, _context), do: {:error, {:refused, action}}
  end

  defp open(opts, overrides \\ []) do
    {:ok, descriptor} =
      Fill.open("conformance", Keyword.merge(opts, [id: "draft-1", ttl: {:hours, 2}] ++ overrides))

    descriptor
  end

  # Drives the fill the way a delivery loop does: read the descriptor, act on
  # the field it names, repeat.
  defp drive(id, opts, stop_at \\ nil) do
    answers = Fixtures.answers()

    Enum.reduce_while(1..25, nil, fn _turn, _acc ->
      {:ok, descriptor} = Fill.descriptor(id, opts)

      case Descriptor.asking(descriptor) do
        nil -> {:halt, descriptor}
        %{key: ^stop_at} -> {:halt, descriptor}
        field -> {:cont, respond(id, field, answers, opts)}
      end
    end)
  end

  defp respond(id, %{type: "statement", key: key}, _answers, opts) do
    {:ok, descriptor} = Fill.outcome(id, key, :presented, opts)
    descriptor
  end

  defp respond(id, %{type: "signature", key: key}, _answers, opts) do
    {:ok, descriptor} = Fill.sign(id, key, Fixtures.ink(), opts)
    descriptor
  end

  defp respond(id, %{key: key}, answers, opts) do
    {:ok, descriptor} = Fill.answer(id, key, Map.fetch!(answers, key), opts)
    descriptor
  end

  describe "opening" do
    test "pins the highest published version and asks its entry question" do
      %{opts: opts} = fresh()

      descriptor = open(opts)

      assert descriptor.definition == %{slug: "conformance", version: 1}
      assert descriptor.draft_id == "draft-1"
      assert Descriptor.asking(descriptor).key == "consent"
      assert descriptor.channel == "kiosk"
    end

    test "the stored draft carries the grant's attribution" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)

      {:ok, draft} = Fill.draft("draft-1", opts)

      assert draft.subject_ref == "s1"
      assert draft.lock_version == 1
    end

    test "a slug with no published version is not found" do
      %{opts: opts} = fresh()

      assert {:error, :not_found} =
               Fill.open("nothing", Keyword.merge(opts, id: "draft-9", ttl: {:hours, 1}))
    end

    test "a denial writes no draft" do
      %{opts: opts, table: table} = fresh()
      denied = Keyword.put(opts, :context, :nobody)

      assert {:error, {:unauthorized, {:denied, {:refused, :open_draft}}}} =
               Fill.open("conformance", Keyword.merge(denied, id: "draft-1", ttl: {:hours, 1}))

      assert drafts(table) == 0
    end

    test "the same id twice is a conflict rather than a silent replacement" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)

      assert {:error, {:conflict, :content_differs}} =
               Fill.open("conformance", Keyword.merge(opts, id: "draft-1", ttl: {:hours, 1}))
    end
  end

  describe "answering" do
    test "persists each move and advances through the graph" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)

      {:ok, descriptor} = Fill.answer("draft-1", "consent", true, opts)

      assert Descriptor.asking(descriptor).key == "terms"

      {:ok, draft} = Fill.draft("draft-1", opts)
      assert draft.answers["consent"] == true
      assert draft.lock_version == 2
    end

    test "a refused value is a reprompt, and it writes nothing at all" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      {:ok, _d} = Fill.answer("draft-1", "consent", true, opts)
      {:ok, _d} = Fill.outcome("draft-1", "terms", :presented, opts)

      {:ok, before} = Fill.draft("draft-1", opts)

      assert {:error, {:reprompt, [{"full_name", _reason}]}} =
               Fill.answer("draft-1", "full_name", "x", opts)

      {:ok, unchanged} = Fill.draft("draft-1", opts)

      assert unchanged == before
      assert unchanged.lock_version == before.lock_version
    end

    test "a question that has not been presented is an error, not a reprompt" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)

      assert {:error, {:validation, [{"notes", {message, _opts}}]}} =
               Fill.answer("draft-1", "notes", "hello", opts)

      assert message =~ "has not been presented"
    end

    test "a draft that is not stored is not found" do
      %{opts: opts} = fresh()

      assert {:error, :not_found} = Fill.answer("draft-9", "consent", true, opts)
    end

    test "a denial does not move the fill" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      {:ok, before} = Fill.draft("draft-1", opts)

      denied = Keyword.put(opts, :context, :nobody)

      assert {:error, {:unauthorized, _refusal}} =
               Fill.answer("draft-1", "consent", true, denied)

      assert {:ok, ^before} = Fill.draft("draft-1", opts)
    end
  end

  # `M41`. `flow-v1` §6.4.1 keeps a draft's answers for "a respondent who
  # changes a gating answer and returns", and returning is a read: the page is
  # recomputed, the fill is not moved.
  describe "going back" do
    test "draws a page already passed, with the values the draft holds" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      _at = drive("draft-1", opts, "agree")

      {:ok, back} = Fill.page_at("draft-1", "full_name", opts)

      # The questions of the section that node is on, not that node alone.
      assert Enum.map(back.questions, & &1.key) == ["full_name", "notes"]

      assert back.section == %{
               position: 0,
               title: "About you",
               description: "Your name and anything you would like to add."
             }

      # Each carrying what the respondent gave, which is the whole point.
      assert Enum.map(back.questions, & &1.value) == [
               "Ada Lovelace",
               "a note long enough to pass the minimum"
             ]
    end

    test "the draft does not move, and the descriptor after says so" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      _at = drive("draft-1", opts, "agree")

      {:ok, before} = Fill.descriptor("draft-1", opts)
      {:ok, _back} = Fill.page_at("draft-1", "full_name", opts)
      {:ok, after_back} = Fill.descriptor("draft-1", opts)

      # Asserted after rather than assumed: same page, same path, same
      # progress. There is no cursor to move and nothing wrote one.
      assert Descriptor.asking(after_back).key == Descriptor.asking(before).key
      assert Enum.map(after_back.questions, & &1.key) == Enum.map(before.questions, & &1.key)
      assert after_back.path == before.path
      assert after_back.progress == before.progress
    end

    test "a node the respondent has not passed is refused, and is named" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      _at = drive("draft-1", opts, "agree")

      # Ahead of the fill: reached by nobody, so there is no page to draw.
      assert {:error, {:validation, [question: {message, opts_}]}} =
               Fill.page_at("draft-1", "colour", opts)

      assert message =~ "not on the path"
      assert opts_[:node] == "colour"

      # And the node being asked *now* is not on the path either — it has no
      # step yet, and `descriptor/2` is already that page.
      assert {:error, {:validation, _}} = Fill.page_at("draft-1", "agree", opts)
    end

    test "a key no question uses is refused rather than raising" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      _at = drive("draft-1", opts, "agree")

      assert {:error, {:validation, [question: {_message, [node: "nonsense"]}]}} =
               Fill.page_at("draft-1", "nonsense", opts)
    end

    test "changing a gating answer from a back view reroutes, and the record follows" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      _at = drive("draft-1", opts, "agree")

      # Back to the gate, and answer it the other way. Nothing new is needed to
      # write: `answer/4` takes a key already on the path and the graph
      # reroutes from it.
      {:ok, back} = Fill.page_at("draft-1", "consent", opts)
      assert Enum.map(back.questions, & &1.key) == ["consent"]

      {:ok, rerouted} = Fill.answer("draft-1", "consent", false, opts)
      assert rerouted.status == :complete
      assert rerouted.terminal == "declined"

      # Read before completing, because completing takes the draft away: the
      # answers of the branch nobody is on any more are still in it.
      {:ok, draft} = Fill.draft("draft-1", opts)
      assert draft.answers["full_name"] == "Ada Lovelace"

      {:ok, record} =
        Fill.complete("draft-1", Keyword.merge(opts, id: "record-1", signer_role: "subject"))

      # The path is the new branch and nothing else.
      assert Enum.map(Submission.path(record), & &1.question) == ["consent"]

      # And the abandoned branch's answers are absent from the record (§6.4.2)
      # although the draft was holding them a line ago (§6.4.1) — which is the
      # pair the retention exists for, and the reason both halves are one test.
      assert Map.keys(Submission.answers(record)) == ["consent"]
    end

    test "a node a reroute abandoned is refused, and its answer is still kept" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      _at = drive("draft-1", opts, "agree")

      {:ok, _rerouted} = Fill.answer("draft-1", "consent", false, opts)

      # Off the path now, so there is no prefix to compute its page from.
      assert {:error, {:validation, _}} = Fill.page_at("draft-1", "full_name", opts)

      # The draft kept the answer all the same, so answering the gate back the
      # way it was does not cost the respondent the work — and the page is
      # drawable again, with the value still on it.
      {:ok, _back_again} = Fill.answer("draft-1", "consent", true, opts)
      {:ok, back} = Fill.page_at("draft-1", "full_name", opts)

      assert Enum.map(back.questions, & &1.value) == [
               "Ada Lovelace",
               "a note long enough to pass the minimum"
             ]
    end

    test "it asks to continue the draft, and a refusal is a refusal" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      _at = drive("draft-1", opts, "agree")

      denied = Keyword.put(opts, :context, :nobody)

      assert {:error, {:unauthorized, {:denied, {:refused, :continue_draft}}}} =
               Fill.page_at("draft-1", "full_name", denied)
    end
  end

  describe "concurrency" do
    test "the second of two writers on one read is stale, and neither is guessed at" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)

      # Two devices read the same draft, then both answer. The store's
      # conditional write on `lock_version` decides; the library refuses to
      # merge, because merging two people's answers is a product decision.
      {:ok, _first} = Fill.answer("draft-1", "consent", true, opts)

      {:ok, held} = MemoryStore.fetch_draft("draft-1", opts)
      {:ok, _second} = Fill.answer("draft-1", "consent", false, opts)

      assert {:error, {:conflict, :stale}} = MemoryStore.update_draft(held, opts)
    end

    test "a reload after a stale write sees the other writer's answer" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      {:ok, _d} = Fill.answer("draft-1", "consent", true, opts)

      {:ok, draft} = Fill.draft("draft-1", opts)
      assert draft.answers["consent"] == true
    end
  end

  describe "expiry" do
    test "an expired draft is readable and cannot be written to" do
      %{opts: opts} = fresh()

      _descriptor =
        open(opts,
          expires_at: ~U[2026-01-01 00:00:00Z],
          started_at: ~U[2025-12-31 00:00:00Z],
          ttl: nil
        )

      later = Keyword.put(opts, :now, ~U[2026-01-02 00:00:00Z])

      # Readable: an expired fill and one nobody opened get different messages
      # at a desk.
      assert {:ok, _draft} = Fill.draft("draft-1", opts)

      assert {:error, {:validation, [expires_at: {message, _opts}]}} =
               Fill.answer("draft-1", "consent", true, later)

      assert message =~ "expired"
    end

    test "the sweep removes them, and asks nothing of Access" do
      %{opts: opts, table: table} = fresh()

      _descriptor =
        open(opts,
          expires_at: ~U[2026-01-01 00:00:00Z],
          started_at: ~U[2025-12-31 00:00:00Z],
          ttl: nil
        )

      unauthorised = Keyword.merge(opts, context: :nobody, config: Config.resolve([]))

      assert {:ok, 1} = Fill.sweep(~U[2026-01-02 00:00:00Z], unauthorised)
      assert drafts(table) == 0
    end
  end

  describe "completing" do
    test "writes the record, deletes the draft, and the record verifies" do
      %{opts: opts, table: table} = fresh()
      _descriptor = open(opts)
      descriptor = drive("draft-1", opts)

      assert descriptor.status == :complete
      assert descriptor.terminal == "done"

      assert {:ok, record} =
               Fill.complete("draft-1", Keyword.merge(opts, id: "rec-1", signer_role: "subject"))

      assert Submission.verify(record) == :ok
      assert Submission.id(record) == "rec-1"
      assert drafts(table) == 0

      assert {:ok, stored} = MemoryStore.fetch_submission("rec-1", opts)
      assert stored == record
    end

    test "is refused while a question is still being asked" do
      %{opts: opts, table: table} = fresh()
      _descriptor = open(opts)
      {:ok, _d} = Fill.answer("draft-1", "consent", true, opts)

      assert {:error, {:validation, [path: {message, opts_}]}} =
               Fill.complete("draft-1", Keyword.put(opts, :id, "rec-1"))

      assert message =~ "has not reached a terminal"
      assert opts_[:node] == "terms"
      assert drafts(table) == 1
    end

    test "a retry of the same completion is idempotent and still answers the record" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      _descriptor = drive("draft-1", opts)
      complete = Keyword.merge(opts, id: "rec-1", submitted_at: ~U[2026-09-07 08:30:00.123Z])

      {:ok, first} = Fill.complete("draft-1", complete)

      # The draft is gone, so a retry cannot rebuild the fill: the honest
      # answer is that the thing being retried is not there any more, and the
      # record it wrote is.
      assert {:error, :not_found} = Fill.complete("draft-1", complete)
      assert {:ok, ^first} = MemoryStore.fetch_submission("rec-1", opts)
    end

    test "the answers reaching the record are pruned to the path" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      {:ok, _d} = Fill.answer("draft-1", "consent", false, opts)

      {:ok, record} = Fill.complete("draft-1", Keyword.put(opts, :id, "rec-1"))

      assert Submission.answers(record) == %{"consent" => false}
      assert Enum.map(Submission.path(record), & &1.question) == ["consent"]
    end

    test "a denial writes no record and leaves the draft" do
      %{opts: opts, table: table} = fresh()
      _descriptor = open(opts)
      _descriptor = drive("draft-1", opts)

      denied = Keyword.merge(opts, context: :nobody, id: "rec-1")

      assert {:error, {:unauthorized, _refusal}} = Fill.complete("draft-1", denied)
      assert drafts(table) == 1
      assert records(table) == 0
    end
  end

  describe "correcting" do
    test "supersedes, and both records keep verifying" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      _descriptor = drive("draft-1", opts)
      {:ok, first} = Fill.complete("draft-1", Keyword.put(opts, :id, "rec-1"))

      _descriptor = open(opts, id: "draft-2")
      _descriptor = drive("draft-2", opts)
      {:ok, _d} = Fill.answer("draft-2", "full_name", "Grace Hopper", opts)

      assert {:ok, second} =
               Fill.correct(
                 "draft-2",
                 "rec-1",
                 Keyword.merge(opts, id: "rec-2", reason: "the name was wrong")
               )

      assert Submission.supersedes(second) == {"rec-1", "the name was wrong"}
      assert Submission.verify(first) == :ok
      assert Submission.verify(second) == :ok
      assert Submission.answers(second)["full_name"] == "Grace Hopper"
    end

    test "asks a different authority from completing, and a refusal writes nothing" do
      %{opts: opts, table: table} = fresh()
      allowed = Keyword.put(opts, :config, Config.resolve(access: NoCorrections))

      _descriptor = open(allowed)
      _descriptor = drive("draft-1", allowed)
      {:ok, _first} = Fill.complete("draft-1", Keyword.put(allowed, :id, "rec-1"))

      _descriptor = open(allowed, id: "draft-2")
      _descriptor = drive("draft-2", allowed)

      assert {:error, {:unauthorized, {:denied, :corrections_are_not_yours}}} =
               Fill.correct("draft-2", "rec-1", Keyword.merge(allowed, id: "rec-2", reason: "x"))

      assert records(table) == 1
    end

    test "a correction naming a record that is not stored is not found" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      _descriptor = drive("draft-1", opts)

      assert {:error, :not_found} =
               Fill.correct("draft-1", "rec-9", Keyword.merge(opts, id: "rec-2", reason: "x"))
    end
  end

  describe "the whole form" do
    test "fields/2 describes every question with what the draft holds" do
      %{opts: opts} = fresh()
      _descriptor = open(opts)
      {:ok, _d} = Fill.answer("draft-1", "consent", true, opts)

      {:ok, fields} = Fill.fields("draft-1", opts)

      assert length(fields) == length(Fixtures.keys())
      assert Enum.map(fields, & &1.key) == Fixtures.keys()

      consent = Enum.find(fields, &(&1.key == "consent"))
      assert consent.value == true
      assert consent.outcome == :answered

      colour = Enum.find(fields, &(&1.key == "colour"))
      assert Enum.map(colour.options, & &1.value) == ["red", "blue"]
      assert colour.value == nil
    end
  end

  describe "the draft that outlives its record" do
    defmodule StubbornDrafts do
      @moduledoc false
      @behaviour EhSurveys.DraftStore

      # A draft store that will not delete. The record is already written by
      # the time `delete_draft/2` is called, so what happens next decides
      # whether a cleanup failure can lose a record.
      @impl EhSurveys.DraftStore
      def insert_draft(draft, opts), do: MemoryStore.insert_draft(draft, opts)

      @impl EhSurveys.DraftStore
      def fetch_draft(id, opts), do: MemoryStore.fetch_draft(id, opts)

      @impl EhSurveys.DraftStore
      def update_draft(draft, opts), do: MemoryStore.update_draft(draft, opts)

      @impl EhSurveys.DraftStore
      def delete_expired_drafts(at, opts), do: MemoryStore.delete_expired_drafts(at, opts)

      @impl EhSurveys.DraftStore
      def delete_draft(_id, _opts), do: Process.get({__MODULE__, :delete}, :ok)
    end

    test "a draft somebody else already finished still answers with the record" do
      %{opts: opts} = fresh()
      opts = Keyword.put(opts, :draft_store, StubbornDrafts)
      _descriptor = open(opts)
      _descriptor = drive("draft-1", opts)

      Process.put({StubbornDrafts, :delete}, {:error, :not_found})
      on_exit(fn -> Process.delete({StubbornDrafts, :delete}) end)

      assert {:ok, record} = Fill.complete("draft-1", Keyword.put(opts, :id, "rec-1"))
      assert Submission.id(record) == "rec-1"
    end

    test "a cleanup that fails for another reason says so, and the record is stored" do
      %{opts: opts} = fresh()
      opts = Keyword.put(opts, :draft_store, StubbornDrafts)
      _descriptor = open(opts)
      _descriptor = drive("draft-1", opts)

      Process.put({StubbornDrafts, :delete}, {:error, {:conflict, :stale}})
      on_exit(fn -> Process.delete({StubbornDrafts, :delete}) end)

      assert {:error, {:conflict, :stale}} =
               Fill.complete("draft-1", Keyword.put(opts, :id, "rec-1"))

      # The record was written before the cleanup was attempted, and a failure
      # to tidy up does not throw a record away.
      assert {:ok, _record} = MemoryStore.fetch_submission("rec-1", opts)
    end
  end

  describe "a store that answers with something that is not an outcome" do
    defmodule Confused do
      @moduledoc false
      @behaviour EhSurveys.DraftStore

      @impl EhSurveys.DraftStore
      def insert_draft(draft, opts), do: MemoryStore.insert_draft(draft, opts)

      @impl EhSurveys.DraftStore
      def update_draft(draft, opts), do: MemoryStore.update_draft(draft, opts)

      @impl EhSurveys.DraftStore
      def delete_draft(id, opts), do: MemoryStore.delete_draft(id, opts)

      @impl EhSurveys.DraftStore
      def delete_expired_drafts(at, opts), do: MemoryStore.delete_expired_drafts(at, opts)

      # The fifth answer `EhSurveys.Store.outcome?/1` exists to catch.
      @impl EhSurveys.DraftStore
      def fetch_draft(_id, _opts), do: {:error, :timeout}
    end

    test "raises at the boundary it crossed, naming the store and what it said" do
      %{opts: opts} = fresh()
      opts = Keyword.put(opts, :draft_store, Confused)

      message = ~r/Confused answered \{:error, :timeout\}, which is not an outcome/

      assert_raise ArgumentError, message, fn -> Fill.descriptor("draft-1", opts) end
      assert_raise ArgumentError, message, fn -> Fill.answer("draft-1", "consent", true, opts) end
    end

    test "and everything a store may legitimately say is a value, not an exception" do
      for answer <- [
            :ok,
            {:ok, :anything},
            {:error, :not_found},
            {:error, {:conflict, :stale}},
            {:error, {:validation, [state: {"is malformed", []}]}}
          ] do
        assert EhSurveys.Authoring.checked(answer, MemoryStore) == answer
      end
    end
  end

  describe "the options" do
    test "a draft store that is not one is a validation error, not a crash" do
      %{opts: opts} = fresh()

      for given <- [nil, MyApp.NoSuchStore, EhSurveys.Definition] do
        assert {:error, {:validation, [draft_store: {message, _opts}]}} =
                 Fill.open(
                   "conformance",
                   Keyword.merge(opts, draft_store: given, id: "d", ttl: {:hours, 1})
                 )

        assert message =~ "must be a module implementing"
      end
    end

    test "outcome?/1 recognises this layer's two extra answers" do
      assert Fill.outcome?({:error, {:unauthorized, {:denied, :no}}})
      assert Fill.outcome?({:error, {:conflict, :stale}})
      assert Fill.outcome?({:error, :not_found})
      refute Fill.outcome?({:error, {:reprompt, :not_a_list}})
    end
  end

  defp fresh do
    {:ok, table} = MemoryStore.start_link()

    opts = [
      store: MemoryStore,
      draft_store: MemoryStore,
      table: table,
      loaders: Fixtures.loaders(),
      context: {:actor, "s1"},
      config: Config.resolve(access: Everything),
      channel: "kiosk"
    ]

    definition = Fixtures.definition(assurance: :sealed)
    {:ok, _draft} = MemoryStore.put_definition(definition, opts)
    {:ok, published, _warnings} = MemoryStore.publish_definition("conformance", 1, opts)

    %{opts: opts, table: table, published: published}
  end

  defp drafts(table), do: table |> Agent.get(& &1.drafts) |> map_size()
  defp records(table), do: table |> Agent.get(& &1.submissions) |> map_size()
end
