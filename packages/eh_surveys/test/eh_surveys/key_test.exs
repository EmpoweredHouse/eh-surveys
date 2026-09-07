defmodule EhSurveys.KeyTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Key

  doctest Key

  test "accepts what canon-v1 §5.1 accepts" do
    for key <- ["a", "a1", "a_b", "consent_given", String.duplicate("a", 64)] do
      assert Key.valid?(key), key
    end
  end

  test "refuses everything else, including the near misses" do
    for key <- [
          "",
          "A",
          "Consent",
          "1a",
          "_a",
          "a-b",
          "a b",
          "a.b",
          "ą",
          String.duplicate("a", 65),
          :consent,
          nil,
          123
        ] do
      refute Key.valid?(key), inspect(key)
    end
  end

  test "the pattern is the frozen one, and is only ever text" do
    assert Key.pattern() == "^[a-z][a-z0-9_]{0,63}$"
  end
end
