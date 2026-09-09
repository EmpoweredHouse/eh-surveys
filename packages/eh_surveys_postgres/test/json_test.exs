defmodule EhSurveys.Postgres.JsonTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Postgres.Json

  doctest Json

  describe "a number" do
    test "is written so that numeric returns it unchanged" do
      assert Json.encode(0) == {:ok, "0"}
      assert Json.encode(-3) == {:ok, "-3"}
      assert Json.encode(37.5) == {:ok, "37.5"}
      assert Json.encode(2.0) == {:ok, "2.0"}
      assert Json.encode(0.1) == {:ok, "0.1"}
    end

    test "loses its exponent when the exponent is positive" do
      # `1.0e10` would come back from a jsonb column as `10000000000`, which is
      # an integer, and `canon-v1` encodes an integer differently from a
      # decimal. Writing it in plain notation is what keeps the record's bytes
      # reproducible from its rows.
      assert Json.encode(1.0e10) == {:ok, "10000000000.0"}
      assert Json.encode(1.5e10) == {:ok, "15000000000.0"}
      assert Json.encode(1.0e5) == {:ok, "100000.0"}
      assert Json.encode(9.0e11) == {:ok, "900000000000.0"}
    end

    test "keeps its exponent when the exponent is negative, which numeric preserves" do
      assert Json.encode(1.0e-5) == {:ok, "1.0e-5"}
    end
  end

  describe "the rest of what a payload holds" do
    test "round-trips through the driver's decoder" do
      for term <- [
            nil,
            true,
            false,
            "text",
            "quotes \" and \\ and \n",
            "unicode ✓",
            [],
            %{},
            [1, "two", [3.5, nil]],
            %{"a" => %{"b" => [true, false]}},
            %{"morning" => ["yes"], "evening" => []}
          ] do
        assert {:ok, text} = Json.encode(term)
        assert Json.decode(text) == {:ok, term}
      end
    end

    test "writes object members in a settled order" do
      assert Json.encode(%{"b" => 1, "a" => 2}) == {:ok, ~s({"a":2,"b":1})}
    end
  end

  describe "what it refuses" do
    test "an atom, which would be read back as a string" do
      assert {:error, {_message, [given: ":yes"]}} = Json.encode(:yes)
      assert {:error, {_message, [given: ":a"]}} = Json.encode(%{a: 1})
      assert {:error, {_message, [given: ":deep"]}} = Json.encode(%{"a" => [:deep]})
    end

    test "a term the format has no representation for" do
      assert {:error, {_message, _options}} = Json.encode(self())
      assert {:error, {_message, _options}} = Json.encode({1, 2})
      assert {:error, {_message, _options}} = Json.encode(~D[2026-09-07])
    end
  end

  describe "decoding" do
    test "a null column is nothing" do
      assert Json.decode(nil) == {:ok, nil}
    end

    test "text that is not JSON is an error rather than an exception" do
      assert Json.decode("{oh dear") == {:error, {"a stored jsonb column does not decode", []}}
    end

    test "something that is not text at all is an error" do
      assert {:error, {message, _options}} = Json.decode(%{"already" => "decoded"})
      assert message =~ "is text"
    end
  end
end
