defmodule EhSurveys.ValidatorTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Validator

  doctest Validator

  describe "length/2" do
    test "measures graphemes, not bytes or code points" do
      # Four bytes, two code points, one grapheme.
      assert Validator.length("é", min: 1, max: 1) == :ok
      assert Validator.length("👨‍👩‍👧", min: 1, max: 1) == :ok
    end

    test "either bound may be absent" do
      assert Validator.length("anything", min: nil, max: nil) == :ok
      assert Validator.length("", []) == :ok
    end

    test "fails below the minimum and above the maximum" do
      assert Validator.length("ab", min: 3, max: nil) ==
               {:error, {"is shorter than %{min} characters", [min: 3]}}

      assert Validator.length("abcd", min: nil, max: 3) ==
               {:error, {"is longer than %{max} characters", [max: 3]}}
    end
  end

  describe "range/2" do
    test "is inclusive at both bounds, and takes integers and decimals" do
      assert Validator.range(1, min: 1, max: 5) == :ok
      assert Validator.range(5, min: 1, max: 5) == :ok
      assert Validator.range(4.999, min: 1, max: 5) == :ok
    end

    test "fails outside either bound" do
      assert Validator.range(0.5, min: 1, max: 5) == {:error, {"is below %{min}", [min: 1]}}
      assert Validator.range(6, min: 1, max: 5) == {:error, {"is above %{max}", [max: 5]}}
    end
  end

  describe "pattern/2" do
    test "requires a full match, not a match somewhere inside" do
      regex = ~r/[a-z]{3}/

      assert Validator.pattern("abc", regex) == :ok

      assert Validator.pattern("xabcx", regex) ==
               {:error, {"does not match %{pattern}", [pattern: "[a-z]{3}"]}}

      assert Validator.pattern("abcd", regex) ==
               {:error, {"does not match %{pattern}", [pattern: "[a-z]{3}"]}}
    end

    test "no pattern accepts anything" do
      assert Validator.pattern("anything at all", nil) == :ok
    end

    test "a non-matching value fails" do
      assert Validator.pattern("123", ~r/[a-z]+/) ==
               {:error, {"does not match %{pattern}", [pattern: "[a-z]+"]}}
    end
  end
end
