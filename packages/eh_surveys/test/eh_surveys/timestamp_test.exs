defmodule EhSurveys.TimestampTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Integrity
  alias EhSurveys.Timestamp

  doctest Timestamp
  doctest Timestamp.Client

  defp attrs(overrides) do
    Keyword.merge(
      [
        submission_id: "sub_1",
        digest: Integrity.digest("canonical bytes"),
        token: <<0x30, 0x03, 0x02, 0x01, 0x01>>,
        anchors: [<<0x30, 0x01, 0x00>>],
        certificates: [<<0x30, 0x01, 0x01>>],
        gen_time: ~U[2026-09-10 08:00:00.000000Z]
      ],
      overrides
    )
  end

  defp timestamp!(overrides \\ []) do
    {:ok, timestamp} = Timestamp.new(attrs(overrides))
    timestamp
  end

  describe "new/1" do
    test "carries the record, the digest, the token, the archive and the moment" do
      timestamp = timestamp!(stamped_at: ~U[2026-09-10 08:00:02.000000Z])

      assert timestamp.submission_id == "sub_1"
      assert timestamp.digest == Integrity.digest("canonical bytes")
      assert timestamp.gen_time == ~U[2026-09-10 08:00:00.000000Z]
      assert timestamp.stamped_at == ~U[2026-09-10 08:00:02.000000Z]
      assert timestamp.anchors == [<<0x30, 0x01, 0x00>>]
      assert timestamp.certificates == [<<0x30, 0x01, 0x01>>]
    end

    test "defaults stamped_at to now, because it is our observation and not a claim" do
      before = DateTime.utc_now()
      timestamp = timestamp!()

      assert DateTime.compare(timestamp.stamped_at, before) != :lt
      assert DateTime.compare(timestamp.stamped_at, DateTime.utc_now()) != :gt
    end

    test "normalises both moments, so a write returns what the next read returns" do
      # A `timestamptz(6)` column answers with six fractional digits whatever
      # went in, and `~U[...755Z] == ~U[...755000Z]` is false even though the
      # two name the same instant. `EhSurveys.Store` promises a write returns
      # what the next read returns, and this is what makes that true here —
      # the same normalisation `EhSurveys.Store.Normalize.moment/2` applies to
      # every other stored moment.
      timestamp =
        timestamp!(
          gen_time: ~U[2026-09-10 08:00:00.755Z],
          stamped_at: ~U[2026-09-10 08:00:02Z]
        )

      assert timestamp.gen_time == ~U[2026-09-10 08:00:00.755000Z]
      assert timestamp.stamped_at == ~U[2026-09-10 08:00:02.000000Z]
    end

    test "shifts a moment in another zone to UTC rather than keeping the offset" do
      {:ok, shifted} = DateTime.shift_zone(~U[2026-09-10 08:00:00.000000Z], "Etc/UTC")

      assert timestamp!(gen_time: shifted).gen_time == ~U[2026-09-10 08:00:00.000000Z]
    end

    test "refuses an empty archive on either side, which is ADR 0030's list as a rule" do
      assert {:error, errors} = Timestamp.new(attrs(anchors: []))
      assert errors == [anchors: {"must hold at least one DER certificate", []}]

      assert {:error, errors} = Timestamp.new(attrs(certificates: []))
      assert errors == [certificates: {"must hold at least one DER certificate", []}]
    end

    test "refuses an archive holding something that is not bytes" do
      assert {:error, errors} = Timestamp.new(attrs(anchors: [:root]))
      assert errors == [anchors: {"must hold DER certificates and nothing else", []}]

      assert {:error, errors} = Timestamp.new(attrs(certificates: [""]))
      assert errors == [certificates: {"must hold DER certificates and nothing else", []}]
    end

    test "refuses an untagged digest, because a bare one cannot be interpreted" do
      for digest <- ["deadbeef", "", "sha256:", nil, :sha256] do
        assert {:error, errors} = Timestamp.new(attrs(digest: digest))

        assert errors == [
                 digest: {"must be a tagged digest, as %{example}", [example: "sha256:<hex>"]}
               ]
      end
    end

    test "refuses an unnamed record, empty bytes and a moment that is not one" do
      assert {:error, [submission_id: _]} = Timestamp.new(attrs(submission_id: ""))
      assert {:error, [token: _]} = Timestamp.new(attrs(token: ""))
      assert {:error, [gen_time: _]} = Timestamp.new(attrs(gen_time: ~N[2026-09-10 08:00:00]))
      assert {:error, [stamped_at: _]} = Timestamp.new(attrs(stamped_at: "now"))
    end

    test "reports every reason at once, in the shape a changeset uses" do
      assert {:error, errors} = Timestamp.new(attrs(submission_id: nil, token: nil, anchors: []))

      assert Keyword.keys(errors) == [:submission_id, :token, :anchors]

      for {_field, {message, opts}} <- errors do
        assert is_binary(message)
        assert is_list(opts)
      end
    end

    test "accepts a keyword list and a map alike" do
      {:ok, from_list} = Timestamp.new(attrs(stamped_at: ~U[2026-09-10 08:00:02Z]))
      {:ok, from_map} = Timestamp.new(Map.new(attrs(stamped_at: ~U[2026-09-10 08:00:02Z])))

      assert from_list == from_map
    end
  end

  describe "validate/1" do
    test "answers [] for one that is usable" do
      assert Timestamp.validate(timestamp!()) == []
    end

    test "refuses anything that is not the struct" do
      for other <- [nil, %{}, "sha256:abc", []] do
        assert Timestamp.validate(other) ==
                 [timestamp: {"must be a %{struct}", [struct: Timestamp]}]
      end
    end
  end

  describe "token_digest/1" do
    test "is the tagged digest of the token's own bytes" do
      timestamp = timestamp!()

      assert Timestamp.token_digest(timestamp) == Integrity.digest(timestamp.token)
    end

    test "distinguishes a re-stamp from a repeat, which is what makes storing one idempotent" do
      first = timestamp!()
      repeat = timestamp!(stamped_at: ~U[2036-01-01 00:00:00Z])
      restamp = timestamp!(token: <<0x30, 0x03, 0x02, 0x01, 0x02>>)

      assert Timestamp.token_digest(first) == Timestamp.token_digest(repeat)
      assert Timestamp.token_digest(first) != Timestamp.token_digest(restamp)
    end
  end

  describe "Inspect" do
    test "reports sizes rather than the token, the chain or nothing at all" do
      shown = inspect(timestamp!())

      assert shown =~ "5 bytes redacted"
      assert shown =~ "anchors: 1"
      assert shown =~ "certificates: 1"
      # The digest is shown, as `EhSurveys.Verification.Seal` shows one: it is
      # what a reader needs in order to say which record this is about.
      assert shown =~ Integrity.digest("canonical bytes")
      refute shown =~ "0x30"
    end

    test "is total over a struct that was never validated" do
      # `EhSurveys.Evidence.Bundle`'s rule: the leak that happens is an error
      # tracker printing a struct, and a struct being printed is often one that
      # is half-built. A chain that is not a list is the case `length/1` would
      # have raised at — from an `Inspect` implementation, which is the one
      # place in a library that must never fail.
      for chain <- [[], nil, "not a list", %{}] do
        shown =
          inspect(%Timestamp{
            submission_id: nil,
            digest: nil,
            token: chain,
            anchors: chain,
            certificates: chain,
            gen_time: nil,
            stamped_at: nil
          })

        assert shown =~ "EhSurveys.Timestamp"
      end
    end
  end

  describe "Client.implemented_by?/1" do
    test "is true of a module that implements the callback" do
      assert Timestamp.Client.implemented_by?(EhSurveys.Store.Conformance.Client)
    end

    test "is false of a module that does not, which is the gate's whole point" do
      refute Timestamp.Client.implemented_by?(EhSurveys.Integrity)
      refute Timestamp.Client.implemented_by?(:"an atom that is not a module")
    end

    test "is false of anything that is not a module" do
      for other <- [42, "MyApp.Timestamps", nil, %{}, fn -> :ok end] do
        refute Timestamp.Client.implemented_by?(other)
      end
    end
  end
end
