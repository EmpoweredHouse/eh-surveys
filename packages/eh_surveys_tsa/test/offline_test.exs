defmodule EhSurveys.Tsa.OfflineTest do
  @moduledoc """
  Verification reaches nothing, asserted by taking the network away.

  `inets` and `ssl` are declared by this package for one thing only —
  `EhSurveys.Tsa.Client.Httpc`, the reference client. Stopping them and
  verifying anyway is the cheapest honest demonstration that the half a record
  depends on for thirty years touches neither: if a CRL fetch, an OCSP round
  trip or a trust-store lookup were hiding in it, this would fail rather than
  merely be slow.

  It is the assertion behind the sentence in the README, and it is the reason
  "is this record still good" is answerable when the network is not — which is
  precisely when somebody asks.
  """
  use ExUnit.Case, async: false

  alias EhSurveys.Submission
  alias EhSurveys.Tsa
  alias EhSurveys.Tsa.Fixtures
  alias EhSurveys.Tsa.Verify

  setup do
    :ok = Application.stop(:inets)
    :ok = Application.stop(:ssl)

    on_exit(fn ->
      {:ok, _} = Application.ensure_all_started(:ssl)
      {:ok, _} = Application.ensure_all_started(:inets)
    end)

    :ok
  end

  test "a token verifies with no network application even running" do
    assert {:ok, verdict} =
             Verify.verify(
               Fixtures.token("live"),
               Fixtures.payload_digest(),
               Fixtures.archive()
             )

    assert verdict.signer == Fixtures.name("live")
    assert verdict.anchor == Fixtures.name("root")
    assert verdict.chain == [Fixtures.name("sub"), Fixtures.name("live")]
  end

  test "a stored timestamp verifies from its own row, with the network gone" do
    # The shape a host actually meets: a row read back out of storage, holding
    # the token and the archived chain and nothing else.
    timestamp = Fixtures.timestamp("stamp2")

    assert {:ok, verdict} = Tsa.verify(timestamp, Submission.digest(Fixtures.record()))
    assert DateTime.compare(verdict.judged_at, timestamp.gen_time) == :eq
  end

  test "and so does one whose signer expired, which is the case that matters" do
    timestamp = Fixtures.timestamp("stamp1")

    assert {:ok, _verdict} = Tsa.verify(timestamp, Fixtures.stamped_digest())
  end

  test "the reference client says so rather than exiting, which is not the default" do
    # Asserted rather than assumed, and it is the finding this file produced:
    # `:httpc.request/5` is a call to a process `inets` supervises, so with the
    # application stopped it exits instead of answering — and an exit out of a
    # client cannot be told from an exit out of a bug in one. It is also how we
    # know this module is the only user of the two applications the package
    # declares: with them gone, it is the only thing that stops working.
    assert {:error, {:inets, :not_started}} =
             Tsa.Client.Httpc.request(<<0x30, 0x00>>, endpoint: "http://127.0.0.1:1/tsr")
  end
end
