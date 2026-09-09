defmodule Mix.Tasks.EhSurveys.VerifyTest do
  use ExUnit.Case, async: false

  alias EhSurveys.MemoryStore
  alias EhSurveys.Store.Conformance.Fixtures

  defmodule Deployment do
    @moduledoc false
    @behaviour EhSurveys.Deployment

    # A command's options are the host's, and here they are the test's. The
    # task runs inline, so the process dictionary is the same one.
    @impl EhSurveys.Deployment
    def options, do: Process.get(:store_opts)
  end

  setup do
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(shell) end)

    {:ok, table} = MemoryStore.start_link()
    opts = [store: MemoryStore, table: table, loaders: Fixtures.loaders()]
    Process.put(:store_opts, opts)

    definition = Fixtures.definition(slug: "verifiable")
    {:ok, _draft} = MemoryStore.put_definition(definition, opts)
    {:ok, published, _warnings} = MemoryStore.publish_definition("verifiable", 1, opts)

    for id <- ["record-1", "record-2"] do
      draft = Fixtures.draft(published, id: "draft-#{id}")

      {:ok, _stored} =
        MemoryStore.put_submission(Fixtures.record(published, draft: draft, id: id), opts)
    end

    %{opts: opts, table: table}
  end

  test "prints the counts and the id a sweep can resume from" do
    Mix.Tasks.EhSurveys.Verify.run([inspect(Deployment)])

    assert_received {:mix_shell, :info, [output]}
    assert output =~ "checked 2 record(s)"
    assert output =~ "verified  2"
    assert output =~ "failed    0"
    assert output =~ "last record-2"
  end

  test "a record that does not verify is printed and the task fails", %{table: table} do
    tamper(table, "record-2")

    assert_raise Mix.Error, ~r/1 record\(s\) did not verify/, fn ->
      Mix.Tasks.EhSurveys.Verify.run([inspect(Deployment)])
    end

    assert_received {:mix_shell, :info, [summary]}
    assert summary =~ "failed    1"

    assert_received {:mix_shell, :info, [line]}
    assert line =~ "record-2"
    assert line =~ "seal digest_mismatch"
    assert line =~ "projection disagrees"
  end

  test "and prints no answer value while doing it", %{table: table} do
    tamper(table, "record-1")

    assert_raise Mix.Error, fn -> Mix.Tasks.EhSurveys.Verify.run([inspect(Deployment)]) end

    printed = drain()

    for answer <- Map.values(Fixtures.answers()),
        is_binary(answer),
        String.length(answer) > 6 do
      refute printed =~ answer
    end
  end

  test "--after, --limit and --page reach the sweep" do
    Mix.Tasks.EhSurveys.Verify.run([inspect(Deployment), "--limit", "1", "--page", "1"])

    assert_received {:mix_shell, :info, [output]}
    assert output =~ "checked 1 record(s)"
    assert output =~ "last record-1"

    Mix.Tasks.EhSurveys.Verify.run([inspect(Deployment), "--after", "record-1"])

    assert_received {:mix_shell, :info, [output]}
    assert output =~ "checked 1 record(s)"
    assert output =~ "last record-2"
  end

  test "an empty sweep prints no id to resume from" do
    Process.put(:store_opts, Keyword.put(Process.get(:store_opts), :after, "record-9"))

    Mix.Tasks.EhSurveys.Verify.run([inspect(Deployment)])

    assert_received {:mix_shell, :info, [output]}
    assert output =~ "checked 0 record(s)"
    refute output =~ "last"
  end

  test "a failure whose projection could not be answered prints both halves", %{table: table} do
    # A canon version this release cannot encode leaves the projection
    # unanswered; replacing the bytes still fails the seal. The line has to say
    # both, and a task that only knew how to print a disagreement would not.
    tamper(table, "record-1")

    Agent.update(table, fn state ->
      put_in(state.submissions["record-1"].canon_version, "canon-v9")
    end)

    assert_raise Mix.Error, fn -> Mix.Tasks.EhSurveys.Verify.run([inspect(Deployment)]) end

    printed = drain()
    assert printed =~ "seal digest_mismatch"
    assert printed =~ "projection not_checked"
  end

  test "bad arguments and an unusable deployment module fail clearly" do
    for args <- [[], ["A", "B"], ["NoSuchDeploymentModule"]] do
      assert_raise Mix.Error, fn -> Mix.Tasks.EhSurveys.Verify.run(args) end
    end

    assert_raise OptionParser.ParseError, fn ->
      Mix.Tasks.EhSurveys.Verify.run([inspect(Deployment), "--nonsense"])
    end
  end

  test "a sweep that cannot run at all says so" do
    Process.put(:store_opts, store: NotAStore)

    assert_raise Mix.Error, ~r/The sweep could not run.*must be a module implementing/, fn ->
      Mix.Tasks.EhSurveys.Verify.run([inspect(Deployment)])
    end
  end

  defp tamper(table, id) do
    Agent.update(table, fn state ->
      put_in(state.submissions[id].signed_payload, "{\"tampered\":true}")
    end)
  end

  defp drain(acc \\ "") do
    receive do
      {:mix_shell, :info, [line]} -> drain(acc <> line)
    after
      0 -> acc
    end
  end
end
