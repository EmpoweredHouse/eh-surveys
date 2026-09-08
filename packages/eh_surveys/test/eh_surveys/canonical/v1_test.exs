defmodule EhSurveys.Canonical.V1Test do
  use ExUnit.Case, async: true

  alias EhSurveys.Canonical.Error
  alias EhSurveys.Canonical.V1

  doctest V1
  doctest Error

  defp bytes(value), do: value |> V1.encode() |> IO.iodata_to_binary()

  describe "the corpus is the contract, and these are the rules it cannot carry" do
    # `spec/vectors/README.md`: a shared corpus can only hold inputs both
    # runtimes can load, and two rules of canon-v1 fall outside that. Each must
    # be tested at the API level in each implementation's own suite. These are
    # those two tests.

    test "§3.4.3 a lone surrogate has no UTF-8 form and is refused" do
      # Unloadable as a fixture: the JSON escape parses in a UTF-16 runtime and
      # is refused by a UTF-8 one, so a vector carrying it broke the corpus.
      lone = <<0xED, 0xA0, 0x80>>

      refute String.valid?(lone)

      assert_raise Error, ~r/§3\.4\.[23]/, fn -> V1.encode(lone) end
    end

    test "§4.1.5 duplicate keys are refused, and normalisation is how they arise" do
      # No JSON parser preserves a literal duplicate, so the fixture format
      # cannot express one. In a map it is reachable another way: two distinct
      # Elixir keys that are the same key after §3.4.2 NFC.
      composed = "é"
      decomposed = "é"

      refute composed == decomposed
      assert :unicode.characters_to_nfc_binary(decomposed) == composed

      error =
        assert_raise Error, fn -> V1.encode(%{composed => 1, decomposed => 2}) end

      assert error.clause == "4.1.5"
      assert error.message =~ "twice"
    end
  end

  describe "§3.4.2 and §3.4.3 are two different rejections" do
    test "an invalid key is a normalisation failure; an invalid string is not UTF-8" do
      lone = <<0xED, 0xA0, 0x80>>

      key_error = assert_raise Error, fn -> V1.encode(%{lone => 1}) end
      assert key_error.clause == "3.4.2"

      string_error = assert_raise Error, fn -> V1.encode(lone) end
      assert string_error.clause == "3.4.3"
    end
  end

  describe "§3.2 integers" do
    test "render digits, in base ten, with no sign on a non-negative value" do
      assert bytes(0) == "0"
      assert bytes(1) == "1"
      assert bytes(-1) == "-1"
      assert bytes(1_000_000) == "1000000"
      assert bytes(9_007_199_254_740_991) == "9007199254740991"
      assert bytes(-9_007_199_254_740_991) == "-9007199254740991"
    end

    test "never use exponential notation, whatever the magnitude" do
      # §3.2.4 and its note: one major runtime renders 10²¹ as `1e+21`. The
      # bound in §3.2.5 refuses that value first, so the check is that nothing
      # near the bound acquires an exponent either.
      for value <- [1_000_000_000_000_000, 9_007_199_254_740_990] do
        refute bytes(value) =~ "e"
        assert bytes(value) =~ ~r/^-?[0-9]+$/
      end
    end

    test "§3.2.5 a magnitude above 2⁵³−1 is refused" do
      for value <- [9_007_199_254_740_992, -9_007_199_254_740_992] do
        error = assert_raise Error, fn -> V1.encode(value) end
        assert error.clause == "3.2.5"
      end
    end
  end

  describe "§3.3 decimals" do
    test "every worked value in §3.3.11 encodes as the clause says" do
      # The table is normative. Two of its rows are the reason §3.3.4 exists.
      normative = [
        {0.42, "0.42"},
        {0.4200, "0.42"},
        {120.05, "120.05"},
        {7.0, "7"},
        {0.0, "0"},
        {-0.0, "0"},
        {-7.5, "-7.5"},
        {-3.14159, "-3.1416"},
        {0.00005, "0.0001"},
        {-0.00005, "-0.0001"},
        {0.00001, "0"}
      ]

      for {input, expected} <- normative do
        assert bytes(input) == expected, "#{inspect(input)} encoded as #{bytes(input)}"
      end
    end

    test "the half at the scale boundary rounds away from zero, in both directions" do
      # §3.3.4 is normative because two major runtimes disagree here: one rounds
      # −0.5 toward positive infinity, the other away from zero. Taking the
      # absolute value first removes the disagreement.
      assert bytes(0.00005) == "0.0001"
      assert bytes(-0.00005) == "-0.0001"
    end

    test "the obvious implementation raises where this one rejects" do
      # `round(abs(x) * 10_000)` happens to agree with the exact path on the
      # halves in this runtime — the double nearest 0.00005 lies just above the
      # decimal, so the product lands just above 0.5. Where it does not agree is
      # the top of the range: Erlang raises on float overflow rather than
      # yielding an infinity, so the multiplication turns a value this clause
      # exists to *refuse* into an exception.
      big = Enum.random([1.0e308])
      assert_raise ArithmeticError, fn -> round(abs(big) * 10_000) end

      error = assert_raise Error, fn -> V1.encode(1.0e308) end
      assert error.clause == "3.3.10"
    end

    test "§3.3.9 negative zero is encoded as 0, never -0" do
      assert bytes(-0.0) == "0"
      assert bytes(-0.00001) == "0"
    end

    test "§3.3.7 trailing zeros of the fractional part are removed" do
      assert bytes(1.5000) == "1.5"
      assert bytes(1.0) == "1"
      assert bytes(0.1230) == "0.123"
    end

    test "§3.3.10 a decimal beyond what scale 4 carries is refused" do
      for value <- [1.0e15, -1.0e15, 1.0e308] do
        error = assert_raise Error, fn -> V1.encode(value) end
        assert error.clause == "3.3.10"
      end
    end

    test "there is no infinity or NaN to encode in the first place" do
      # Erlang has no non-finite floats: arithmetic raises rather than
      # producing one, and a binary pattern match refuses to construct one.
      # So the encoder needs no clause for them, and this test records why.
      big = Enum.random([1.0e308])
      assert_raise ArithmeticError, fn -> big * 10.0 end
      assert_raise MatchError, fn -> <<_::float-64>> = <<0x7F, 0xF0, 0, 0, 0, 0, 0, 0>> end
    end
  end

  describe "§3.4 strings" do
    test "escape exactly the seven named characters" do
      assert bytes("a\"b") == ~S("a\"b")
      assert bytes("a\\b") == ~S("a\\b")
      assert bytes("a\bb") == ~S("a\bb")
      assert bytes("a\tb") == ~S("a\tb")
      assert bytes("a\nb") == ~S("a\nb")
      assert bytes("a\fb") == ~S("a\fb")
      assert bytes("a\rb") == ~S("a\rb")
    end

    test "escape other control characters as \\u00xx with lowercase hex" do
      assert bytes(<<0x01>>) == ~S("\u0001")
      assert bytes(<<0x1F>>) == ~S("\u001f")
      assert bytes(<<0x0B>>) == ~S("\u000b")

      # Lowercase, per §3.4.5, and §3.4.7 makes the uppercase form invalid.
      refute bytes(<<0x1F>>) =~ "1F"
      refute bytes(<<0x0B>>) =~ "B"
    end

    test "§3.4.6 escape nothing else" do
      assert bytes("a/b") == ~S("a/b")
      assert bytes("") == "\"\""
      assert bytes("  ") == "\"  \""
      assert bytes("😀") == "\"😀\""
      assert bytes("ą") == "\"ą\""
    end

    test "§3.4.2 text is normalised to NFC first" do
      assert bytes("é") == bytes("é")
      assert bytes("ż") == bytes("ż")
    end

    test "an empty string is two quotes" do
      assert bytes("") == ~S("")
    end
  end

  describe "§4 containers" do
    test "an empty object and an empty array" do
      assert bytes(%{}) == "{}"
      assert bytes([]) == "[]"
    end

    test "§4.2.2 array order is preserved exactly" do
      assert bytes([3, 1, 2]) == "[3,1,2]"
      assert bytes(["b", "a"]) == ~S(["b","a"])
    end

    test "§4.1.3 members are ordered by the UTF-8 bytes of their keys" do
      assert bytes(%{"b" => 1, "a" => 2}) == ~S({"a":2,"b":1})
      assert bytes(%{"ab" => 1, "a" => 2}) == ~S({"a":2,"ab":1})
    end

    test "§4.1.4 the astral hazard: a UTF-16 code-unit sort would disagree" do
      # An astral character sorts *after* U+E000–U+FFFF in byte order and
      # *before* it in UTF-16 code-unit order, because its surrogates begin
      # 0xD800. One major runtime sorts that way by default.
      astral = "𐀀"
      bmp = ""

      keys = [astral, bmp]

      byte_order = Enum.sort(keys)
      utf16_order = Enum.sort_by(keys, &:unicode.characters_to_binary(&1, :utf8, :utf16))

      assert byte_order == [bmp, astral]
      assert utf16_order == [astral, bmp]

      refute byte_order == utf16_order,
             "the two orders must differ, or this test proves nothing"

      # The encoder follows byte order, which is what §4.1.3 requires.
      encoded = bytes(%{astral => 1, bmp => 2})
      assert encoded == ~s({"":2,"#{astral}":1})
    end

    test "keys are normalised before they are compared, not after" do
      # Decomposed "é" is `e` + U+0301, which sorts *before* "f" as bytes.
      # Composed it is 0xC3 0xA9, which sorts after. So the normalisation has to
      # happen before the comparison, and this is the pair that shows it.
      decomposed = "é"
      composed = "é"

      assert bytes(%{decomposed => 1, "f" => 2}) == ~s({"f":2,"#{composed}":1})
      assert bytes(%{decomposed => 1, "f" => 2}) == bytes(%{composed => 1, "f" => 2})
    end

    test "a non-string key has no encoding" do
      error = assert_raise Error, fn -> V1.encode(%{1 => "one"}) end
      assert error.clause == "4.1.2"
    end

    test "nesting is encoded to any depth" do
      nested = %{"a" => %{"b" => %{"c" => [%{"d" => 1}]}}}
      assert bytes(nested) == ~S({"a":{"b":{"c":[{"d":1}]}}})
    end
  end

  describe "encode/1 as a function" do
    test "returns iodata, and is flattened once by the caller" do
      encoded = V1.encode(%{"a" => [1, 2], "b" => "x"})

      assert is_list(encoded), "encode/1 returns iodata, not a binary"
      assert IO.iodata_to_binary(encoded) == ~S({"a":[1,2],"b":"x"})
    end

    test "refuses a payload and names the entry point that validates one" do
      payload = %{"canon" => "canon-v1"}

      error = assert_raise Error, fn -> V1.encode(payload) end

      assert error.clause == "6.1"
      assert error.message =~ "encode_payload/1"
    end

    test "refuses a term with no encoding at all" do
      for value <- [:atom, {1, 2}, self(), ~D[2026-09-07]] do
        assert_raise Error, fn -> V1.encode(value) end
      end
    end
  end

  describe "§6 the payload" do
    setup do
      %{payload: payload()}
    end

    test "the fifteen members encode in byte order", %{payload: payload} do
      encoded = payload |> V1.encode_payload() |> IO.iodata_to_binary()

      member_order =
        Regex.scan(~r/"([a-z_]+)":/, encoded)
        |> Enum.map(&Enum.at(&1, 1))
        |> Enum.filter(&(&1 in Map.keys(payload)))
        |> Enum.uniq()

      assert member_order == Enum.sort(Map.keys(payload))
    end

    test "§6.4.1 a select_many answer is sorted, and a ranking is not" do
      sorted =
        payload()
        |> put_question("pets", "select_many")
        |> put_answer("pets", ["dogs", "birds", "cats"])
        |> encode()

      assert sorted =~ ~S("pets":["birds","cats","dogs"])

      ranked =
        payload()
        |> put_question("pets", "ranking")
        |> put_answer("pets", ["dogs", "birds", "cats"])
        |> encode()

      assert ranked =~ ~S("pets":["dogs","birds","cats"])
    end

    test "§6.1.1 a missing member is refused; absence is not null", %{payload: payload} do
      error = assert_raise Error, fn -> V1.encode_payload(Map.delete(payload, "channel")) end

      assert error.clause == "6.1.1"
      assert error.message =~ "channel"
    end

    test "§4.1.6 an unexpected member is refused", %{payload: payload} do
      error = assert_raise Error, fn -> V1.encode_payload(Map.put(payload, "extra", 1)) end
      assert error.clause == "4.1.6"
    end

    test "§6.4.2 answers and the answered path steps are a biconditional", %{payload: payload} do
      orphan = put_in(payload, ["answers", "unasked"], true)
      error = assert_raise Error, fn -> V1.encode_payload(orphan) end
      assert error.clause == "6.4.2"

      dropped = Map.put(payload, "answers", %{})
      error = assert_raise Error, fn -> V1.encode_payload(dropped) end
      assert error.clause == "6.4.2"
    end

    test "§6.6.5 a key twice on the path is refused", %{payload: payload} do
      twice = Map.put(payload, "path", payload["path"] ++ payload["path"])
      error = assert_raise Error, fn -> V1.encode_payload(twice) end
      assert error.clause == "6.6.5"
    end

    test "§5.1 a key outside the alphabet is refused", %{payload: payload} do
      renamed =
        payload
        |> Map.put("answers", %{"Allergy" => true})
        |> Map.put("questions", %{"Allergy" => payload["questions"]["allergy"]})
        |> Map.put("path", [%{"edge" => 0, "outcome" => "answered", "question" => "Allergy"}])

      error = assert_raise Error, fn -> V1.encode_payload(renamed) end
      assert error.message =~ "5.1"
    end

    test "§6.8 a timestamp must be exactly YYYY-MM-DDTHH:MM:SS.sssZ", %{payload: payload} do
      for moment <- [
            "2026-09-07T11:02:04+02:00",
            "2026-09-07T11:02:04.31Z",
            "2026-09-07T11:02:04.3184Z",
            "2026-09-07T11:02:04Z",
            "2026-13-07T11:02:04.318Z",
            "yesterday"
          ] do
        error = assert_raise Error, fn -> V1.encode_payload(put_at(payload, moment)) end
        assert error.clause == "6.8", "#{moment} was accepted or refused for another reason"
      end

      assert is_list(V1.encode_payload(put_at(payload, "2026-09-07T11:02:04.318Z")))
    end

    test "§6.7.1 an ink coordinate outside 0 to 1 is refused" do
      payload =
        payload()
        |> put_question("sign", "signature")
        |> add_step("sign", 0, "answered")
        |> Map.update!(
          "ink",
          &Map.put(&1, "sign", %{"h" => 200, "w" => 400, "strokes" => [[[0.5, 1.5]]]})
        )

      error = assert_raise Error, fn -> V1.encode_payload(payload) end
      assert error.clause == "6.7.1"
    end

    test "§6.6.4 ink and the answered signature steps are a biconditional" do
      payload =
        payload()
        |> Map.put("ink", %{"allergy" => %{"h" => 1, "w" => 1, "strokes" => []}})

      error = assert_raise Error, fn -> V1.encode_payload(payload) end
      assert error.clause == "6.6.4"
    end

    test "§6.6.0 a statement carries only presented" do
      payload =
        payload()
        |> put_question("terms", "statement")
        |> add_step("terms", 0, "answered")

      error = assert_raise Error, fn -> V1.encode_payload(payload) end
      assert error.clause == "6.6.0"
    end

    test "§6.2 an assurance outside the five is refused", %{payload: payload} do
      error =
        assert_raise Error, fn -> V1.encode_payload(Map.put(payload, "assurance", "notarised")) end

      assert error.clause == "6.2"
    end

    test "§6.2.1 channel is never null", %{payload: payload} do
      error = assert_raise Error, fn -> V1.encode_payload(Map.put(payload, "channel", nil)) end
      assert error.clause == "6.2.1"
    end

    test "§6.3 canon names this version", %{payload: payload} do
      error = assert_raise Error, fn -> V1.encode_payload(Map.put(payload, "canon", "canon-v2")) end
      assert error.clause == "6.3"
    end

    test "§6.9 template carries a slug and a positive version", %{payload: payload} do
      for template <- [
            %{"slug" => "Intake", "version" => 1},
            %{"slug" => "intake", "version" => 0},
            %{"slug" => "intake", "version" => "1"},
            %{"slug" => "intake"},
            %{"slug" => "intake", "version" => 1, "extra" => true}
          ] do
        error =
          assert_raise Error, fn -> V1.encode_payload(Map.put(payload, "template", template)) end

        assert error.clause == "6.9"
      end
    end

    test "§6.5 a question carries exactly its five members", %{payload: payload} do
      broken = Map.put(payload, "questions", %{"allergy" => %{"label" => "Only a label"}})
      error = assert_raise Error, fn -> V1.encode_payload(broken) end
      assert error.clause == "6.5"
    end

    test "§6.5.2 an option carries a label as well as a value", %{payload: payload} do
      broken =
        put_in(payload, ["questions", "allergy", "options"], [%{"value" => "yes"}])

      error = assert_raise Error, fn -> V1.encode_payload(broken) end
      assert error.clause == "6.5.2"
    end

    test "a malformed member is refused, and the error names the clause", %{payload: payload} do
      # One table rather than fifteen tests: each row is a member shaped wrongly
      # in the way a payload-building bug actually shapes it, and each names the
      # clause a reader should go and read.
      malformed = [
        {"6.5", &put_in(&1, ["questions", "allergy", "gate"], "mandatory")},
        {"6.5.1", &put_in(&1, ["questions", "allergy", "label"], nil)},
        {"6.5", &put_in(&1, ["questions", "allergy", "hint"], 7)},
        {"6.5", &put_in(&1, ["questions", "allergy", "type"], :boolean)},
        {"6.5.4", &put_in(&1, ["questions", "allergy", "options"], "yes, no")},
        {"6.6", &Map.put(&1, "path", [%{"question" => "allergy"}])},
        {"6.6.1", &Map.put(&1, "path", [step("allergy", "answered", -1)])},
        {"6.6.0", &Map.put(&1, "path", [step("allergy", "abandoned", 0)])},
        {"6.5", &Map.put(&1, "questions", %{})},
        {"6.4", &Map.put(&1, "answers", [])},
        {"6.6", &Map.put(&1, "path", %{})},
        {"6.7", &Map.put(&1, "ink", "none")},
        {"6.1", &Map.put(&1, "identity_method", nil)},
        {"6.1", &Map.put(&1, "signer_role", 7)},
        {"6.3", &Map.put(&1, "flow", nil)}
      ]

      for {clause, mangle} <- malformed do
        mangled = mangle.(payload)

        error = assert_raise Error, fn -> V1.encode_payload(mangled) end

        assert error.clause == clause,
               "expected §#{clause}, got §#{error.clause}: #{error.message}"
      end
    end

    test "a malformed ink capture is refused" do
      base =
        payload()
        |> put_question("sign", "signature")
        |> add_step("sign", 0, "answered")

      malformed = [
        {"6.7", %{"w" => 1}},
        {"6.7.3", %{"h" => 1.0, "w" => 1, "strokes" => []}},
        {"6.7", %{"h" => 1, "w" => 1, "strokes" => "none"}},
        {"6.7", %{"h" => 1, "w" => 1, "strokes" => ["a stroke"]}},
        {"6.7", %{"h" => 1, "w" => 1, "strokes" => [[[0.5]]]}}
      ]

      for {clause, captured} <- malformed do
        mangled = Map.put(base, "ink", %{"sign" => captured})

        error = assert_raise Error, fn -> V1.encode_payload(mangled) end
        assert error.clause == clause, "expected §#{clause}: #{error.message}"
      end
    end

    test "§6.4 a grid row key outside §5.1 is refused" do
      # The row keys become member names in the bytes. Nothing upstream is
      # trusted here: §9.3 has a receiving server re-encode a payload that
      # nothing of ours produced.
      base =
        payload()
        |> put_question("shifts", "grid")
        |> put_answer("shifts", %{"morning" => "yes"})

      assert is_list(V1.encode_payload(base))

      for rows <- [%{"Morning Shift" => "yes"}, %{"1st" => "yes"}, %{"" => "yes"}] do
        error = assert_raise Error, fn -> V1.encode_payload(put_answer(base, "shifts", rows)) end
        assert error.clause == "6.4"
        assert error.message =~ "§5.1"
      end

      error = assert_raise Error, fn -> V1.encode_payload(put_answer(base, "shifts", "yes")) end
      assert error.clause == "6.4"
      assert error.message =~ "object of rows"
    end

    test "§4.1.6 a renamed member is reported as both halves", %{payload: payload} do
      renamed = payload |> Map.delete("signer_role") |> Map.put("signer", nil)

      error = assert_raise Error, fn -> V1.encode_payload(renamed) end

      assert error.clause == "4.1.6"
      assert error.message =~ "signer"
      assert error.message =~ "signer_role"
      assert error.message =~ "renamed"
    end

    test "a payload that is not an object is refused" do
      assert_raise Error, fn -> V1.encode_payload([]) end
    end
  end

  # --- fixtures --------------------------------------------------------------

  defp payload do
    %{
      "answers" => %{"allergy" => true},
      "assurance" => "sealed",
      "canon" => "canon-v1",
      "channel" => "kiosk",
      "device_ref" => nil,
      "flow" => "flow-v1",
      "identity_method" => "session",
      "ink" => %{},
      "operator_ref" => nil,
      "path" => [%{"edge" => 0, "outcome" => "answered", "question" => "allergy"}],
      "questions" => %{
        "allergy" => %{
          "gate" => "required",
          "hint" => nil,
          "label" => "Any drug allergies?",
          "options" => nil,
          "type" => "boolean"
        }
      },
      "signer_role" => nil,
      "subject_ref" => nil,
      "submitted_at" => "2026-09-07T11:02:04.318Z",
      "template" => %{"slug" => "intake", "version" => 3}
    }
  end

  defp put_question(payload, key, type) do
    question = %{
      "gate" => "optional",
      "hint" => nil,
      "label" => "A #{type}",
      "options" => nil,
      "type" => type
    }

    payload
    |> Map.update!("questions", &Map.put(&1, key, question))
    |> add_step(key, 0, if(type == "statement", do: "presented", else: "answered"))
  end

  defp add_step(payload, key, edge, outcome) do
    step = %{"edge" => edge, "outcome" => outcome, "question" => key}

    Map.update!(payload, "path", fn steps ->
      Enum.reject(steps, &(&1["question"] == key)) ++ [step]
    end)
  end

  defp put_answer(payload, key, value) do
    Map.update!(payload, "answers", &Map.put(&1, key, value))
  end

  defp put_at(payload, moment), do: Map.put(payload, "submitted_at", moment)

  defp step(key, outcome, edge), do: %{"edge" => edge, "outcome" => outcome, "question" => key}

  defp encode(payload), do: payload |> V1.encode_payload() |> IO.iodata_to_binary()
end
