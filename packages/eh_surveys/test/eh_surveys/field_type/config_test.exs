# Two host loaders: one that owns a type and declares where its options live,
# and one that owns nothing, so the chain has something to walk past.
defmodule EhSurveys.FieldType.ConfigTest.PigeonLoader do
  @moduledoc false
  @behaviour EhSurveys.FieldType.Loader

  @impl true
  def from_row(%{"type" => "carrier_pigeon"}), do: {:ok, %URI{}}
  def from_row(_row), do: :unknown

  @impl true
  def option_keys("carrier_pigeon"), do: %{choice: "coops"}
  def option_keys(_name), do: :unknown
end

defmodule EhSurveys.FieldType.ConfigTest.SilentLoader do
  @moduledoc false
  @behaviour EhSurveys.FieldType.Loader

  @impl true
  def from_row(_row), do: :unknown
end

defmodule EhSurveys.FieldType.ConfigTest do
  use ExUnit.Case, async: true

  alias EhSurveys.FieldType
  alias EhSurveys.FieldType.ConfigTest.PigeonLoader
  alias EhSurveys.FieldType.ConfigTest.SilentLoader
  alias EhSurveys.FieldType.Loader

  @options [%{"value" => "a", "label" => "A"}, %{"value" => "b", "label" => "B"}]

  # One configuration per type, chosen to exercise every key it reads, because
  # a `config/1` that omits a key it never sets set is not a defect a default
  # configuration would show.
  @configurations %{
    "attachment" => [%{}],
    "boolean" => [%{}],
    "consent" => [%{}],
    "date" => [%{}, %{"min" => "2020-01-01"}, %{"min" => "2020-01-01", "max" => "2030-12-31"}],
    "grid" => [
      %{"rows" => [%{"value" => "r", "label" => "R"}], "columns" => @options},
      %{
        "rows" => [%{"value" => "r", "label" => "R"}],
        "columns" => @options,
        "mode" => "select_many"
      }
    ],
    "long_text" => [%{}, %{"min_length" => 2}, %{"min_length" => 2, "max_length" => 400}],
    "number" => [%{}, %{"min" => 0}, %{"min" => -1.5, "max" => 120}],
    "ranking" => [%{"options" => @options}, %{"options" => @options, "top_n" => 1}],
    "scale" => [
      %{},
      %{"min" => 0, "max" => 10},
      %{"min" => 1, "max" => 5, "min_label" => "Poor", "max_label" => "Good"}
    ],
    "select_many" => [
      %{"options" => @options},
      %{"options" => @options, "min_selected" => 1, "max_selected" => 2}
    ],
    "select_one" => [%{"options" => @options}],
    "signature" => [%{}],
    "statement" => [%{}],
    "text" => [
      %{},
      %{"min_length" => 1},
      %{"min_length" => 1, "max_length" => 60, "pattern" => "(?i)[a-z]+"}
    ],
    "time" => [%{}]
  }

  describe "config/1" do
    test "is the exact inverse of every built-in type's from_config/1" do
      for name <- Loader.built_in(), configuration <- Map.fetch!(@configurations, name) do
        assert {:ok, field} = Loader.load(%{"type" => name, "config" => configuration}),
               "#{name} did not load from #{inspect(configuration)}"

        written = FieldType.config(field)

        assert {:ok, ^field} = Loader.load(%{"type" => name, "config" => written}),
               "#{name} does not read back from #{inspect(written)}"
      end
    end

    test "covers every built-in name, so a new type cannot be added untested" do
      assert Enum.sort(Map.keys(@configurations)) == Loader.built_in()
    end

    test "omits a key that was never set rather than writing it as null" do
      {:ok, text} = FieldType.Text.from_config(%{})

      assert FieldType.config(text) == %{}
    end

    test "writes a date as the textual form its own type reads" do
      {:ok, date} = FieldType.Date.from_config(%{"min" => "2020-01-01"})

      assert FieldType.config(date) == %{"min" => "2020-01-01"}
    end

    test "writes a pattern as its source, so nothing about it is a live term" do
      {:ok, text} = FieldType.Text.from_config(%{"pattern" => "(?i)[a-z]+"})

      assert text.pattern == "(?i)[a-z]+"
      assert FieldType.config(text) == %{"pattern" => "(?i)[a-z]+"}
    end

    test "writes a grid's mode as text and both of its option groups" do
      {:ok, grid} =
        FieldType.Grid.from_config(%{
          "rows" => [%{"value" => "r", "label" => "R"}],
          "columns" => @options,
          "mode" => "select_many"
        })

      assert FieldType.config(grid) == %{
               "mode" => "select_many",
               "rows" => [%{"value" => "r", "label" => "R"}],
               "columns" => @options
             }
    end

    test "writes a scale's defaulted bounds, because they are what was published" do
      {:ok, scale} = FieldType.Scale.from_config(%{})

      assert FieldType.config(scale) == %{"min" => 1, "max" => 5}
    end
  end

  describe "option_keys/2" do
    test "names the group of each built-in type that has one" do
      assert Loader.option_keys("select_one") == {:ok, %{choice: "options"}}
      assert Loader.option_keys("select_many") == {:ok, %{choice: "options"}}
      assert Loader.option_keys("ranking") == {:ok, %{choice: "options"}}
      assert Loader.option_keys("grid") == {:ok, %{choice: "columns", row: "rows"}}
    end

    test "says the empty map for a built-in type with no options" do
      for name <- Loader.built_in() -- ~w(select_one select_many ranking grid) do
        assert Loader.option_keys(name) == {:ok, %{}}, "#{name} declares an option group"
      end
    end

    test "answers for every built-in name, so none of the fifteen is unknown" do
      for name <- Loader.built_in() do
        assert {:ok, _keys} = Loader.option_keys(name)
      end
    end

    test "is unknown for a name no loader claims" do
      assert Loader.option_keys("carrier_pigeon") == :unknown
      assert Loader.option_keys("carrier_pigeon", [SilentLoader]) == :unknown
    end

    test "asks each host loader in order, and skips one that does not declare any" do
      assert Loader.option_keys("carrier_pigeon", [SilentLoader, PigeonLoader]) ==
               {:ok, %{choice: "coops"}}
    end

    test "skips a loader that is not loaded at all rather than raising" do
      assert Loader.option_keys("carrier_pigeon", [EhSurveys.NotAModuleAnywhere, PigeonLoader]) ==
               {:ok, %{choice: "coops"}}
    end

    test "refuses a name that is not a name" do
      assert_raise FunctionClauseError, fn -> Loader.option_keys(:select_one) end
    end
  end
end
