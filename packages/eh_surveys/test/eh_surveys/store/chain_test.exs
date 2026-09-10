defmodule EhSurveys.Store.ChainTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Store.Chain

  doctest Chain

  describe "the round trip" do
    test "carries a chain in order, with every byte" do
      chain = [<<0x30, 0x82, 0x01, 0x00>>, :crypto.strong_rand_bytes(1500), <<0x30, 0x00>>]

      assert {:ok, bytes} = Chain.encode(chain)
      assert {:ok, ^chain} = Chain.decode(bytes)
    end

    test "is deterministic, so two equal chains are two equal columns" do
      chain = [<<1, 2, 3>>, <<4, 5>>]

      assert Chain.encode(chain) == Chain.encode(chain)
    end

    test "distinguishes order, which a chain has" do
      {:ok, one} = Chain.encode([<<1>>, <<2>>])
      {:ok, other} = Chain.encode([<<2>>, <<1>>])

      refute one == other
    end

    test "an empty chain round-trips, and whether one is allowed is not this module's rule" do
      assert {:ok, "ehc1"} = Chain.encode([])
      assert {:ok, []} = Chain.decode("ehc1")

      # `EhSurveys.Timestamp` is where an empty archive is refused, because
      # that is the module that knows what an archive is for.
      assert {:error, [anchors: _]} =
               EhSurveys.Timestamp.new(%{
                 submission_id: "sub_1",
                 digest: EhSurveys.Integrity.digest("bytes"),
                 token: <<0x30, 0x00>>,
                 anchors: [],
                 certificates: [<<0x30, 0x01>>],
                 gen_time: ~U[2026-09-10 08:00:00Z]
               })
    end
  end

  describe "encode/1" do
    test "refuses a member that is not DER, naming which one" do
      assert Chain.encode([<<1>>, :not_a_certificate]) ==
               {:error,
                {"a chain holds DER certificates, and %{position} is not one", [position: 1]}}

      assert Chain.encode([<<1>>, <<1::7>>]) ==
               {:error,
                {"a chain holds DER certificates, and %{position} is not one", [position: 1]}}
    end

    test "refuses an empty member, because a zero length is not a certificate" do
      assert Chain.encode([<<1>>, ""]) ==
               {:error, {"a chain holds DER certificates, and %{position} is empty", [position: 1]}}
    end

    test "refuses anything that is not a list" do
      for other <- [nil, "ehc1", %{}] do
        assert Chain.encode(other) ==
                 {:error, {"a chain must be a list of DER certificates", []}}
      end
    end
  end

  describe "decode/1" do
    test "refuses an unknown tag, and says what it found" do
      assert Chain.decode("ehc2" <> <<1::32, 0>>) ==
               {:error,
                {"a stored chain must begin with a known tag; %{tag} is not one", [tag: "ehc2"]}}

      assert Chain.decode("") ==
               {:error,
                {"a stored chain must begin with a known tag; %{tag} is not one", [tag: ""]}}
    end

    test "refuses a truncated frame rather than returning what it has" do
      assert {:error, {message, opts}} = Chain.decode("ehc1" <> <<100::32, "short">>)
      assert message =~ "truncated"
      assert opts == [claimed: 100, present: 5]
    end

    test "refuses a trailing fragment that is not a length" do
      assert {:error, {message, opts}} = Chain.decode("ehc1" <> <<2::32, 1, 2>> <> <<0, 0>>)
      assert message =~ "trailing bytes"
      assert opts == [count: 2]
    end

    test "refuses a zero-length certificate, because it cannot be one" do
      assert Chain.decode("ehc1" <> <<0::32>>) ==
               {:error, {"a stored chain holds a certificate of no length", []}}
    end

    test "refuses anything that is not binary" do
      assert Chain.decode(nil) == {:error, {"a stored chain is binary", []}}
      assert Chain.decode([<<1>>]) == {:error, {"a stored chain is binary", []}}
    end

    test "nothing raises, whatever it is handed" do
      # The rule `EhSurveys.Integrity.verify/2` states for itself: a decoder
      # that raised would turn "this row cannot be read" into an outage on a
      # page that was only trying to display the record beside it. Asserted
      # over the *shape* of the answer, because "it did not raise" is only
      # worth something if what came back is one of the two documented things.
      for bytes <- [
            "ehc1" <> :crypto.strong_rand_bytes(37),
            "ehc1" <> <<0xFFFFFFFF::32>>,
            "ehc1" <> <<0xFFFFFFFF::32, 1, 2, 3>>,
            :crypto.strong_rand_bytes(64),
            "ehc1" <> <<3::32, 1, 2, 3, 9>>,
            "ehc1" <> <<3::32, 1, 2, 3>> <> <<4::32, 1, 2, 3, 4>>
          ] do
        case Chain.decode(bytes) do
          {:ok, chain} ->
            assert Enum.all?(chain, &is_binary/1)

          {:error, {message, opts}} ->
            assert is_binary(message)
            assert Keyword.keyword?(opts)
        end
      end
    end
  end
end
