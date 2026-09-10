defmodule Spike.Criterion6Test do
  @moduledoc """
  Criterion 6 — re-stamping is an append, and the record does not move.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Canonical
  alias EhSurveys.Integrity
  alias EhSurveys.Submission
  alias Spike.Certificate
  alias Spike.Fixtures
  alias Spike.Rfc3161.Verify

  setup do
    record = Spike.Record.sealed()
    %{record: record, bytes: Submission.bytes(record), digest: Submission.digest(record)}
  end

  test "the tokens were taken over this record's digest, not over invented bytes", %{
    digest: digest
  } do
    # The generator asked the library for this string and stamped it. If the
    # core's encoder ever moved, this fails — which is the right failure, and
    # is `canon-v1` §7.5's guarantee asserted from the outside.
    assert digest == Fixtures.stamped_digest()
  end

  test "both tokens verify, and both bind to the same digest", %{digest: digest} do
    first = Fixtures.token("stamp1")
    second = Fixtures.token("stamp2")

    assert {:ok, one} = Verify.verify(first, digest, Fixtures.archive())
    assert {:ok, two} = Verify.verify(second, digest, Fixtures.archive())

    assert first.tst_info.hashed_message == second.tst_info.hashed_message
    assert "sha256:" <> hex = digest
    assert Base.encode16(first.tst_info.hashed_message, case: :lower) == hex

    # Two signers, which is what a re-stamp years later actually looks like:
    # the authority that stamped the record the first time no longer has a
    # valid certificate, and the second one does.
    assert one.signer == "M29 Spike TSA (stale)"
    assert two.signer == "M29 Spike TSA (live)"
    refute Certificate.valid_at?(Fixtures.certificate("stale.crt"), DateTime.utc_now())
    assert Certificate.valid_at?(Fixtures.certificate("live.crt"), DateTime.utc_now())

    # And the first token is still good, which is the entire point of
    # re-stamping: the second token does not replace the first, it outlives
    # the first one's certificate chain alongside it.
    assert one.serial != two.serial
  end

  test "the record's bytes and digest are byte-identical before and after", %{
    record: record,
    bytes: bytes,
    digest: digest
  } do
    # Verification is a function of the record and the token, and takes no
    # record apart. There is nothing to update, which is the claim: `M30`'s
    # re-stamp is an insert beside the record, never a write to it.
    for name <- ~w(stamp1 stamp2) do
      assert {:ok, _} = Verify.verify(Fixtures.token(name), digest, Fixtures.archive())
    end

    assert Submission.bytes(record) == bytes
    assert Submission.digest(record) == digest
    assert Submission.verify(record) == :ok
    assert Integrity.verify(bytes, digest)
  end

  test "no token is anywhere in the payload, and a sixteenth member is refused", %{bytes: bytes} do
    # `canon-v1` §6.1 is frozen at fifteen members and §6.8.1 puts a
    # third-party timestamp outside the payload. Two assertions rather than
    # one, because the first is about this record and the second is about every
    # record there will ever be.
    refute String.contains?(bytes, "token")
    refute String.contains?(bytes, "timestamp")
    refute String.contains?(bytes, "1.2.840.113549")

    error =
      assert_raise Canonical.Error, fn ->
        Canonical.V1.encode_payload(%{"timestamp_token" => "anything at all"})
      end

    assert error.clause == "4.1.6"
    assert error.message =~ "timestamp_token"
  end

  test "a token over the record does not verify against a different record", %{digest: digest} do
    other = Integrity.digest("a correction that supersedes the record")

    assert {:ok, _} = Verify.verify(Fixtures.token("stamp1"), digest, Fixtures.archive())

    assert {:error, {:imprint, :different_bytes}} =
             Verify.verify(Fixtures.token("stamp1"), other, Fixtures.archive())
  end

  test "the record was built through the public API, with nothing from test support", %{
    record: record
  } do
    # Small, and worth asserting: everything above rests on a record a host
    # could have made. `EhSurveys.TestDefinition` is not on this project's load
    # path, so the definition, the draft and the completion all went through
    # documented functions.
    refute Code.ensure_loaded?(EhSurveys.TestDefinition)

    assert Submission.sealed?(record)
    assert Submission.assurance(record) == :sealed
    assert Submission.definition_slug(record) == "intake"
    assert Submission.answers(record) == %{"understood" => true, "weight" => 72.5}
  end
end
