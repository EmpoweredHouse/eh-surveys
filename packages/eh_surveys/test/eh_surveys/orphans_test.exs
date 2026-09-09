defmodule EhSurveys.OrphansTest do
  use ExUnit.Case, async: true

  alias EhSurveys.MemoryStore
  alias EhSurveys.Orphans
  alias EhSurveys.Orphans.Reference
  alias EhSurveys.Orphans.Report
  alias EhSurveys.References
  alias EhSurveys.Store.Conformance.Fixtures

  doctest Orphans
  doctest EhSurveys.Orphans.Reference
  doctest EhSurveys.Orphans.Report
  doctest References

  defmodule KnowsEverybody do
    @moduledoc false
    @behaviour References

    @impl References
    def resolve(_kind, refs, _opts), do: {:ok, refs}
  end

  defmodule KnowsNobody do
    @moduledoc false
    @behaviour References

    @impl References
    def resolve(_kind, _refs, _opts), do: {:ok, []}
  end

  defmodule Forgetful do
    @moduledoc false
    @behaviour References

    # The realistic shape: a host that still knows its staff and its devices,
    # and has deleted one person.
    @impl References
    def resolve(:subject, refs, _opts), do: {:ok, refs -- ["subject-gone"]}
    def resolve(_kind, refs, _opts), do: {:ok, refs}
  end

  defmodule Refuses do
    @moduledoc false
    @behaviour References

    @impl References
    def resolve(_kind, _refs, _opts), do: {:error, :the_directory_is_down}
  end

  defmodule Confused do
    @moduledoc false

    def resolve(_kind, _refs, _opts), do: :yes
  end

  describe "report/1" do
    test "resolves every reference and reports the ones that do not" do
      opts = stored(references: Forgetful)

      assert {:ok, %Report{} = report} = Orphans.report(opts)

      assert [%Reference{kind: :subject, ref: "subject-gone"} = orphan] = report.orphans
      assert orphan.submissions == 1
      assert orphan.drafts == 0
      refute Report.ok?(report)
      assert Report.rows(report) == 1
      assert Report.by_kind(report) == [subject: 1, operator: 0, device: 0]
    end

    test "a host that still knows everybody has no orphans" do
      opts = stored(references: KnowsEverybody)

      assert {:ok, report} = Orphans.report(opts)

      assert Report.ok?(report)
      assert report.checked > 0
    end

    test "counts references, not rows, and counts both tables" do
      opts = stored(references: KnowsNobody)

      assert {:ok, report} = Orphans.report(opts)

      subject = Enum.find(report.orphans, &(&1.kind == :subject and &1.ref == "subject-1"))

      # Two records and one draft carry it, and it is one reference to resolve.
      assert subject.submissions == 2
      assert subject.drafts == 1
      assert Enum.count(report.orphans, &(&1.ref == "subject-1")) == 1
    end

    test "only the kinds asked for" do
      opts = stored(references: KnowsNobody)

      assert {:ok, report} = Orphans.report(Keyword.put(opts, :kinds, [:device]))

      assert Enum.all?(report.orphans, &(&1.kind == :device))
      assert Report.by_kind(report) == [subject: 0, operator: 0, device: 1]
    end

    test "pages, and a page boundary changes nothing about the answer" do
      whole = Orphans.report(stored(references: KnowsNobody))
      paged = Orphans.report(stored(references: KnowsNobody) ++ [page: 1])

      assert {:ok, %Report{orphans: one}} = whole
      assert {:ok, %Report{orphans: other}} = paged
      assert Enum.sort_by(one, &{&1.kind, &1.ref}) == Enum.sort_by(other, &{&1.kind, &1.ref})
    end

    test "it reads no answer" do
      opts = stored(references: KnowsNobody)

      {:ok, report} = Orphans.report(opts)
      printed = inspect(report, limit: :infinity)

      for answer <- Map.values(Fixtures.answers()),
          is_binary(answer),
          String.length(answer) > 6 do
        refute printed =~ answer
      end
    end

    test "and it deletes nothing" do
      opts = stored(references: KnowsNobody)

      {:ok, _report} = Orphans.report(opts)

      assert {:ok, _still_there} = MemoryStore.fetch_submission("record-1", opts)
    end
  end

  describe "report/1 refusals" do
    test "an adapter that refuses abandons the report, carrying its reason" do
      # A partial orphan report read as a whole one is worse than no report.
      opts = stored(references: Refuses)

      assert {:error, {:validation, [references: {message, values}]}} = Orphans.report(opts)

      assert message =~ "could not resolve"
      assert values[:reason] == :the_directory_is_down
    end

    test "an adapter answering with something else is refused, not read" do
      opts = stored(references: Confused)

      assert {:error, {:validation, [references: {message, _values}]}} = Orphans.report(opts)

      assert message =~ "not an outcome of"
    end

    test "an adapter answering {:ok, something-that-is-not-references}" do
      defmodule Wrong do
        @moduledoc false
        def resolve(_kind, _refs, _opts), do: {:ok, %{known: []}}
      end

      opts = stored(references: Wrong)

      assert {:error, {:validation, [references: {message, _values}]}} = Orphans.report(opts)

      assert message =~ "a list of the"
    end

    test "a module that is not a reference adapter" do
      for given <- [nil, "Refs", MyApp.NoSuchAdapter, EhSurveys.Definition] do
        opts = stored(references: given)

        assert {:error, {:validation, [references: {message, _values}]}} = Orphans.report(opts)

        assert message =~ "must be a module implementing"
      end
    end

    test "a kind this library does not know, and a page that is not a count" do
      opts = stored(references: KnowsEverybody)

      assert {:error, {:validation, [kinds: _reason]}} =
               Orphans.report(Keyword.put(opts, :kinds, [:tenant]))

      assert {:error, {:validation, [kinds: _reason]}} =
               Orphans.report(Keyword.put(opts, :kinds, []))

      assert {:error, {:validation, [page: _reason]}} = Orphans.report(Keyword.put(opts, :page, 0))
    end

    test "a store that does not advance is a raise rather than a hang" do
      defmodule Stuck do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)

        def list_references(kind, _after, _limit, _opts) do
          {:ok, [%Reference{kind: kind, ref: "always-the-same"}]}
        end
      end

      assert_raise ArgumentError, ~r/strictly ascending/, fn ->
        Orphans.report(store: Stuck, references: KnowsNobody)
      end
    end

    test "a store that cannot list at all answers rather than raising" do
      defmodule Unreadable do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)
        def list_references(_kind, _after, _limit, _opts), do: {:error, {:conflict, :stale}}
      end

      assert Orphans.report(store: Unreadable, references: KnowsNobody) ==
               {:error, {:conflict, :stale}}
    end

    test "a store answering {:ok, something-that-is-not-a-list}" do
      defmodule NotAList do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)
        def list_references(_kind, _after, _limit, _opts), do: {:ok, %{}}
      end

      assert_raise ArgumentError, ~r/list of EhSurveys.Orphans.Reference/, fn ->
        Orphans.report(store: NotAList, references: KnowsNobody)
      end
    end

    test "a store answering with a fifth thing is named" do
      defmodule Fifth do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)
        def list_references(_kind, _after, _limit, _opts), do: :later
      end

      assert_raise ArgumentError, ~r/answered :later/, fn ->
        Orphans.report(store: Fifth, references: KnowsNobody)
      end
    end
  end

  # Two records under one subject, one record under another, and a draft — so
  # that "one entry per distinct reference, counted across both tables" is a
  # thing the assertions can tell apart.
  defp stored(overrides) do
    {:ok, table} = MemoryStore.start_link()
    opts = [store: MemoryStore, table: table, loaders: Fixtures.loaders()]

    definition = Fixtures.definition(slug: "referenced", assurance: :plain)
    {:ok, _draft} = MemoryStore.put_definition(definition, opts)
    {:ok, published, _warnings} = MemoryStore.publish_definition("referenced", 1, opts)

    for {id, subject} <- [
          {"record-1", "subject-1"},
          {"record-2", "subject-1"},
          {"record-3", "subject-gone"}
        ] do
      draft = Fixtures.draft(published, id: "draft-#{id}", subject_ref: subject)

      {:ok, _stored} =
        MemoryStore.put_submission(Fixtures.record(published, draft: draft, id: id), opts)
    end

    {:ok, _draft} =
      MemoryStore.insert_draft(Fixtures.draft(published, id: "live-draft"), opts)

    Keyword.merge(opts, overrides)
  end
end
