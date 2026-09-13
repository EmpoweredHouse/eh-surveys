defmodule EhSurveys.Tsa.DerTest do
  @moduledoc """
  The reader is strict, and this is where that is more than a claim.

  A parser that accepts two encodings of one value is a parser two parties can
  disagree through, and the disagreement lands on whether a record's signature
  covers what somebody thinks it covers. So every encoding DER forbids is
  refused here rather than tolerated — and each refusal is exercised, because
  an unexercised refusal is a branch nobody has ever run in a module a record's
  proof goes through.

  The encoder half is exercised by `EhSurveys.Tsa.TokenTest`'s strongest
  assertion, that a request is bit-identical to an independent
  implementation's. What is asserted here is what that comparison cannot show:
  the boundaries.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Tsa.Der

  # Opaque to the compiler on purpose: written inline, both of the calls that
  # use these are warnings, and this package's gates make a warning an error.
  defp empty_map, do: Map.new([])
  defp zero, do: byte_size(<<>>)

  defp refuse!(bytes, message) do
    error = assert_raise Der.Error, fn -> Der.read_only!(bytes) end
    assert error.message =~ message
    error
  end

  describe "lengths" do
    test "a short form reads its own count of octets" do
      assert {%Der{tag: 0x04, contents: "ab"}, <<>>} = Der.read!(<<0x04, 0x02, ?a, ?b>>)
    end

    test "an indefinite length is refused, because DER has no such thing" do
      refuse!(<<0x30, 0x80, 0x00, 0x00>>, "indefinite length")
    end

    test "the reserved form is refused" do
      refuse!(<<0x30, 0xFF, 0x00>>, "reserved length form")
    end

    test "a long form that could have been short is not minimal" do
      # `81 05` says "five octets, encoded the long way", and DER permits only
      # `05`. Two encodings of one length is one too many.
      refuse!(<<0x04, 0x81, 0x05, 1, 2, 3, 4, 5>>, "not minimal")
    end

    test "a long form with a leading zero octet is not minimal either" do
      refuse!(<<0x04, 0x82, 0x00, 0x80>>, "leading zero octet")
    end

    test "a length spanning more octets than anything we will parse is refused" do
      refuse!(<<0x04, 0x89>> <> :binary.copy(<<0xFF>>, 9), "beyond anything")
    end

    test "a truncated length field, and a truncated value, are both refused" do
      refuse!(<<0x04, 0x82, 0x01>>, "length field truncated")
      refuse!(<<0x04, 0x05, 1, 2>>, "value truncated")
      refuse!(<<0x04>>, "length field truncated")
    end

    test "the long form is accepted where it is the minimal one" do
      body = :binary.copy(<<0xAB>>, 200)
      assert %Der{contents: ^body} = Der.read_only!(<<0x04, 0x81, 200>> <> body)
    end
  end

  describe "tags" do
    test "the high-tag-number form is refused rather than half-read" do
      # Reading the continuation octet as a length would produce a value with
      # the wrong contents and the wrong `raw` instead of an error, which is
      # the worst of the three possible behaviours. Nothing in CMS or RFC 3161
      # uses a tag above 30.
      refuse!(<<0x3F, 0x81, 0x02, 0x00, 0x00>>, "high-tag-number")
    end

    test "no value at all is an error and not an empty one" do
      refuse!(<<>>, "input is empty")
    end

    test "trailing bytes after a complete value are refused" do
      refuse!(<<0x04, 0x01, ?a, 0x04>>, "trailing bytes")
    end

    test "assert_tag! asserts and says which tag it wanted" do
      value = Der.read_only!(<<0x04, 0x01, ?a>>)

      assert Der.assert_tag!(value, 0x04, "OCTET STRING") == :ok

      error = assert_raise Der.Error, fn -> Der.assert_tag!(value, 0x30, "SEQUENCE") end
      assert error.message == "SEQUENCE: expected tag 0x30, found 0x4"
    end
  end

  describe "primitives" do
    test "an INTEGER is read at any width, and signed" do
      assert Der.integer!(Der.read_only!(<<0x02, 0x01, 0x7F>>)) == 127
      assert Der.integer!(Der.read_only!(<<0x02, 0x01, 0xFF>>)) == -1
      assert Der.integer!(Der.read_only!(<<0x02, 0x09, 1, 0, 0, 0, 0, 0, 0, 0, 0>>)) > 0
    end

    test "an INTEGER with no content octets is refused" do
      assert_raise Der.Error, ~r/no content octets/, fn ->
        Der.integer!(Der.read_only!(<<0x02, 0x00>>))
      end
    end

    test "a BOOLEAN is one of DER's two, and nothing else" do
      assert Der.boolean!(Der.read_only!(<<0x01, 0x01, 0xFF>>))
      refute Der.boolean!(Der.read_only!(<<0x01, 0x01, 0x00>>))

      assert_raise Der.Error, ~r/not a DER boolean/, fn ->
        Der.boolean!(Der.read_only!(<<0x01, 0x01, 0x01>>))
      end
    end

    test "a BIT STRING with unused bits is refused, because we would drop them" do
      assert Der.bit_string!(Der.read_only!(<<0x03, 0x02, 0x00, 0xAB>>)) == <<0xAB>>

      assert_raise Der.Error, ~r/unused bits/, fn ->
        Der.bit_string!(Der.read_only!(<<0x03, 0x02, 0x03, 0xA8>>))
      end
    end

    test "every reader says which tag it wanted when handed another" do
      value = Der.read_only!(<<0x04, 0x01, ?a>>)

      for {reader, wanted} <- [
            {&Der.integer!/1, "INTEGER"},
            {&Der.boolean!/1, "BOOLEAN"},
            {&Der.bit_string!/1, "BIT STRING"},
            {&Der.oid!/1, "OBJECT IDENTIFIER"},
            {&Der.generalized_time!/1, "GeneralizedTime"}
          ] do
        error = assert_raise Der.Error, fn -> reader.(value) end
        assert error.message =~ wanted
      end

      assert_raise Der.Error, ~r/OCTET STRING/, fn ->
        Der.octet_string!(Der.read_only!(<<0x02, 0x01, 0x01>>))
      end
    end
  end

  describe "object identifiers" do
    test "the three arcs are read, and the round trip is exact" do
      for dotted <- [
            "1.2.840.113549.1.7.2",
            "2.16.840.1.101.3.4.2.1",
            "1.3.6.1.5.5.7.3.8",
            "0.0",
            "1.39",
            "2.100.3"
          ] do
        assert Der.oid!(Der.read_only!(Der.encode_oid(dotted))) == dotted
      end
    end

    test "the first subidentifier is a varint, not an octet" do
      # `2.999` is `arc1 * 40 + arc2` = 1079, which spans two octets. Reading
      # it as one parses every identifier this package needs and misreads a
      # legitimate one — and the encoder had the same bug at the other end.
      assert Der.oid!(Der.read_only!(Der.encode_oid("2.999"))) == "2.999"
      assert Der.encode_oid("2.999") == <<0x06, 0x02, 0x88, 0x37>>
    end

    test "an identifier with no content, or ending mid-subidentifier, is refused" do
      assert_raise Der.Error, ~r/with no content/, fn ->
        Der.oid!(Der.read_only!(<<0x06, 0x00>>))
      end

      assert_raise Der.Error, ~r/mid-subidentifier/, fn ->
        Der.oid!(Der.read_only!(<<0x06, 0x02, 0x2A, 0x81>>))
      end
    end

    test "a subidentifier padded with a leading zero group is refused" do
      # `80 01` and `01` are the same number; DER permits the second only.
      assert_raise Der.Error, ~r/not minimally encoded/, fn ->
        Der.oid!(Der.read_only!(<<0x06, 0x03, 0x2A, 0x80, 0x01>>))
      end
    end
  end

  describe "GeneralizedTime" do
    defp time!(text), do: Der.generalized_time!(Der.read_only!(Der.encode(0x18, text)))

    test "no fraction, and each width DER permits, keep the text they came with" do
      assert {~U[2026-01-02 03:04:05Z], "20260102030405Z"} = time!("20260102030405Z")
      assert {~U[2026-01-02 03:04:05.7Z], "20260102030405.7Z"} = time!("20260102030405.7Z")
      assert {~U[2026-01-02 03:04:05.79Z], "20260102030405.79Z"} = time!("20260102030405.79Z")

      assert {~U[2026-01-02 03:04:05.123Z], "20260102030405.123Z"} =
               time!("20260102030405.123Z")
    end

    test "a fraction finer than microseconds is truncated rather than refused" do
      assert {moment, text} = time!("20260102030405.1234567Z")
      assert text == "20260102030405.1234567Z"
      assert moment == ~U[2026-01-02 03:04:05.123456Z]
    end

    test "a trailing zero in the fraction is refused, because DER forbids it" do
      assert_raise Der.Error, ~r/trailing zero/, fn -> time!("20260102030405.790Z") end
      assert_raise Der.Error, ~r/trailing zero/, fn -> time!("20260102030405.10Z") end
    end

    test "an empty fraction, a local time and a nonsense date are refused" do
      # A point with no digits after it is refused as not being DER at all,
      # one line earlier than the fraction reader: the pattern requires a
      # digit, which is the same answer from a better place.
      assert_raise Der.Error, ~r/is not DER/, fn -> time!("20260102030405.Z") end
      assert_raise Der.Error, ~r/is not DER/, fn -> time!("20260102030405+0100") end
      assert_raise Der.Error, ~r/is not DER/, fn -> time!("20260102030405") end
      assert_raise Der.Error, ~r/is not DER/, fn -> time!("ABCDEFGHIJKLMNZ") end
      # Fourteen digits and a `Z`, and not a moment: the pattern cannot tell and
      # the calendar can.
      assert_raise Der.Error, ~r/is not a moment/, fn -> time!("20261302030405Z") end
      assert_raise Der.Error, ~r/is not a moment/, fn -> time!("20260230030405Z") end
    end
  end

  describe "encoding" do
    test "an INTEGER gets a leading zero only when it would otherwise be negative" do
      assert Der.encode_integer(127) == <<0x02, 0x01, 0x7F>>
      assert Der.encode_integer(128) == <<0x02, 0x02, 0x00, 0x80>>
      assert Der.encode_integer(0) == <<0x02, 0x01, 0x00>>
    end

    test "a length is encoded in the minimal form the reader demands" do
      assert Der.read_only!(Der.encode(0x04, :binary.copy(<<1>>, 127))).contents |> byte_size() ==
               127

      assert Der.read_only!(Der.encode(0x04, :binary.copy(<<1>>, 128))).contents |> byte_size() ==
               128

      assert Der.read_only!(Der.encode(0x04, :binary.copy(<<1>>, 70_000))).contents
             |> byte_size() == 70_000
    end

    test "re-tagging keeps the contents and changes only the tag" do
      # The one caller and the one reason: CMS carries `signedAttrs` as
      # `[0] IMPLICIT SET OF`, and the signature was taken over the same
      # attributes tagged as a plain `SET OF`. Re-tagging cannot disagree with
      # the signer about what was signed; re-encoding can.
      implicit = Der.read_only!(Der.encode(Der.context_tag(0), <<0x04, 0x01, ?a>>))

      assert Der.retag(implicit, Der.set_tag()) == <<0x31, 0x03, 0x04, 0x01, ?a>>
      assert Der.read_only!(Der.retag(implicit, Der.set_tag())).contents == implicit.contents
    end

    test "the tag helpers are the ones the parsers name" do
      assert Der.sequence_tag() == 0x30
      assert Der.set_tag() == 0x31
      assert Der.context_tag(0) == 0xA0
      assert Der.context_tag(3) == 0xA3
      assert_raise FunctionClauseError, fn -> Der.context_tag(31) end
    end

    test "children! reads every value inside a constructed one, in order" do
      der =
        Der.encode_sequence([Der.encode_integer(1), Der.encode_oid("1.2"), Der.encode(0x05, "")])

      assert [%Der{tag: 0x02}, %Der{tag: 0x06}, %Der{tag: 0x05}] =
               Der.children!(Der.read_only!(der))
    end
  end

  describe "reading/1" do
    test "turns a raise into an answer, which is what a boundary is for" do
      assert Der.reading(fn -> {:ok, :parsed} end) == {:ok, :parsed}

      assert {:error, {:malformed, message}} =
               Der.reading(fn -> Der.read_only!(<<0x30, 0x80, 0, 0>>) end)

      assert message =~ "indefinite length"
    end

    test "a well-formed value of the wrong shape is the same class of answer" do
      # `EhSurveys.Integrity.verify/2`'s rule: a verification function that
      # raised would turn "this cannot be checked" into an outage on a page
      # that was only trying to display a record.
      for raise_it <- [
            fn -> [_one] = Der.children!(Der.read_only!(Der.encode_sequence([]))) end,
            fn -> Der.integer!(Der.read_only!(<<0x04, 0x01, ?a>>)) end,
            fn -> raise ArgumentError, "an EC point without its curve" end,
            fn -> Map.fetch!(empty_map(), :missing) end
          ] do
        assert match?({:error, {:malformed, _}}, Der.reading(raise_it))
      end
    end

    test "and a defect in this module is not swallowed as malformed input" do
      # The list `reading/1` rescues is the list of ways *bytes* can be wrong.
      # A missing function or a bad arithmetic is a defect here, and reporting
      # it as "your token is malformed" would send whoever reads the log to the
      # wrong file — for a token that may be perfectly good.
      assert_raise UndefinedFunctionError, fn ->
        Der.reading(fn -> apply(Der, :no_such_function, []) end)
      end

      assert_raise ArithmeticError, fn -> Der.reading(fn -> 1 / zero() end) end
    end
  end
end
