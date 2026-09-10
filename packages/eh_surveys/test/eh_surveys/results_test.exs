defmodule EhSurveys.ResultsTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Access
  alias EhSurveys.Config
  alias EhSurveys.Definition
  alias EhSurveys.Erasure
  alias EhSurveys.Grant
  alias EhSurveys.MemoryStore
  alias EhSurveys.Results
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Submission

  doctest Results
  doctest Results.Page
  doctest Results.Summary
  doctest Results.Tally
  doctest Results.Tally.Question

  defmodule Reader do
    @moduledoc false
    @behaviour Access

    # A reader whose grant is whatever the context says, so one test can be a
    # scoped tenant and the next an unscoped operator without a second adapter.
    @impl Access
    def authorize({_action, _reference}, {:reader, attrs}) do
      Grant.new(Keyword.put_new(attrs, :identity_method, "operator_witnessed"))
    end

    def authorize({action, _reference}, _context), do: {:error, {:refused, action}}
  end

  defmodule Filler do
    @moduledoc false
    @behaviour Access

    # Grants everything except reading, which is what both shipped adapters do
    # and what a host that never configured reads gets.
    @impl Access
    def authorize({:read, _reference}, _context), do: {:error, :reads_are_not_yours}

    def authorize({_action, _reference}, _context) do
      Grant.new(identity_method: "operator_witnessed", subject_ref: "subject-1")
    end
  end

  # Every adapter and every store this suite needs, defined here rather than
  # beside the test that uses one: a module defined inside a `describe` block
  # is aliased only for what follows it lexically, so a test above it would
  # name `Elixir.Recording` and be told there is no such adapter.
  defmodule Recording do
    @moduledoc false
    @behaviour Access

    @impl Access
    def authorize({action, reference}, owner) do
      send(owner, {:asked, action, reference})

      Grant.new(
        identity_method: "staff_sso",
        operator_ref: "staff_7",
        scope: %{"tenant" => "acme", "site" => 3}
      )
    end
  end

  defmodule Halting do
    @moduledoc false
    @behaviour EhSurveys.Store

    # Answers the first page and refuses the second, which is the only failure
    # a stream can meet after authorisation and the filters are settled.
    @impl EhSurveys.Store
    def list_submissions(%{after: nil} = filters, opts),
      do: MemoryStore.list_submissions(filters, opts)

    def list_submissions(_filters, _opts), do: {:error, {:conflict, :stale}}

    @impl EhSurveys.Store
    def list_answers(filters, opts), do: MemoryStore.list_answers(filters, opts)

    @impl EhSurveys.Store
    def tally(filters, opts), do: MemoryStore.tally(filters, opts)

    @impl EhSurveys.Store
    def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)

    @impl EhSurveys.Store
    def fetch_definition(slug, version, opts),
      do: MemoryStore.fetch_definition(slug, version, opts)

    @impl EhSurveys.Store
    def fetch_published_definition(slug, opts),
      do: MemoryStore.fetch_published_definition(slug, opts)

    @impl EhSurveys.Store
    def publish_definition(slug, version, opts),
      do: MemoryStore.publish_definition(slug, version, opts)

    @impl EhSurveys.Store
    def delete_definition(slug, version, opts),
      do: MemoryStore.delete_definition(slug, version, opts)

    @impl EhSurveys.Store
    def put_submission(record, opts), do: MemoryStore.put_submission(record, opts)

    @impl EhSurveys.Store
    def fetch_submission(id, opts), do: MemoryStore.fetch_submission(id, opts)

    @impl EhSurveys.Store
    def fetch_successor(id, opts), do: MemoryStore.fetch_successor(id, opts)

    @impl EhSurveys.Store
    def withdraw_submission(id, opts), do: MemoryStore.withdraw_submission(id, opts)

    @impl EhSurveys.Store
    def erase_submission(id, tombstone, opts),
      do: MemoryStore.erase_submission(id, tombstone, opts)

    @impl EhSurveys.Store
    def fetch_tombstone(id, opts), do: MemoryStore.fetch_tombstone(id, opts)

    @impl EhSurveys.Store
    def put_timestamp(timestamp, opts), do: MemoryStore.put_timestamp(timestamp, opts)

    @impl EhSurveys.Store
    def list_timestamps(id, opts), do: MemoryStore.list_timestamps(id, opts)

    @impl EhSurveys.Store
    def list_unstamped(after_id, limit, opts),
      do: MemoryStore.list_unstamped(after_id, limit, opts)

    @impl EhSurveys.Store
    def list_seals(after_id, limit, opts), do: MemoryStore.list_seals(after_id, limit, opts)

    @impl EhSurveys.Store
    def list_references(kind, after_ref, limit, opts),
      do: MemoryStore.list_references(kind, after_ref, limit, opts)
  end

  defmodule Confused do
    @moduledoc false

    def put_definition(_definition, _opts), do: {:error, :timeout}
    def list_submissions(_filters, _opts), do: {:error, :timeout}
  end

  defmodule Wrong do
    @moduledoc false

    def put_definition(_definition, _opts), do: :ok
    def list_submissions(_filters, _opts), do: {:ok, :everything}
    def list_answers(_filters, _opts), do: {:ok, [%{question_key: "colour"}]}
    def tally(_filters, _opts), do: {:ok, %{counted: 3}}
  end

  defmodule Holding do
    @moduledoc false

    # Hands back whatever record the options carry, which is how a read meets
    # a record no store could have written.
    def put_definition(_definition, _opts), do: :ok
    def fetch_submission(_id, opts), do: {:ok, Keyword.fetch!(opts, :record)}
  end

  defmodule Refusing do
    @moduledoc false

    # Answers a read with a refusal rather than a page. Every read has to carry
    # one back as a value: a report that stopped at the first refused page and
    # said nothing would be indistinguishable from an empty result.
    def put_definition(_definition, _opts), do: :ok
    def list_submissions(_filters, _opts), do: {:error, {:conflict, :stale}}
    def list_answers(_filters, _opts), do: {:error, {:conflict, :stale}}
    def tally(_filters, _opts), do: {:error, {:conflict, :stale}}
  end

  defmodule Undeclared do
    @moduledoc false

    # Counts records against a definition version it will not then read back,
    # which is a store disagreeing with itself: the span says version 1 and
    # version 1 is not there.
    def put_definition(_definition, _opts), do: :ok

    def tally(_filters, _opts),
      do: {:ok, %{versions: [%{version: 1, submissions: 2}], outcomes: [], selections: []}}

    def fetch_definition(_slug, _version, _opts), do: {:error, :not_found}
  end

  @tenant %{"tenant" => "acme", "site" => 3}

  setup do
    {:ok, table} = MemoryStore.start_link()

    opts = [
      store: MemoryStore,
      table: table,
      loaders: Fixtures.loaders(),
      context: {:reader, [subject_ref: "reader-1", scope: @tenant]},
      config: Config.resolve(access: Reader)
    ]

    %{opts: opts}
  end

  # --- fixtures ---------------------------------------------------------------

  defp published!(opts, attrs \\ []) do
    definition = Fixtures.definition(attrs)
    {:ok, _draft} = MemoryStore.put_definition(definition, opts)

    {:ok, published, _warnings} =
      MemoryStore.publish_definition(definition.slug, definition.version, opts)

    published
  end

  defp at(seconds), do: DateTime.add(~U[2026-09-07 08:30:00.000000Z], seconds, :second)

  defp stored!(opts, definition, attrs) do
    id = Keyword.fetch!(attrs, :id)

    draft =
      Fixtures.draft(
        definition,
        Keyword.merge(
          [id: "draft_#{id}", scope: Keyword.get(attrs, :scope, @tenant)],
          Keyword.take(attrs, [:answers, :subject_ref])
        )
      )

    record =
      Fixtures.record(
        definition,
        Keyword.merge(
          [
            id: id,
            draft: draft,
            submitted_at: Keyword.fetch!(attrs, :at),
            received_at: Keyword.fetch!(attrs, :at)
          ],
          Keyword.take(attrs, [:ink])
        )
      )

    {:ok, stored} = MemoryStore.put_submission(record, opts)
    stored
  end

  defp corrected!(opts, definition, previous, id, reason) do
    draft = Fixtures.draft(definition, id: "draft_#{id}", answers: %{"rating" => 2})
    {:ok, traversal} = Fixtures.traverse(definition, draft)

    {:ok, correction} =
      Submission.correct(previous, draft,
        id: id,
        reason: reason,
        definition: definition,
        path: traversal.path,
        channel: "kiosk",
        identity_method: "operator_witnessed",
        signer_role: "subject",
        ink: %{"sign" => Fixtures.ink()},
        submitted_at: at(600),
        received_at: at(600),
        flow_version: "flow-v1"
      )

    {:ok, stored} = MemoryStore.put_submission(correction, opts)
    stored
  end

  defp ids(%Results.Page{} = page), do: Enum.map(page.rows, & &1.id)

  # --- pages ------------------------------------------------------------------

  describe "submissions/3" do
    test "answers a page ordered by submitted_at then id, with the version on every row", %{
      opts: opts
    } do
      definition = published!(opts)

      for {id, seconds} <- [{"b", 60}, {"a", 60}, {"c", 120}],
          do: stored!(opts, definition, id: id, at: at(seconds))

      assert {:ok, page} = Results.submissions("conformance", [], opts)

      assert ids(page) == ["a", "b", "c"], "the id breaks a tie in the moment"
      assert page.include == :current
      assert page.limit == 100
      assert page.versions == [1]
      assert page.next == nil
      assert Enum.all?(page.rows, &(&1.definition_version == 1))
      assert Enum.all?(page.rows, &(&1.definition_slug == "conformance"))
    end

    test "carries the record's own columns and none of its content", %{opts: opts} do
      definition = published!(opts)
      _record = stored!(opts, definition, id: "one", at: at(0))

      {:ok, %{rows: [row]}} = Results.submissions("conformance", [], opts)

      assert row.assurance == :sealed
      assert row.state == :complete
      assert row.channel == "kiosk"
      assert row.identity_method == "operator_witnessed"
      assert row.signer_role == "subject"
      assert row.subject_ref == "subject-1"
      assert row.operator_ref == "operator-1"
      assert row.device_ref == "device-1"
      assert row.scope == @tenant
      assert row.canon_version == "canon-v1"
      assert row.flow_version == "flow-v1"
      assert DateTime.compare(row.submitted_at, at(0)) == :eq

      # No answers, no path, no bytes, no digest: a page is columns, and the
      # bytes are for proving rather than for reading.
      refute Map.has_key?(row, :answers)
      refute Map.has_key?(row, :path)
      refute Map.has_key?(row, :signed_payload)
      refute Map.has_key?(row, :digest)
    end

    test "pages with an exclusive cursor, and the last page says it is the last", %{opts: opts} do
      definition = published!(opts)
      for n <- 1..5, do: stored!(opts, definition, id: "r-#{n}", at: at(n * 60))

      {:ok, first} = Results.submissions("conformance", [limit: 2], opts)
      assert ids(first) == ["r-1", "r-2"]
      assert Results.Page.more?(first)

      {:ok, second} = Results.submissions("conformance", [limit: 2, after: first.next], opts)
      assert ids(second) == ["r-3", "r-4"]

      {:ok, third} = Results.submissions("conformance", [limit: 2, after: second.next], opts)
      assert ids(third) == ["r-5"]
      refute Results.Page.more?(third), "and the last page says there is nothing after it"
    end

    test "a page that exactly exhausts the result says so, with no empty page after it", %{
      opts: opts
    } do
      # The read asks the store for one row more than the page, so `more?` is a
      # fact: a result that is an exact multiple of the limit does not cost a
      # trailing empty page, and a short page is not read as the end.
      definition = published!(opts)
      for n <- 1..2, do: stored!(opts, definition, id: "r-#{n}", at: at(n * 60))

      {:ok, full} = Results.submissions("conformance", [limit: 2], opts)

      assert ids(full) == ["r-1", "r-2"]
      refute Results.Page.more?(full)
      assert full.next == nil
    end

    test "a slug nobody answered is an empty page rather than a refusal", %{opts: opts} do
      _definition = published!(opts)

      assert {:ok, page} = Results.submissions("conformance", [], opts)
      assert page.rows == []
      assert page.versions == []
      assert page.next == nil
    end

    test "a slug that does not exist is an empty page too", %{opts: opts} do
      # The read is over records, and a definition nobody stored has none.
      # `:not_found` would be a claim about the definition, which this read
      # does not make.
      assert {:ok, page} = Results.submissions("nothing", [], opts)
      assert page.rows == []
    end
  end

  # --- supersession -----------------------------------------------------------

  describe "corrections" do
    setup %{opts: opts} do
      definition = published!(opts)
      original = stored!(opts, definition, id: "first", at: at(0))
      correction = corrected!(opts, definition, original, "second", "the rating was wrong")

      %{definition: definition, original: original, correction: correction}
    end

    test "the current record of a chain is what a page returns", %{opts: opts} do
      {:ok, page} = Results.submissions("conformance", [], opts)

      assert ids(page) == ["second"]
      assert page.include == :current
    end

    test "the chain comes back when it is asked for, and the page says so", %{opts: opts} do
      {:ok, page} = Results.submissions("conformance", [include: :superseded], opts)

      assert ids(page) == ["first", "second"]
      assert page.include == :superseded

      assert Enum.map(page.rows, & &1.superseded_by) == ["second", nil]
      assert Enum.map(page.rows, &Results.Summary.current?/1) == [false, true]
      assert Enum.map(page.rows, & &1.superseded_reason) == [nil, "the rating was wrong"]
    end

    test "a tally counts the chain once, and says which it counted", %{opts: opts} do
      {:ok, current} = Results.tally("conformance", [], opts)

      assert current.submissions == 1
      assert current.include == :current
      assert Results.Tally.question(current, "rating").answered == 1

      {:ok, chain} = Results.tally("conformance", [include: :superseded], opts)

      assert chain.submissions == 2
      assert chain.include == :superseded
      assert Results.Tally.question(chain, "rating").answered == 2
    end

    test "an answer page keys on the record, so a correction's answers are the current ones", %{
      opts: opts
    } do
      {:ok, page} = Results.answers("conformance", [keys: ["rating"]], opts)

      assert Enum.map(page.rows, &{&1.submission_id, &1.value}) == [{"second", 2}]
    end
  end

  # --- erasure ----------------------------------------------------------------

  describe "erasure" do
    test "an erased record is gone from every read", %{opts: opts} do
      definition = published!(opts, assurance: :plain, retention: nil)
      _record = stored!(opts, definition, id: "going", at: at(0))
      _staying = stored!(opts, definition, id: "staying", at: at(60))

      erasing = Keyword.put(opts, :context, {:reader, [subject_ref: "reader-1", scope: @tenant]})
      {:ok, _tombstone} = Erasure.execute("going", Keyword.put(erasing, :ground, "asked"))

      {:ok, page} = Results.submissions("conformance", [], opts)
      assert ids(page) == ["staying"]

      {:ok, answers} = Results.answers("conformance", [keys: ["rating"]], opts)
      assert Enum.map(answers.rows, & &1.submission_id) == ["staying"]

      {:ok, tally} = Results.tally("conformance", [], opts)
      assert tally.submissions == 1

      assert Results.submission("going", opts) == {:error, :not_found}
    end

    test "erasing a correction makes what it corrected current again", %{opts: opts} do
      definition = published!(opts, assurance: :plain, retention: nil)
      original = stored!(opts, definition, id: "kept", at: at(0))
      _correction = corrected!(opts, definition, original, "wrongly_filed", "a mistake")

      {:ok, before} = Results.submissions("conformance", [], opts)
      assert ids(before) == ["wrongly_filed"]

      {:ok, _tombstone} =
        Erasure.execute("wrongly_filed", Keyword.put(opts, :ground, "filed against the wrong case"))

      {:ok, after_erasure} = Results.submissions("conformance", [], opts)

      assert ids(after_erasure) == ["kept"],
             "the correction is gone, so what it corrected stands"

      assert Enum.map(after_erasure.rows, & &1.superseded_by) == [nil]
    end
  end

  # --- one record -------------------------------------------------------------

  describe "submission/2" do
    test "returns the record whole, with its order and its snapshot intact", %{opts: opts} do
      definition = published!(opts)
      _record = stored!(opts, definition, id: "whole", at: at(0))

      assert {:ok, record} = Results.submission("whole", opts)

      assert Submission.id(record) == "whole"
      assert Submission.answers(record)["symptoms"] == ["cough", "fever"]
      assert Submission.answers(record)["priorities"] == ["speed", "cost"]
      assert Enum.map(Submission.path(record), & &1.question) |> hd() == "consent"
      assert Submission.questions(record)["colour"]["label"] == "Favourite colour"
      assert Submission.verify(record) == :ok
    end

    test "an absent record is not found", %{opts: opts} do
      assert Results.submission("nothing", opts) == {:error, :not_found}
    end
  end

  # --- filters ----------------------------------------------------------------

  describe "filters" do
    setup %{opts: opts} do
      one = published!(opts)
      two = published!(opts, version: 2)

      _a = stored!(opts, one, id: "a", at: at(0))
      _b = stored!(opts, two, id: "b", at: at(3600), subject_ref: nil)

      _c =
        stored!(opts, one,
          id: "c",
          at: at(7200),
          answers: %{"age" => 21.0, "colour" => "blue", "agree" => true}
        )

      %{one: one, two: two}
    end

    test "select on the columns", %{opts: opts} do
      assert selects(opts, version: 2) == ["b"]
      assert selects(opts, submitted_from: at(3600)) == ["b", "c"]
      assert selects(opts, submitted_until: at(3600)) == ["a"]
      assert selects(opts, subject_ref: nil) == ["b"]
      assert selects(opts, subject_ref: "subject-1") == ["a", "c"]
      assert selects(opts, state: :complete) == ["a", "b", "c"]
      assert selects(opts, state: :withdrawn) == []
    end

    test "select on a typed answer, through the generated columns", %{opts: opts} do
      assert selects(opts, answers: [{"age", :gte, 30}]) == ["a", "b"]
      assert selects(opts, answers: [{"age", :lt, 30}]) == ["c"]
      assert selects(opts, answers: [{"agree", :eq, true}]) == ["c"]
      assert selects(opts, answers: [{"full_name", :eq, "Ada Lovelace"}]) == ["a", "b", "c"]
      assert selects(opts, answers: [{"seen_on", :gte, ~D[2026-09-07]}]) == ["a", "b", "c"]
      assert selects(opts, answers: [{"seen_on", :gt, ~D[2026-09-07]}]) == []
    end

    test "combine, and each one narrows", %{opts: opts} do
      assert selects(opts, version: 1, answers: [{"age", :gte, 30}]) == ["a"]
      assert selects(opts, subject_ref: "subject-1", answers: [{"agree", :eq, true}]) == ["c"]
    end

    test "a condition selects the records that answered otherwise, not the ones that did not", %{
      opts: opts
    } do
      assert selects(opts, answers: [{"colour", :ne, "red"}]) == ["c"]
    end

    test "a misspelt filter is a validation error rather than a wider read", %{opts: opts} do
      assert {:error, {:validation, [{:subjekt_ref, {message, values}}]}} =
               Results.submissions("conformance", [subjekt_ref: "subject-1"], opts)

      assert message =~ "is not a filter"
      assert values[:read] == :submissions
    end

    test "a malformed value is a validation error and never an exception", %{opts: opts} do
      for {filters, field} <- [
            {[version: "one"], :version},
            {[version: 0], :version},
            {[submitted_from: "yesterday"], :submitted_from},
            {[state: :pending], :state},
            {[include: :everything], :include},
            {[limit: 0], :limit},
            {[limit: 100_000], :limit},
            {[after: "s1"], :after},
            {[after: %{id: "s1"}], :after},
            {[answers: [{"age", :like, 3}]], :answers},
            {[answers: [{"age", :gt, true}]], :answers},
            {[answers: ["age > 3"]], :answers},
            {[answers: [{"Age", :gt, 3}]], :answers}
          ] do
        assert {:error, {:validation, errors}} =
                 Results.submissions("conformance", filters, opts),
               "#{inspect(filters)} was accepted"

        assert Keyword.has_key?(errors, field), "#{inspect(filters)} named #{inspect(errors)}"
      end
    end

    test "a range that runs backwards is refused rather than answered with nothing", %{opts: opts} do
      assert {:error, {:validation, [submitted_until: {message, []}]}} =
               Results.submissions(
                 "conformance",
                 [submitted_from: at(7200), submitted_until: at(0)],
                 opts
               )

      assert message =~ "selects nothing"
    end

    test "a filter that cannot mean anything for a read is refused there", %{opts: opts} do
      assert {:error, {:validation, [keys: _]}} =
               Results.submissions("conformance", [keys: ["colour"]], opts)

      assert {:error, {:validation, [limit: _]}} =
               Results.tally("conformance", [limit: 10], opts)

      assert {:error, {:validation, [after: _]}} =
               Results.tally("conformance", [after: %{submitted_at: at(0), id: "a"}], opts)

      # And is accepted by the read it does mean something for.
      assert {:ok, _page} = Results.answers("conformance", [keys: ["colour"]], opts)
      assert {:ok, _tally} = Results.tally("conformance", [keys: ["colour"]], opts)
    end

    test "a slug that is not a slug is a validation error", %{opts: opts} do
      assert {:error, {:validation, [slug: _]}} = Results.submissions("Intake Form", [], opts)
      assert {:error, {:validation, [slug: _]}} = Results.submissions(:intake, [], opts)
    end

    defp selects(opts, filters) do
      {:ok, page} = Results.submissions("conformance", filters, opts)
      Enum.map(page.rows, & &1.id)
    end
  end

  # --- answers ----------------------------------------------------------------

  describe "answers/3" do
    setup %{opts: opts} do
      definition = published!(opts)
      _one = stored!(opts, definition, id: "a", at: at(0))
      _two = stored!(opts, definition, id: "b", at: at(60))

      %{definition: definition}
    end

    test "is one row per answer, keyed and versioned, and carries no label", %{opts: opts} do
      {:ok, page} = Results.answers("conformance", [keys: ["age", "colour"]], opts)

      assert Enum.map(page.rows, &{&1.submission_id, &1.question_key, &1.value}) == [
               {"a", "age", 37.5},
               {"a", "colour", "red"},
               {"b", "age", 37.5},
               {"b", "colour", "red"}
             ]

      row = hd(page.rows)
      assert row.definition_version == 1
      assert row.question_type == "number"
      assert row.state == :complete
      refute Map.has_key?(row, :label)
      assert page.versions == [1]
    end

    test "pages over the whole ordering, so a record's answers can be split", %{opts: opts} do
      {:ok, first} = Results.answers("conformance", [keys: ["age", "colour"], limit: 1], opts)
      assert Enum.map(first.rows, & &1.question_key) == ["age"]
      assert first.next.question_key == "age"

      {:ok, second} =
        Results.answers("conformance", [keys: ["age", "colour"], limit: 3, after: first.next], opts)

      assert Enum.map(second.rows, &{&1.submission_id, &1.question_key}) == [
               {"a", "colour"},
               {"b", "age"},
               {"b", "colour"}
             ]
    end

    test "keys chooses the columns and answers chooses the records", %{opts: opts} do
      {:ok, page} =
        Results.answers(
          "conformance",
          [keys: ["colour"], answers: [{"age", :gte, 30}]],
          opts
        )

      assert Enum.map(page.rows, &{&1.submission_id, &1.question_key}) == [
               {"a", "colour"},
               {"b", "colour"}
             ]
    end

    test "an unanswered key contributes no row", %{opts: opts} do
      # `sign` is a signature: it solicits no answer, so there is no answer row
      # for it however the fill went (`canon-v1` §6.4.2).
      {:ok, page} = Results.answers("conformance", [keys: ["sign"]], opts)
      assert page.rows == []
    end
  end

  # --- the tally --------------------------------------------------------------

  describe "tally/3" do
    test "counts the matched records, per version and in total", %{opts: opts} do
      one = published!(opts)
      two = published!(opts, version: 2)

      _a = stored!(opts, one, id: "a", at: at(0))
      _b = stored!(opts, two, id: "b", at: at(60))
      _c = stored!(opts, two, id: "c", at: at(120))

      {:ok, tally} = Results.tally("conformance", [], opts)

      assert tally.submissions == 3
      assert tally.versions == [1, 2]

      assert tally.by_version == [
               %{version: 1, submissions: 1},
               %{version: 2, submissions: 2}
             ]
    end

    test "counts the five outcomes per key, and they sum to the matched total", %{opts: opts} do
      definition = published!(opts)
      _answered = stored!(opts, definition, id: "a", at: at(0))
      # A declined consent reaches its own terminal before the signature, so
      # there is no ink to record: `canon-v1` §6.6.4 makes ink and an answered
      # signature step a biconditional.
      _declined =
        stored!(opts, definition,
          id: "b",
          at: at(60),
          answers: %{"consent" => false},
          ink: %{}
        )

      {:ok, tally} = Results.tally("conformance", [], opts)

      assert tally.submissions == 2

      consent = Results.Tally.question(tally, "consent")
      assert consent.answered == 2
      assert consent.unpresented == 0

      terms = Results.Tally.question(tally, "terms")
      assert terms.presented == 1, "the statement is presented, which is its own outcome"

      assert terms.unpresented == 1,
             "the declined fill never reached it, which is a different finding from unanswered"

      for question <- tally.questions do
        assert Results.Tally.Question.reached(question) + question.unpresented ==
                 tally.submissions,
               "#{question.key} does not account for every matched record"
      end
    end

    test "counts each declared option, in the author's order, zeros included", %{opts: opts} do
      definition = published!(opts)
      _red = stored!(opts, definition, id: "a", at: at(0))
      _also_red = stored!(opts, definition, id: "b", at: at(60))

      {:ok, tally} = Results.tally("conformance", [], opts)

      colour = Results.Tally.question(tally, "colour")

      assert Enum.map(colour.options, &{&1.value, &1.selections}) == [
               {"red", 2},
               {"blue", 0}
             ]

      assert Enum.map(colour.options, & &1.versions) == [[1], [1]]
      refute Enum.any?(colour.options, &Map.has_key?(&1, :label))

      symptoms = Results.Tally.question(tally, "symptoms")

      assert Enum.map(symptoms.options, &{&1.value, &1.selections}) == [
               {"cough", 2},
               {"fever", 2},
               {"ache", 0}
             ]
    end

    test "a question with no declared options has none", %{opts: opts} do
      definition = published!(opts)
      _record = stored!(opts, definition, id: "a", at: at(0))

      {:ok, tally} = Results.tally("conformance", [], opts)

      assert Results.Tally.question(tally, "age").options == nil
      assert Results.Tally.question(tally, "full_name").options == nil
    end

    test "carries the versions and the types each key was declared with", %{opts: opts} do
      one = published!(opts)
      two = published!(opts, version: 2)

      _a = stored!(opts, one, id: "a", at: at(0))
      _b = stored!(opts, two, id: "b", at: at(60))

      {:ok, tally} = Results.tally("conformance", [], opts)

      colour = Results.Tally.question(tally, "colour")

      assert colour.versions == [1, 2], "the same key, asked by two versions"
      assert colour.types == ["select_one"]
      assert colour.answered == 2, "grouped by the key rather than by the version"
      refute Map.has_key?(colour, :label)
    end

    test "reports only the keys it was asked about", %{opts: opts} do
      definition = published!(opts)
      _record = stored!(opts, definition, id: "a", at: at(0))

      {:ok, tally} = Results.tally("conformance", [keys: ["colour", "age"]], opts)

      assert Enum.map(tally.questions, & &1.key) == ["age", "colour"]
    end

    test "an empty tally counts nothing rather than zero of something", %{opts: opts} do
      _definition = published!(opts)

      assert {:ok, tally} = Results.tally("conformance", [], opts)

      assert tally.submissions == 0
      assert tally.versions == []
      assert tally.by_version == []
      assert tally.questions == []
    end

    test "how many said yes is a filter and then a count", %{opts: opts} do
      definition = published!(opts)
      _yes = stored!(opts, definition, id: "a", at: at(0))
      _no = stored!(opts, definition, id: "b", at: at(60), answers: %{"agree" => true})

      {:ok, tally} = Results.tally("conformance", [answers: [{"agree", :eq, true}]], opts)

      assert tally.submissions == 1,
             "a boolean's split is a filtered count, not a statistic over a column"
    end
  end

  # --- streaming --------------------------------------------------------------

  describe "stream/3" do
    setup %{opts: opts} do
      definition = published!(opts)
      for n <- 1..7, do: stored!(opts, definition, id: "r-#{n}", at: at(n * 60))
      %{definition: definition}
    end

    test "yields every matching record, a page at a time", %{opts: opts} do
      assert {:ok, stream} = Results.stream("conformance", [limit: 2], opts)

      ids = stream |> Enum.map(& &1.id) |> Enum.sort()

      assert ids == Enum.sort(Enum.map(1..7, &"r-#{&1}"))
    end

    test "is lazy, so a caller taking two reads one page", %{opts: opts} do
      {:ok, stream} = Results.stream("conformance", [limit: 2], opts)

      assert stream |> Stream.map(& &1.id) |> Enum.take(2) == ["r-1", "r-2"]
    end

    test "yields answer rows when asked to", %{opts: opts} do
      {:ok, stream} =
        Results.stream(
          "conformance",
          [keys: ["colour"], limit: 3],
          Keyword.put(opts, :rows, :answers)
        )

      rows = Enum.to_list(stream)

      assert length(rows) == 7
      assert Enum.all?(rows, &(&1.question_key == "colour"))
    end

    test "asks for authorisation once, before the stream exists", %{opts: opts} do
      # A refusal is a value rather than an exception out of the first element,
      # which is the whole reason this returns `{:ok, stream}`.
      refused = Keyword.merge(opts, config: Config.resolve(access: Filler))

      assert {:error, {:unauthorized, {:denied, :reads_are_not_yours}}} =
               Results.stream("conformance", [], refused)
    end

    test "a malformed filter is refused before the stream exists", %{opts: opts} do
      assert {:error, {:validation, [limit: _]}} =
               Results.stream("conformance", [limit: -1], opts)

      assert {:error, {:validation, [rows: _]}} =
               Results.stream("conformance", [], Keyword.put(opts, :rows, :tally))
    end

    test "a store that refuses a page mid-export raises, carrying where it got to", %{opts: opts} do
      {:ok, stream} = Results.stream("conformance", [limit: 2], Keyword.put(opts, :store, Halting))

      error = assert_raise Results.Interrupted, fn -> Enum.to_list(stream) end

      assert error.slug == "conformance"
      assert error.error == {:conflict, :stale}
      assert error.cursor.id == "r-2", "the cursor is where the export can be resumed from"
      assert Exception.message(error) =~ "Resume by passing that cursor"
    end
  end

  # --- authorisation ----------------------------------------------------------

  describe "authorisation" do
    setup %{opts: opts} do
      definition = published!(opts)
      _record = stored!(opts, definition, id: "one", at: at(0))
      %{definition: definition}
    end

    test "every read asks, and a refusal reads nothing", %{opts: opts} do
      refused = Keyword.merge(opts, config: Config.resolve(access: Filler))
      denial = {:error, {:unauthorized, {:denied, :reads_are_not_yours}}}

      assert Results.submissions("conformance", [], refused) == denial
      assert Results.answers("conformance", [], refused) == denial
      assert Results.tally("conformance", [], refused) == denial
      assert Results.submission("one", refused) == denial
      assert Results.stream("conformance", [], refused) == denial
    end

    test "with no adapter configured, every read is refused", %{opts: opts} do
      closed = Keyword.merge(opts, config: Config.resolve([]))

      assert Results.submissions("conformance", [], closed) ==
               {:error, {:unauthorized, {:denied, :no_access_implementation_is_configured}}}
    end

    test "a page names the slug and one record names the id", %{opts: opts} do
      asking = Keyword.merge(opts, config: Config.resolve(access: Recording), context: self())

      {:ok, _page} = Results.submissions("conformance", [], asking)
      {:ok, _tally} = Results.tally("conformance", [], asking)
      {:ok, _record} = Results.submission("one", asking)

      assert drain([]) == [
               {:read, "conformance"},
               {:read, "conformance"},
               {:read, "one"}
             ]
    end

    test "the context is the host's and is never inspected", %{opts: opts} do
      # An opaque term the library has no clause for, which is the property
      # `EhSurveys.Access` promises.
      opaque = Keyword.put(opts, :context, {:reader, [subject_ref: "reader-1", scope: @tenant]})

      assert {:ok, _page} = Results.submissions("conformance", [], opaque)
    end
  end

  defp drain(acc) do
    receive do
      {:asked, action, reference} -> drain([{action, reference} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  # --- scope ------------------------------------------------------------------

  describe "scope isolation" do
    setup %{opts: opts} do
      definition = published!(opts, assurance: :plain, retention: nil)

      _ours = stored!(opts, definition, id: "ours", at: at(0))
      _theirs = stored!(opts, definition, id: "theirs", at: at(60), scope: %{"tenant" => "other"})
      _none = stored!(opts, definition, id: "none", at: at(120), scope: nil)

      %{definition: definition}
    end

    defp reading(opts, attrs), do: Keyword.put(opts, :context, {:reader, attrs})

    test "a scoped grant reads its own scope, on every read", %{opts: opts} do
      ours = reading(opts, scope: @tenant)

      assert selects(ours, []) == ["ours"]
      assert {:ok, %{submissions: 1}} = Results.tally("conformance", [], ours)
      assert {:ok, %{rows: rows}} = Results.answers("conformance", [keys: ["age"]], ours)
      assert Enum.map(rows, & &1.submission_id) == ["ours"]

      {:ok, stream} = Results.stream("conformance", [], ours)
      assert Enum.map(Enum.to_list(stream), & &1.id) == ["ours"]
    end

    test "a record outside the scope is not found, not forbidden", %{opts: opts} do
      ours = reading(opts, scope: @tenant)

      assert {:ok, _record} = Results.submission("ours", ours)

      assert Results.submission("theirs", ours) == {:error, :not_found},
             "saying anything else would disclose that a record with that id exists"

      assert Results.submission("none", ours) == {:error, :not_found}
    end

    test "an unscoped grant reads the records that carry no scope", %{opts: opts} do
      nobody = reading(opts, [])

      assert selects(nobody, []) == ["none"]
      assert {:ok, _record} = Results.submission("none", nobody)
      assert Results.submission("ours", nobody) == {:error, :not_found}
    end

    test "an unscoped grant may read across every scope, and has to say so", %{opts: opts} do
      nobody = reading(opts, [])

      assert selects(nobody, scope: :any) == ["ours", "theirs", "none"]
      assert {:ok, %{submissions: 3}} = Results.tally("conformance", [scope: :any], nobody)
      assert {:ok, _record} = Results.submission("theirs", Keyword.put(nobody, :scope, :any))
    end

    test "an unscoped grant may name one scope", %{opts: opts} do
      nobody = reading(opts, [])

      assert selects(nobody, scope: %{"tenant" => "other"}) == ["theirs"]
      assert selects(nobody, scope: nil) == ["none"]
    end

    test "a scoped grant cannot widen what the host narrowed", %{opts: opts} do
      ours = reading(opts, scope: @tenant)

      for filters <- [[scope: :any], [scope: %{"tenant" => "other"}], [scope: nil]] do
        assert {:error, {:validation, [scope: {message, []}]}} =
                 Results.submissions("conformance", filters, ours)

        assert message =~ "is fixed by the grant"
      end

      assert {:error, {:validation, [scope: _]}} =
               Results.submission("ours", Keyword.put(ours, :scope, :any))
    end

    test "a scope that is not data is a validation error", %{opts: opts} do
      nobody = reading(opts, [])

      assert {:error, {:validation, [scope: _]}} =
               Results.submissions("conformance", [scope: %{"pid" => self()}], nobody)

      assert {:error, {:validation, [scope: _]}} =
               Results.submissions("conformance", [scope: "acme"], nobody)
    end
  end

  # --- the store's contract ---------------------------------------------------

  describe "a store that misbehaves" do
    test "an answer outside the four outcomes raises where it happened", %{opts: opts} do
      error =
        assert_raise ArgumentError, fn ->
          Results.submissions("conformance", [], Keyword.put(opts, :store, Confused))
        end

      assert error.message =~ "is not an outcome of EhSurveys.Store"
    end

    test "a page of the wrong thing raises, naming what was expected", %{opts: opts} do
      error =
        assert_raise ArgumentError, fn ->
          Results.answers("conformance", [], Keyword.put(opts, :store, Wrong))
        end

      assert error.message =~ "EhSurveys.Results.Answer"
    end

    test "counts of the wrong shape raise", %{opts: opts} do
      error =
        assert_raise ArgumentError, fn ->
          Results.tally("conformance", [], Keyword.put(opts, :store, Wrong))
        end

      assert error.message =~ "EhSurveys.Store.counts/0"
    end

    test "a refused page is a value, on every read", %{opts: opts} do
      refusing = Keyword.put(opts, :store, Refusing)
      refusal = {:error, {:conflict, :stale}}

      assert Results.submissions("conformance", [], refusing) == refusal
      assert Results.answers("conformance", [], refusing) == refusal
      assert Results.tally("conformance", [], refusing) == refusal
    end

    test "a page that is not a list raises, naming what was expected", %{opts: opts} do
      error =
        assert_raise ArgumentError, fn ->
          Results.submissions("conformance", [], Keyword.put(opts, :store, Wrong))
        end

      assert error.message =~ "EhSurveys.Results.Summary"
      assert error.message =~ ":everything"
    end

    test "a store that counts a version it will not read back carries the refusal", %{opts: opts} do
      assert Results.tally("conformance", [], Keyword.put(opts, :store, Undeclared)) ==
               {:error, :not_found}
    end

    test "a record whose scope is not data is a validation error on the read path", %{opts: opts} do
      definition = published!(opts)

      opaque =
        Fixtures.record(definition,
          id: "opaque",
          draft: Fixtures.draft(definition, id: "draft_opaque", scope: %{"pid" => self()})
        )

      # The store never accepted it — `EhSurveys.Store.Submission.to_rows/3`
      # refuses a scope that is not data — so this is a store handing back
      # something it could not have stored, and the read says so rather than
      # crashing while comparing scopes.
      holding =
        Keyword.merge(opts, store: Holding, record: opaque, config: Config.resolve(access: Reader))

      assert {:error, {:validation, [scope: _]}} = Results.submission("opaque", holding)
    end

    test "a module that is not a store is a validation error", %{opts: opts} do
      for given <- [nil, "MemoryStore", MyApp.NoSuchStore, Definition] do
        assert {:error, {:validation, [store: _]}} =
                 Results.submissions("conformance", [], Keyword.put(opts, :store, given))
      end
    end
  end
end
