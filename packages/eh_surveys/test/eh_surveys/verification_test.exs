defmodule EhSurveys.VerificationTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Integrity
  alias EhSurveys.MemoryStore
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Verification
  alias EhSurveys.Verification.Report
  alias EhSurveys.Verification.Seal
  alias EhSurveys.Verification.Verdict

  doctest Verification
  doctest EhSurveys.Verification.Report
  doctest EhSurveys.Verification.Verdict
  doctest EhSurveys.Canonical

  describe "check/1 reads the bytes and the digest, and nothing else" do
    test "a digest over the stored bytes verifies" do
      bytes = "{\"a\":1}"

      assert Verification.check(sealed(bytes: bytes, digest: Integrity.digest(bytes))) == :ok
    end

    test "bytes that were replaced are a mismatch" do
      # The case this whole module exists for: somebody swapped the bytes and
      # left every table alone, so a check that asked the projection would say
      # the record is fine.
      digest = Integrity.digest("{\"a\":1}")

      assert Verification.check(sealed(bytes: "{\"a\":2}", digest: digest)) == :digest_mismatch
    end

    test "an algorithm this release cannot compute is not corruption" do
      # §7.5 makes adding one additive, so an older release will meet one.
      for digest <- ["sha512:00ff", "not-a-digest", "sha256"] do
        assert Verification.check(sealed(bytes: "{}", digest: digest)) == :unknown_algorithm
      end
    end

    test "a plain record has nothing to check" do
      assert Verification.check(%Seal{id: "s", assurance: :plain, canon_version: "canon-v1"}) ==
               :not_sealed
    end

    test "a level and its bytes disagreeing is neither of those" do
      # A sealed record with no bytes is not a plain record, and a plain record
      # with bytes is not a record this library produced. Reporting either as
      # `:not_sealed` would be a sweep saying "nothing to see here".
      assert Verification.check(sealed(bytes: nil, digest: "sha256:00")) == :incomplete
      assert Verification.check(sealed(bytes: "{}", digest: nil)) == :incomplete

      assert Verification.check(%Seal{
               id: "s",
               assurance: :plain,
               canon_version: "canon-v1",
               bytes: "{}"
             }) == :incomplete
    end
  end

  describe "a seal never prints its bytes" do
    test "because the likeliest leak in this design is an error tracker" do
      seal = sealed(bytes: "the canonical bytes, which are the answers", digest: "sha256:00")

      printed = inspect(seal, limit: :infinity)

      refute printed =~ "canonical bytes"
      assert printed =~ "bytes redacted"
    end
  end

  describe "sweep/1" do
    test "verifies every record and counts what it found" do
      %{opts: opts} = stored(sealed: 3, plain: 1)

      assert {:ok, report} = Verification.sweep(opts)

      assert report.checked == 4
      assert report.verified == 3
      assert report.not_sealed == 1
      assert report.unchecked == 0
      assert report.failures == []
      assert Report.ok?(report)
      assert Report.failed(report) == 0
    end

    test "pages, and resumes from the last id it reported" do
      %{opts: opts} = stored(sealed: 5)

      assert {:ok, whole} = Verification.sweep(Keyword.put(opts, :page, 2))
      assert whole.checked == 5

      assert {:ok, first} = Verification.sweep(Keyword.put(opts, :limit, 2))
      assert first.checked == 2

      assert {:ok, rest} = Verification.sweep(Keyword.put(opts, :after, first.last_id))
      assert rest.checked == 3
      assert rest.last_id == whole.last_id
    end

    test "a record that fails is a verdict, not an error" do
      # A sweep that stopped at the first bad record would tell an operator
      # about one of them.
      %{opts: opts, table: table} = stored(sealed: 3)
      tamper(table, "record-2")

      assert {:ok, report} = Verification.sweep(opts)

      assert report.checked == 3
      assert report.verified == 2
      assert [%Verdict{id: "record-2"} = verdict] = report.failures
      assert verdict.seal == :digest_mismatch
      refute Verdict.ok?(verdict)
    end

    test "the seal and the projection are answered separately" do
      # Replacing the bytes leaves the rows intact, so the two answers differ —
      # and that is what says *what* went wrong. A conflated check would report
      # one thing and lose the other.
      %{opts: opts, table: table} = stored(sealed: 1)
      tamper(table, "record-1")

      assert {:ok, %Report{failures: [verdict]}} = Verification.sweep(opts)

      assert verdict.seal == :digest_mismatch
      assert match?({:disagrees, _errors}, verdict.projection)
    end

    test "a canon version this release cannot encode is unchecked, not broken" do
      %{opts: opts, table: table} = stored(sealed: 1)

      Agent.update(table, fn state ->
        put_in(state.submissions["record-1"].canon_version, "canon-v9")
      end)

      assert {:ok, report} = Verification.sweep(opts)

      assert report.unchecked == 1
      assert report.failures == []

      # The digest still answers: hashing needs no encoder.
      assert Report.ok?(report)
    end

    test "an empty store is a report, not an error" do
      %{opts: opts} = stored([])

      assert {:ok, %Report{checked: 0, last_id: nil, failures: []}} = Verification.sweep(opts)
    end

    test "no answer value and no byte leaves the sweep" do
      # ADR 0023: this is the constraint that lets a sweep ask nobody.
      %{opts: opts, table: table} = stored(sealed: 1)
      tamper(table, "record-1")

      {:ok, report} = Verification.sweep(opts)
      printed = inspect(report, limit: :infinity)

      # Short answers are not asserted about: `"red"` is a substring of
      # `"stored"`, and a test that fails on ordinary English is a test nobody
      # keeps. The distinctive ones are the ones a leak would show.
      for answer <- Map.values(Fixtures.answers()),
          is_binary(answer),
          String.length(answer) > 6 do
        refute printed =~ answer
      end

      # And no canonical bytes: an encoded payload always carries this.
      refute printed =~ "\"canon\""
    end
  end

  describe "sweep/1 refusals" do
    test "a module that is not a store" do
      for given <- [nil, "MemoryStore", MyApp.NoSuchStore] do
        assert {:error, {:validation, [store: {message, _values}]}} =
                 Verification.sweep(store: given)

        assert message =~ "must be a module implementing"
      end
    end

    test "a page, a concurrency or a limit that is not a count" do
      %{opts: opts} = stored([])

      assert {:error, {:validation, [page: _reason]}} = Verification.sweep(opts ++ [page: 0])

      assert {:error, {:validation, [concurrency: _reason]}} =
               Verification.sweep(opts ++ [concurrency: "two"])

      assert {:error, {:validation, [limit: _reason]}} = Verification.sweep(opts ++ [limit: -1])
    end

    test "a store answering with a fifth thing raises at the boundary it crossed" do
      defmodule Fifth do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)
        def list_seals(_after, _limit, _opts), do: :probably
      end

      assert_raise ArgumentError, ~r/answered :probably/, fn ->
        Verification.sweep(store: Fifth)
      end
    end

    test "a store answering {:ok, something-that-is-not-a-list} is named too" do
      defmodule NotAList do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)
        def list_seals(_after, _limit, _opts), do: {:ok, %{}}
      end

      assert_raise ArgumentError, ~r/list of EhSurveys.Verification.Seal/, fn ->
        Verification.sweep(store: NotAList)
      end
    end

    test "a store that does not advance is a raise rather than a hang" do
      # The worst way to report a broken contract is to never report anything.
      defmodule Stuck do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)

        def list_seals(_after, _limit, _opts) do
          {:ok, [%Seal{id: "always-the-same", assurance: :plain, canon_version: "canon-v1"}]}
        end

        def fetch_submission(_id, _opts), do: {:error, :not_found}
      end

      assert_raise ArgumentError, ~r/strictly ascending/, fn ->
        Verification.sweep(store: Stuck)
      end
    end

    test "a store that cannot list at all answers rather than raising" do
      defmodule Unreadable do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)
        def list_seals(_after, _limit, _opts), do: {:error, {:conflict, :stale}}
      end

      assert Verification.sweep(store: Unreadable) == {:error, {:conflict, :stale}}
    end

    test "a read that conflicts is a disagreement naming the conflict" do
      # A store refusing a read of one record is not a reason to abandon the
      # sweep, and it is not silence either.
      defmodule Conflicting do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)

        def list_seals(nil, _limit, _opts) do
          {:ok, [%Seal{id: "one", assurance: :plain, canon_version: "canon-v1"}]}
        end

        def list_seals(_after, _limit, _opts), do: {:ok, []}

        def fetch_submission(_id, _opts), do: {:error, {:conflict, :sealed_record}}
      end

      assert {:ok, report} = Verification.sweep(store: Conflicting)
      assert [%Verdict{projection: {:disagrees, [conflict: {_message, values}]}}] = report.failures
      assert values[:reason] == :sealed_record
    end

    test "a record that vanished mid-sweep is a race, not a failure" do
      defmodule Vanishing do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)

        def list_seals(nil, _limit, _opts) do
          {:ok, [%Seal{id: "gone", assurance: :plain, canon_version: "canon-v1"}]}
        end

        def list_seals(_after, _limit, _opts), do: {:ok, []}

        def fetch_submission(_id, _opts), do: {:error, :not_found}
      end

      assert {:ok, report} = Verification.sweep(store: Vanishing)
      assert report.checked == 1
      assert report.failures == []
    end

    @tag :capture_log
    test "a store that exits takes the caller with it, as a dead connection would" do
      defmodule Exiting do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)

        def list_seals(nil, _limit, _opts) do
          {:ok, [%Seal{id: "one", assurance: :plain, canon_version: "canon-v1"}]}
        end

        def list_seals(_after, _limit, _opts), do: {:ok, []}

        def fetch_submission(_id, _opts), do: exit(:the_connection_died)
      end

      # Run in a process of its own, because the answer is that the caller dies:
      # `Task.async_stream/3` links, and a sweep does not pretend to survive a
      # store whose connection has gone.
      {pid, monitor} = spawn_monitor(fn -> Verification.sweep(store: Exiting) end)

      assert_receive {:DOWN, ^monitor, :process, ^pid, :the_connection_died}, 1_000
    end

    test "an exception inside a task arrives as itself, not as an exit" do
      defmodule Raiser do
        @moduledoc false
        def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)

        def list_seals(after_id, _limit, _opts) do
          if is_nil(after_id) do
            {:ok, [%Seal{id: "one", assurance: :plain, canon_version: "canon-v1"}]}
          else
            {:ok, []}
          end
        end

        def fetch_submission(_id, _opts), do: :neither_here_nor_there
      end

      assert_raise ArgumentError, ~r/:neither_here_nor_there/, fn ->
        Verification.sweep(store: Raiser)
      end
    end
  end

  defp sealed(overrides) do
    struct!(%Seal{id: "s1", assurance: :sealed, canon_version: "canon-v1"}, overrides)
  end

  defp stored(counts) do
    {:ok, table} = MemoryStore.start_link()
    opts = [store: MemoryStore, table: table, loaders: Fixtures.loaders()]

    put(opts, :sealed, Keyword.get(counts, :sealed, 0))
    put(opts, :plain, Keyword.get(counts, :plain, 0))

    %{opts: opts, table: table}
  end

  defp put(_opts, _assurance, 0), do: :ok

  defp put(opts, assurance, count) do
    slug = "swept_#{assurance}"
    definition = Fixtures.definition(slug: slug, assurance: assurance)
    {:ok, _draft} = MemoryStore.put_definition(definition, opts)
    {:ok, published, _warnings} = MemoryStore.publish_definition(slug, 1, opts)

    for n <- 1..count do
      id = "record-#{prefix(assurance)}#{n}"

      {:ok, _stored} =
        MemoryStore.put_submission(
          Fixtures.record(published, id: id, draft: Fixtures.draft(published, id: "draft-#{id}")),
          opts
        )
    end
  end

  # Sealed records keep the plain `record-N` ids the assertions name; a plain
  # one is only ever counted, so it is kept out of their way.
  defp prefix(:sealed), do: ""
  defp prefix(:plain), do: "p"

  defp tamper(table, id) do
    Agent.update(table, fn state ->
      put_in(state.submissions[id].signed_payload, "{\"tampered\":true}")
    end)
  end
end
