defmodule Mix.Tasks.EhSurveys.OrphansTest do
  use ExUnit.Case, async: false

  alias EhSurveys.MemoryStore
  alias EhSurveys.References
  alias EhSurveys.Store.Conformance.Fixtures

  defmodule Deployment do
    @moduledoc false
    @behaviour EhSurveys.Deployment

    @impl EhSurveys.Deployment
    def options, do: Process.get(:store_opts)
  end

  defmodule Forgetful do
    @moduledoc false
    @behaviour References

    @impl References
    def resolve(:subject, refs, _opts), do: {:ok, refs -- ["subject-gone"]}
    def resolve(_kind, refs, _opts), do: {:ok, refs}
  end

  defmodule KnowsEverybody do
    @moduledoc false
    @behaviour References

    @impl References
    def resolve(_kind, refs, _opts), do: {:ok, refs}
  end

  defmodule Refuses do
    @moduledoc false
    @behaviour References

    @impl References
    def resolve(_kind, _refs, _opts), do: {:error, :the_directory_is_down}
  end

  setup do
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(shell) end)

    {:ok, table} = MemoryStore.start_link()
    opts = [store: MemoryStore, table: table, loaders: Fixtures.loaders(), references: Forgetful]
    Process.put(:store_opts, opts)

    definition = Fixtures.definition(slug: "referenced", assurance: :plain)
    {:ok, _draft} = MemoryStore.put_definition(definition, opts)
    {:ok, published, _warnings} = MemoryStore.publish_definition("referenced", 1, opts)

    for {id, subject} <- [{"record-1", "subject-1"}, {"record-2", "subject-gone"}] do
      draft = Fixtures.draft(published, id: "draft-#{id}", subject_ref: subject)

      {:ok, _stored} =
        MemoryStore.put_submission(Fixtures.record(published, draft: draft, id: id), opts)
    end

    %{opts: opts}
  end

  test "prints the counts, the kinds and a line per orphan" do
    Mix.Tasks.EhSurveys.Orphans.run([inspect(Deployment)])

    assert_received {:mix_shell, :info, [summary]}
    assert summary =~ "reference(s)"
    assert summary =~ "subject 1"
    assert summary =~ "operator 0"

    assert_received {:mix_shell, :info, [line]}
    assert line =~ "subject  subject-gone"
    assert line =~ "1 record(s), 0 draft(s)"
  end

  test "an orphan is not by itself a failure, because an unlinking is one" do
    # ADR 0022: an orphan may be the intended outcome of an erasure request. A
    # check that went red forever after the first one is a check nobody keeps.
    assert Mix.Tasks.EhSurveys.Orphans.run([inspect(Deployment)]) == :ok
  end

  test "--strict is for a host that treats any orphan as a defect" do
    assert_raise Mix.Error, ~r/1 reference\(s\) no longer resolve/, fn ->
      Mix.Tasks.EhSurveys.Orphans.run([inspect(Deployment), "--strict"])
    end
  end

  test "--strict passes when everything resolves", %{opts: opts} do
    Process.put(:store_opts, Keyword.put(opts, :references, KnowsEverybody))

    assert Mix.Tasks.EhSurveys.Orphans.run([inspect(Deployment), "--strict"]) == :ok
  end

  test "--kind narrows the sweep, and an unknown one is a sentence" do
    Mix.Tasks.EhSurveys.Orphans.run([inspect(Deployment), "--kind", "device"])

    assert_received {:mix_shell, :info, [summary]}
    assert summary =~ "subject 0"

    assert_raise Mix.Error, ~r/--kind must be one of/, fn ->
      Mix.Tasks.EhSurveys.Orphans.run([inspect(Deployment), "--kind", "tenant"])
    end
  end

  test "a report that could not be produced fails rather than printing a gap", %{opts: opts} do
    Process.put(:store_opts, Keyword.put(opts, :references, Refuses))

    assert_raise Mix.Error, ~r/The report could not be produced.*the_directory_is_down/, fn ->
      Mix.Tasks.EhSurveys.Orphans.run([inspect(Deployment)])
    end

    refute_received {:mix_shell, :info, _output}
  end

  test "bad arguments fail clearly" do
    for args <- [[], ["A", "B"], ["NoSuchDeploymentModule"]] do
      assert_raise Mix.Error, fn -> Mix.Tasks.EhSurveys.Orphans.run(args) end
    end
  end
end
