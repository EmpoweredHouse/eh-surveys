defmodule EhSurveys.Postgres.TimestampedTest do
  @moduledoc """
  `M30`'s proof proper: a token **read back out of PostgreSQL** verifies after
  its authority's certificate expired, the same row fails a wall-clock check,
  and a re-stamp is an append against the triggers rather than against a
  struct.

  `M29` proved all three about a verifier holding a struct it had just built.
  The escalation is the round trip, because that is where a promise measured in
  decades actually lives: the token and its archive go into columns, come back
  out of columns, and the verdict is reached from what came out.

  It needs both halves of `M30` and is therefore here rather than in either —
  `eh_surveys_tsa` is a test-only dependency of this package, and the reason is
  in `mix.exs`. The bar is `M29`'s and is not lowered: none of this is about a
  token being fetched.
  """
  use ExUnit.Case, async: false

  alias EhSurveys.Integrity
  alias EhSurveys.Postgres.Store
  alias EhSurveys.Postgres.TestRepo, as: Repo
  alias EhSurveys.Postgres.TestSchema
  alias EhSurveys.Store.Conformance.Fixtures, as: StoreFixtures
  alias EhSurveys.Submission
  alias EhSurveys.Timestamp
  alias EhSurveys.Tsa
  alias EhSurveys.Tsa.Certificate
  alias EhSurveys.Tsa.Fixtures
  alias EhSurveys.Tsa.TestRecord

  @moduletag :capture_log

  setup do
    prefix = TestSchema.setup(&on_exit/1)
    opts = [repo: Repo, prefix: prefix, loaders: StoreFixtures.loaders()]

    # The definition is `EhSurveys.Tsa.TestRecord`'s own, published through the
    # store rather than in memory: a record is pinned to a version a store
    # actually holds, and two definitions that had to agree would be two places
    # to get it wrong.
    draft = TestRecord.definition()
    {:ok, _stored} = Store.put_definition(draft, opts)

    publish_opts = Keyword.put(opts, :config, TestRecord.config())

    {:ok, _published, _warnings} =
      Store.publish_definition(draft.slug, draft.version, publish_opts)

    {:ok, record} = Store.put_submission(TestRecord.sealed(), opts)

    %{opts: opts, prefix: prefix, record: record}
  end

  defp accept!(record, name) do
    {:ok, timestamp} =
      Tsa.accept(record, Fixtures.read(name <> ".tst"),
        anchors: [Fixtures.certificate("root.crt")],
        certificates: [Fixtures.certificate("sub.crt")],
        stamped_at: Fixtures.gen_time(name)
      )

    timestamp
  end

  test "the record stored here is the one the committed tokens were stamped over", %{
    record: record
  } do
    # Everything below rests on this. The digest is the library's answer today,
    # and the file is what the generator recorded when it asked an authority
    # for a token — so if the core's encoder ever moved, this fails first and
    # loudly rather than leaving the tokens quietly binding to nothing.
    assert Submission.digest(record) == Fixtures.stamped_digest()
    assert Submission.assurance(record) == :timestamped
    assert Submission.verify(record) == :ok
  end

  test "a token whose signer expired verifies from the row, and fails the naive check", %{
    record: record,
    opts: opts
  } do
    # The claim the whole level rests on, through PostgreSQL. `stamp1` was
    # signed by a certificate that was valid for six seconds and expired years
    # before this test runs.
    stored = accept!(record, "stamp1")
    {:ok, ^stored} = Store.put_timestamp(stored, opts)

    assert {:ok, [read]} = Store.list_timestamps(Submission.id(record), opts)
    assert read == stored

    # Judged at the token's own `genTime`, from the archive that came out of
    # the row: the authority was trusted **then**, which is the question a
    # record asks.
    assert {:ok, verdict} = Tsa.verify(read, Submission.digest(record))

    # `DateTime.compare/2`, and the reason is a distinction worth keeping: the
    # column normalises precision because a column must, and the verdict keeps
    # the token's own because a verdict must not claim more than the token
    # stated. The two name the same instant and are not the same term.
    assert DateTime.compare(verdict.judged_at, read.gen_time) == :eq

    # And the authority's own text is still the authority's, read from inside
    # the token: the fraction is as wide as the authority wrote it, which is
    # ADR 0030's point about `genTime` having no fixed width. The column beside
    # it carries six digits because a column must.
    assert String.ends_with?(verdict.gen_time_text, "Z")
    refute String.contains?(verdict.gen_time_text, "000Z")
    assert String.contains?(Fixtures.token("stamp1").encapsulated, verdict.gen_time_text)

    assert verdict.anchor == Fixtures.name("root")
    assert verdict.chain == [Fixtures.name("sub"), Fixtures.name("stale")]

    # And the same row, judged at the wall clock, fails — because the signer's
    # certificate has expired and a verifier that passed both would be proving
    # nothing.
    assert {:error, {:certificate_not_valid_at, name, _at, _period}} =
             Tsa.verify(read, Submission.digest(record),
               validity_at: {:moment, DateTime.utc_now()}
             )

    assert name == Fixtures.name("stale")

    # Both directions in one test, so a regression collapsing the two moments
    # is red whichever way it collapses them. And the signer really is expired,
    # so neither direction is vacuous.
    refute Certificate.valid_at?(Fixtures.certificate("stale.crt"), DateTime.utc_now())
    assert Certificate.valid_at?(Fixtures.certificate("stale.crt"), read.gen_time)
  end

  test "the archive that came out of the row is what the verification consumed", %{
    record: record,
    opts: opts
  } do
    stored = accept!(record, "stamp1")
    {:ok, _written} = Store.put_timestamp(stored, opts)
    assert {:ok, [read]} = Store.list_timestamps(Submission.id(record), opts)

    # Minimal, item by item: one anchor and the two certificates that were
    # climbed. Everything else the authority sent is not in the row.
    assert Enum.map(read.anchors, &Certificate.common_name/1) == [Fixtures.name("root")]

    assert Enum.map(read.certificates, &Certificate.common_name/1) == [
             Fixtures.name("sub"),
             Fixtures.name("stale")
           ]

    # Withholding the anchor or the intermediate breaks it, which is what makes
    # the row's contents load-bearing rather than decorative.
    for withheld <- [Fixtures.name("root"), Fixtures.name("sub")] do
      short = %Timestamp{
        read
        | anchors: reject(read.anchors, withheld),
          certificates: reject(read.certificates, withheld)
      }

      assert {:error, _reason} = Tsa.verify(short, Submission.digest(record))
    end

    # Withholding the *signer* does not, and that is ADR 0030's finding rather
    # than a gap: this token carries its own, because `certReq` was true when
    # somebody asked for it. The signer is archived anyway, because `certReq`
    # is a request-time choice a future reader must not depend on — and
    # `EhSurveys.Tsa.ArchiveTest` is where the withholding is done item by
    # item, including for a token that carries no certificate at all.
    without_signer = %Timestamp{
      read
      | certificates: reject(read.certificates, Fixtures.name("stale"))
    }

    assert {:ok, _verdict} = Tsa.verify(without_signer, Submission.digest(record))
    assert Fixtures.certificate("stale.crt") in Fixtures.token("stamp1").certificates
  end

  test "a re-stamp is an append, and the record is byte-identical before and after", %{
    record: record,
    opts: opts
  } do
    bytes = Submission.bytes(record)
    digest = Submission.digest(record)

    first = accept!(record, "stamp1")
    second = accept!(record, "stamp2")

    {:ok, _} = Store.put_timestamp(first, opts)

    # A second token over the same record's same digest, from a signer that has
    # not expired. `canon-v1` §7.5's shape, applied to a second token.
    {:ok, _} = Store.put_timestamp(second, opts)

    assert {:ok, [one, two]} = Store.list_timestamps(Submission.id(record), opts)
    assert one == first
    assert two == second
    assert one.digest == two.digest
    assert one.token != two.token

    # Both verify, from their own rows, at their own moments.
    for timestamp <- [one, two] do
      assert {:ok, verdict} = Tsa.verify(timestamp, digest)
      assert DateTime.compare(verdict.judged_at, timestamp.gen_time) == :eq
    end

    # The record has not moved. Not its bytes, not its digest, not its
    # projection — re-read through the store, which re-encodes and compares.
    after_stamp = Store.fetch_submission(Submission.id(record), opts)
    assert {:ok, reread} = after_stamp
    assert Submission.bytes(reread) == bytes
    assert Submission.digest(reread) == digest
    assert Integrity.verify(Submission.bytes(reread), digest)
    assert reread == record

    # And neither row can be touched, which is the half a struct cannot show.
    for statement <- [
          "UPDATE #{table(opts, "submission_timestamps")} SET gen_time = now()",
          "DELETE FROM #{table(opts, "submission_timestamps")}"
        ] do
      error = assert_raise Postgrex.Error, fn -> sql(statement) end
      assert error.postgres.message =~ "immutable"
    end

    assert {:ok, [^one, ^two]} = Store.list_timestamps(Submission.id(record), opts)
  end

  test "a record stops being owed a token once it has one, and a re-stamp does not owe again", %{
    record: record,
    opts: opts
  } do
    assert {:ok, [candidate]} = Store.list_unstamped(nil, 10, opts)
    assert candidate.digest == Submission.digest(record)

    {:ok, _} = Store.put_timestamp(accept!(record, "stamp1"), opts)
    assert {:ok, []} = Store.list_unstamped(nil, 10, opts)

    {:ok, _} = Store.put_timestamp(accept!(record, "stamp2"), opts)
    assert {:ok, []} = Store.list_unstamped(nil, 10, opts)
  end

  test "a token over other bytes is refused before it can be stored", %{
    record: record,
    opts: opts
  } do
    # Two refusals, and they are different failures. `EhSurveys.Tsa` refuses a
    # token whose imprint is not this record's digest, so a bad token never
    # becomes a struct...
    assert {:error, {:imprint, :different_bytes}} =
             Tsa.accept(record, Fixtures.read("live.tst"),
               anchors: [Fixtures.certificate("root.crt")],
               certificates: [Fixtures.certificate("sub.crt")]
             )

    # ...and the store refuses a struct whose digest is not the record's, which
    # is the part only a store can see.
    stored = accept!(record, "stamp1")
    lying = %Timestamp{stored | digest: Integrity.digest("some other record's bytes")}

    assert {:error, {:validation, [digest: _]}} = Store.put_timestamp(lying, opts)
    assert {:ok, []} = Store.list_timestamps(Submission.id(record), opts)
  end

  defp reject(certificates, name) do
    Enum.reject(certificates, &(Certificate.common_name(&1) == name))
  end

  defp sql(query, params \\ []), do: Ecto.Adapters.SQL.query!(Repo, query, params)

  defp table(opts, name), do: ~s("#{Keyword.fetch!(opts, :prefix)}".eh_surveys_#{name})
end
