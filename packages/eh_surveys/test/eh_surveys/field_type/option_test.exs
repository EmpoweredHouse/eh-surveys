defmodule EhSurveys.FieldType.OptionTest do
  use ExUnit.Case, async: true

  alias EhSurveys.FieldType.Option

  doctest Option

  test "builds an option from a stored map" do
    assert Option.new(%{"value" => "a", "label" => "A"}) ==
             {:ok, %Option{value: "a", label: "A"}}
  end

  test "refuses an empty or non-string value and label" do
    assert Option.new(%{"value" => "", "label" => "A"}) ==
             {:error, {"option value must be a non-empty string", []}}

    assert Option.new(%{"value" => 1, "label" => "A"}) ==
             {:error, {"option value must be a non-empty string", []}}

    assert Option.new(%{"value" => "a", "label" => ""}) ==
             {:error, {"option label must be a non-empty string", []}}

    assert {:error, {"an option is %{shape}", _}} = Option.new(%{"label" => "A"})
    assert {:error, {"an option is %{shape}", _}} = Option.new("a")
  end

  test "refuses duplicate values rather than deduplicating them" do
    raw = [
      %{"value" => "a", "label" => "First"},
      %{"value" => "a", "label" => "Second"}
    ]

    assert Option.list(raw) == {:error, {"duplicate option value %{value}", [value: "a"]}}
  end

  test "refuses an empty list and a non-list, and reports the first bad option" do
    assert Option.list([]) == {:error, {"options must be a non-empty list", []}}
    assert Option.list(nil) == {:error, {"options must be a non-empty list", []}}

    assert Option.list([%{"value" => "a", "label" => "A"}, %{"value" => "", "label" => "B"}]) ==
             {:error, {"option value must be a non-empty string", []}}
  end

  test "keeps presentation order, which is part of the record" do
    raw = [
      %{"value" => "zebra", "label" => "Zebra"},
      %{"value" => "apple", "label" => "Apple"}
    ]

    assert {:ok, options} = Option.list(raw)
    assert Option.values(options) == ["zebra", "apple"]
  end

  test "@enforce_keys makes a half-built option impossible" do
    assert_raise ArgumentError, fn -> struct!(Option, value: "a") end
  end
end
