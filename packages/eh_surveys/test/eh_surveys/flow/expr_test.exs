defmodule EhSurveys.Flow.ExprTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Flow.Error
  alias EhSurveys.Flow.Expr

  doctest Expr
  doctest Error

  defp parse!(raw) do
    {:ok, expr} = Expr.parse(raw)
    expr
  end

  defp evaluate(raw, answers), do: Expr.evaluate(parse!(raw), answers)

  describe "the grammar of §4.1.1" do
    test "accepts every operator the document lists, and nothing else" do
      for op <- ~w(eq ne lt lte gt gte) do
        assert {:ok, {:cmp, _tag, "a", 1}} = Expr.parse([op, "a", 1])
      end

      for op <- ~w(in not_in) do
        assert {:ok, {:member, _tag, "a", ["x"]}} = Expr.parse([op, "a", ["x"]])
      end

      assert {:ok, {:contains, "a", "x"}} = Expr.parse(["contains", "a", "x"])
      assert {:ok, {:presence, :answered, "a"}} = Expr.parse(["answered", "a"])
      assert {:ok, {:presence, :blank, "a"}} = Expr.parse(["blank", "a"])
      assert {:ok, {:not, {:cmp, :eq, "a", true}}} = Expr.parse(["not", ["eq", "a", true]])
      assert {:ok, {:all, []}} = Expr.parse(["all", []])
      assert {:ok, {:any, []}} = Expr.parse(["any", []])
    end

    test "refuses an operator outside it, which is how §4.4.1 is enforced" do
      assert {:error, {message, _opts}} = Expr.parse(["add", "a", 1])
      assert message =~ "is not a guard in the grammar"
    end

    test "refuses a reference that is not a question key" do
      for ref <- [["add", "a", 1], :a, "Not_A_Key", 1, nil] do
        assert {:error, {"a reference is a question key, not %{ref}", _opts}} =
                 Expr.parse(["eq", ref, 1])
      end
    end

    test "refuses a literal outside the four kinds" do
      assert {:error, {"%{value} is not a literal", _opts}} = Expr.parse(["eq", "a", %{}])
      assert {:error, {"%{value} is not a literal", _opts}} = Expr.parse(["in", "a", [%{}]])
    end

    test "refuses an empty membership list, per §4.1.3" do
      assert Expr.parse(["in", "a", []]) ==
               {:error, {"a membership list must be non-empty", []}}
    end

    test "refuses a malformed operand inside a connective rather than dropping it" do
      assert {:error, {message, _opts}} = Expr.parse(["all", [["eq", "a", true], ["nope"]]])
      assert message =~ "is not a guard"
    end

    test "null is a literal, because §4.1.1 lists it" do
      assert {:ok, {:cmp, :eq, "a", nil}} = Expr.parse(["eq", "a", nil])
    end
  end

  describe "references/1" do
    test "is what flow_edge_deps is built from: sorted, without repeats" do
      guard =
        parse!([
          "all",
          [
            ["eq", "b", 1],
            ["not", ["blank", "a"]],
            ["any", [["in", "c", ["x"]], ["eq", "b", 2]]]
          ]
        ])

      assert Expr.references(guard) == ["a", "b", "c"]
    end
  end

  describe "§4.3.1, the type table" do
    defp check(guard, metadata), do: Expr.check(parse!(guard), metadata)

    defp meta(type, options \\ nil), do: %{"a" => %{type: type, options: options}}

    test "an untyped reference is not checked, because the table needs a type" do
      assert check(["gte", "a", 8], %{}) == :ok
      assert check(["gte", "a", 8], meta(nil)) == :ok
    end

    test "boolean and consent take equality against a boolean and nothing else" do
      for type <- ~w(boolean consent) do
        assert check(["eq", "a", true], meta(type)) == :ok
        assert check(["ne", "a", false], meta(type)) == :ok
        assert {:error, {message, _opts}} = check(["gte", "a", 8], meta(type))
        assert message =~ "is not defined for"
        assert {:error, _error} = check(["eq", "a", "true"], meta(type))
      end
    end

    test "number takes a decimal, and scale takes only an integer" do
      assert check(["gt", "a", 1.5], meta("number")) == :ok
      assert check(["gt", "a", 2], meta("scale")) == :ok

      assert {:error, {"%{literal} is not comparable with %{ref} under %{op}", opts}} =
               check(["gt", "a", 1.5], meta("scale"))

      assert opts[:literal] == 1.5
    end

    test "date and time order lexicographically over their canonical text (§4.3.3)" do
      for type <- ~w(date time) do
        assert check(["lt", "a", "2026-01-01"], meta(type)) == :ok
        assert {:error, _error} = check(["lt", "a", 20_260_101], meta(type))
      end
    end

    test "the multi-valued types take contains and nothing else" do
      for type <- ~w(select_many ranking grid) do
        assert check(["contains", "a", "x"], meta(type)) == :ok
        assert {:error, _error} = check(["eq", "a", "x"], meta(type))
      end
    end

    test "the types that solicit nothing to compare take no operator at all" do
      for type <- ~w(attachment signature statement) do
        assert {:error, _error} = check(["eq", "a", "x"], meta(type))
        assert {:error, _error} = check(["contains", "a", "x"], meta(type))
      end
    end

    test "presence operators are exempt, because they are total for every type" do
      for type <- Expr.typed() do
        assert check(["answered", "a"], meta(type)) == :ok
        assert check(["blank", "a"], meta(type)) == :ok
      end
    end

    test "null is a literal the grammar allows and no type accepts" do
      # §4.1.1 lists it; §4.3.1's table has no cell for it. Both are true, and
      # the consequence is that a null literal against a declared type is an
      # authoring error rather than a parse error.
      assert {:ok, _expr} = Expr.parse(["eq", "a", nil])
      assert {:error, _error} = check(["eq", "a", nil], meta("boolean"))
      assert check(["eq", "a", nil], meta(nil)) == :ok
    end

    test "a declaration that states no type is untyped, not a crash" do
      assert check(["eq", "a", 1], %{"a" => %{options: ["x"]}}) == :ok
      assert check(["eq", "a", 1], %{"a" => %{}}) == :ok
    end

    test "a declaration that is not a map is refused rather than waved through" do
      assert {:error, {"%{ref} declares %{declared}, which is not what a question declares", o}} =
               check(["eq", "a", 1], %{"a" => "boolean"})

      assert o[:ref] == "a"
    end

    test "a host name still fails closed without its protocol declaration" do
      assert {:error, {message, opts}} = check(["eq", "a", "x"], meta("host_colour_picker"))
      assert message =~ "no guard operators are defined"
      assert opts[:type] == "host_colour_picker"

      declared = %{
        "a" => %{type: "host_colour_picker", options: nil, guard_operators: %{eq: [:string]}}
      }

      assert check(["eq", "a", "x"], declared) == :ok
      assert {:error, _} = check(["lt", "a", "x"], declared)
    end

    test "a literal that is not a declared option can never hold, per §4.3.2" do
      assert check(["eq", "a", "cats"], meta("select_one", ~w(cats dogs))) == :ok

      assert {:error, {"%{literal} is not one of the options %{ref} declares", opts}} =
               check(["eq", "a", "fish"], meta("select_one", ~w(cats dogs)))

      assert opts[:literal] == "fish"
      assert {:error, _error} = check(["in", "a", ["cats", "fish"]], meta("select_one", ~w(cats)))
    end

    test "checks descend through the connectives" do
      guard = ["all", [["answered", "a"], ["not", ["eq", "a", "fish"]]]]
      assert {:error, _error} = check(guard, meta("select_one", ~w(cats)))
    end
  end

  describe "§5.2, the truth tables" do
    test "not maps the three values as §5.2.1 states" do
      assert evaluate(["not", ["eq", "a", true]], %{"a" => true}) == false
      assert evaluate(["not", ["eq", "a", true]], %{"a" => false}) == true
      assert evaluate(["not", ["eq", "a", true]], %{}) == :unknown
    end

    test "all is false with any false, unknown with any unknown, true otherwise" do
      both = ["all", [["eq", "a", true], ["eq", "b", true]]]

      assert evaluate(both, %{"a" => true, "b" => true}) == true
      assert evaluate(both, %{"a" => false, "b" => true}) == false
      assert evaluate(both, %{"a" => true}) == :unknown
      assert evaluate(both, %{}) == :unknown
    end

    test "any is true with any true, unknown with any unknown, false otherwise" do
      either = ["any", [["eq", "a", true], ["eq", "b", true]]]

      assert evaluate(either, %{"a" => true, "b" => false}) == true
      assert evaluate(either, %{"a" => false, "b" => false}) == false
      assert evaluate(either, %{"a" => false}) == :unknown
      assert evaluate(either, %{}) == :unknown
    end

    test "all of nothing is true and any of nothing is false, per §5.2.4" do
      assert evaluate(["all", []], %{}) == true
      assert evaluate(["any", []], %{}) == false
    end

    test "a false after an unknown still makes all false, which §5.2.5 forbids skipping" do
      # The order matters: stopping at the first unknown would answer
      # :unknown here, and a later false changes the result.
      guard = ["all", [["eq", "a", true], ["eq", "b", true]]]
      assert evaluate(guard, %{"b" => false}) == false

      # And the mirror image for any.
      assert evaluate(["any", [["eq", "a", true], ["eq", "b", true]]], %{"b" => true}) == true
    end

    test "unknown never collapses to false, which §5.1.3 calls the likeliest defect" do
      assert evaluate(["eq", "a", true], %{}) != false
      assert evaluate(["in", "a", ["x"]], %{}) != false
      assert evaluate(["contains", "a", "x"], %{}) != false
      assert evaluate(["ne", "a", true], %{}) != false
    end
  end

  describe "§5.4, the presence operators" do
    test "are total: never unknown, for any state of the answer set" do
      for guard <- [["answered", "a"], ["blank", "a"]] do
        assert evaluate(guard, %{}) in [true, false]
        assert evaluate(guard, %{"a" => nil}) in [true, false]
        assert evaluate(guard, %{"a" => "x"}) in [true, false]
      end
    end

    test "blank is the exact negation of answered" do
      for answers <- [%{}, %{"a" => nil}, %{"a" => false}, %{"b" => 1}] do
        assert evaluate(["answered", "a"], answers) ==
                 not evaluate(["blank", "a"], answers)
      end
    end
  end

  describe "§5.3, comparison and membership" do
    test "an unanswered reference is unknown, never false" do
      assert evaluate(["eq", "a", 1], %{"b" => 1}) == :unknown
    end

    test "numbers compare by value and not by representation, per §4.3.4" do
      assert evaluate(["eq", "a", 1], %{"a" => 1.0}) == true
      assert evaluate(["gte", "a", 1], %{"a" => 1.0}) == true
      assert evaluate(["lt", "a", 1.5], %{"a" => 1}) == true
    end

    test "a boolean answer is not the number one" do
      assert_raise Error, fn -> evaluate(["eq", "a", 1], %{"a" => true}) end
    end

    test "date and time order as text, which is chronological for those forms" do
      assert evaluate(["lt", "a", "2026-01-02"], %{"a" => "2026-01-01"}) == true
      assert evaluate(["gt", "a", "09:00"], %{"a" => "10:00"}) == true
    end

    test "ne is the negation of eq, for a present answer" do
      assert evaluate(["ne", "a", true], %{"a" => false}) == true
      assert evaluate(["ne", "a", true], %{"a" => true}) == false
    end

    test "every ordering operator, so none of the four is the odd one out" do
      assert evaluate(["lt", "a", 5], %{"a" => 4}) == true
      assert evaluate(["lte", "a", 5], %{"a" => 5}) == true
      assert evaluate(["gt", "a", 5], %{"a" => 6}) == true
      assert evaluate(["gte", "a", 5], %{"a" => 5}) == true
      assert evaluate(["lte", "a", 5], %{"a" => 6}) == false
    end

    test "membership and its negation" do
      assert evaluate(["in", "a", ["x", "y"]], %{"a" => "y"}) == true
      assert evaluate(["not_in", "a", ["x", "y"]], %{"a" => "z"}) == true
      assert evaluate(["not_in", "a", ["x", "y"]], %{"a" => "x"}) == false
    end

    test "contains reads a multi-valued answer, including a grid's rows" do
      assert evaluate(["contains", "a", "cats"], %{"a" => ["dogs", "cats"]}) == true
      assert evaluate(["contains", "a", "fish"], %{"a" => ["dogs", "cats"]}) == false

      grid = %{"morning" => ["yes"], "evening" => ["no"]}
      assert evaluate(["contains", "a", "yes"], %{"a" => grid}) == true
      assert evaluate(["contains", "a", "yes"], %{"a" => %{"morning" => "yes"}}) == true
    end
  end

  describe "§5.3.4, the comparison that cannot arise" do
    test "raises rather than answering unknown or false for an ordering" do
      assert_raise Error, ~r/flow-v1 §5.3.4/, fn ->
        evaluate(["gte", "a", 8], %{"a" => "yes"})
      end
    end

    test "raises for contains against a single-valued answer" do
      assert_raise Error, ~r/flow-v1 §5.3.4/, fn ->
        evaluate(["contains", "a", "x"], %{"a" => "x"})
      end
    end

    test "the message names the node, because the fix is in the definition" do
      error =
        assert_raise Error, fn -> evaluate(["lt", "a", 3], %{"a" => "three"}) end

      assert error.clause == "5.3.4"
      assert error.message =~ "a"
      assert error.message =~ "compiled"
    end
  end

  describe "an absent guard" do
    test "is true, per §5.5.1" do
      assert Expr.evaluate(nil, %{}) == true
    end
  end

  test "equality and membership reject incompatible values before selecting a route" do
    for guard <- [["eq", "a", "x"], ["ne", "a", "x"], ["in", "a", ["x"]], ["not_in", "a", ["x"]]] do
      assert_raise Error, fn -> evaluate(guard, %{"a" => 42}) end
    end
  end

  test "a malformed options declaration returns an error" do
    {:ok, expr} = Expr.parse(["eq", "a", "x"])
    assert {:error, _} = Expr.check(expr, %{"a" => %{type: "select_one", options: 42}})
  end

  test "invariant exceptions do not disclose raw answers" do
    for guard <- [["gt", "a", 1], ["eq", "a", 1], ["contains", "a", "x"]] do
      error = assert_raise Error, fn -> evaluate(guard, %{"a" => "private medical answer"}) end
      refute Exception.message(error) =~ "private medical answer"
      assert Exception.message(error) =~ "string"
    end
  end

  test "membership and containment check every value, including values after a match" do
    assert_raise Error, fn -> evaluate(["in", "a", [1, "x"]], %{"a" => 1}) end

    for answer <- [["x", 42], %{"row" => ["x", false]}] do
      assert_raise Error, fn -> evaluate(["contains", "a", "x"], %{"a" => answer}) end
    end

    for answer <- [nil, [], %{}, :unsupported] do
      assert_raise Error, fn -> evaluate(["eq", "a", "x"], %{"a" => answer}) end
    end
  end
end
