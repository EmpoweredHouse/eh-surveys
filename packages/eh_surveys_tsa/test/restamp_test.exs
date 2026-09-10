defmodule EhSurveys.Tsa.RestampTest do
  @moduledoc """
  Re-stamping is an append, and the record does not move.

  Two tokens over one sealed record's immutable bytes, from two signers — the
  first of which has since expired — both verifying and both binding to the
  same digest, with the record byte-identical before and after. That is the
  shape `canon-v1` §7.5 already requires of a second digest over immutable
  bytes, applied to a second token.

  What it must not need is a payload member, and the frozen encoder proves that
  rather than this file asserting it: `EhSurveys.Canonical.V1.encode_payload/1`
  refuses a sixteenth member with §4.1.6.

  The record is built through `EhSurveys.Definition.publish/2`, `EhSurveys.Draft`
  and `EhSurveys.Submission.complete/2` — `EhSurveys.Tsa.TestRecord` — because
  the claim is about *a record's* bytes and two tokens over bytes a test wrote
  would prove that a token can be taken over a binary.

  What this half cannot show is the database refusing to let either row move.
  That is `EhSurveys.Postgres.MigrationTest` and the store's own suite, against
  the triggers rather than against a struct.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Canonical
  alias EhSurveys.Integrity
  alias EhSurveys.Submission
  alias EhSurveys.Tsa.Certificate
  alias EhSurveys.Tsa.Fixtures
  alias EhSurveys.Tsa.Verify

  setup do
    record = EhSurveys.Tsa.TestRecord.sealed()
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
    assert one.signer == "eh_surveys Fixture TSA (stale)"
    assert two.signer == "eh_surveys Fixture TSA (live)"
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
    refute String.contains?(bytes, "1.2.840.113549")

    # `assurance` is in the payload and is the word "timestamped", so the
    # search is for the thing rather than for a substring of the level's name:
    # what §6.8.1 keeps out of the payload is a third-party timestamp, and the
    # record naming the level it was made at is §6.2.
    refute String.contains?(bytes, "timestamp_token")
    refute String.contains?(bytes, "gen_time")
    refute String.contains?(bytes, "genTime")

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
    assert Submission.assurance(record) == :timestamped
    assert Submission.definition_slug(record) == "intake"
    assert Submission.answers(record) == %{"understood" => true}
  end
end
