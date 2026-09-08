defmodule EhSurveys.FieldType.TypesTest do
  use ExUnit.Case, async: true

  alias EhSurveys.FieldType

  doctest FieldType.Attachment
  doctest FieldType.Boolean
  doctest FieldType.Consent
  doctest FieldType.Date
  doctest FieldType.Grid
  doctest FieldType.LongText
  doctest FieldType.Number
  doctest FieldType.Ranking
  doctest FieldType.Scale
  doctest FieldType.SelectMany
  doctest FieldType.SelectOne
  doctest FieldType.Signature
  doctest FieldType.Statement
  doctest FieldType.Text
  doctest FieldType.Time

  describe "boolean and consent" do
    test "cast the two booleans and their two spellings, and nothing else" do
      for field <- [%FieldType.Boolean{}, %FieldType.Consent{}] do
        assert FieldType.cast(field, true) == {:ok, true}
        assert FieldType.cast(field, false) == {:ok, false}
        assert FieldType.cast(field, "true") == {:ok, true}
        assert FieldType.cast(field, "false") == {:ok, false}

        for raw <- ["yes", "1", 1, nil, "TRUE"] do
          assert FieldType.cast(field, raw) == {:error, {"is not true or false", []}}
        end

        assert FieldType.canonical_value(field, true) == true
        assert FieldType.options(field) == nil
        assert FieldType.solicits_answer?(field)
      end
    end

    test "are distinct types in the record, which is the point of both existing" do
      assert FieldType.name(%FieldType.Boolean{}) == "boolean"
      assert FieldType.name(%FieldType.Consent{}) == "consent"
    end

    test "declining a consent is an answer, not an error" do
      assert FieldType.cast(%FieldType.Consent{}, false) == {:ok, false}
    end
  end

  describe "statement and signature" do
    test "solicit no answer, per canon-v1 §6.4.2" do
      for {field, name} <- [
            {%FieldType.Statement{}, "statement"},
            {%FieldType.Signature{}, "signature"}
          ] do
        refute FieldType.solicits_answer?(field)
        assert FieldType.name(field) == name

        assert FieldType.cast(field, "anything") ==
                 {:error, {"%{type} solicits no answer", [type: name]}}
      end
    end

    test "raise rather than return nil when asked for a value anyway" do
      assert_raise ArgumentError, ~r/§6\.4\.2/, fn ->
        FieldType.canonical_value(%FieldType.Statement{}, "x")
      end

      assert_raise ArgumentError, ~r/ink/, fn ->
        FieldType.canonical_value(%FieldType.Signature{}, "x")
      end
    end
  end

  describe "text" do
    test "records the value exactly as it arrived" do
      {:ok, text} = FieldType.Text.from_config(%{})

      assert FieldType.cast(text, "  padded  ") == {:ok, "  padded  "}
      assert FieldType.cast(text, "") == {:ok, ""}
      assert FieldType.canonical_value(text, "x") == "x"
    end

    test "enforces length and pattern from config" do
      {:ok, text} = FieldType.Text.from_config(%{"min_length" => 2, "max_length" => 4})

      assert FieldType.cast(text, "abc") == {:ok, "abc"}
      assert {:error, {"is shorter than %{min} characters", _}} = FieldType.cast(text, "a")
      assert {:error, {"is longer than %{max} characters", _}} = FieldType.cast(text, "abcde")

      {:ok, coded} = FieldType.Text.from_config(%{"pattern" => "[A-Z]{2}[0-9]{2}"})
      assert FieldType.cast(coded, "AB12") == {:ok, "AB12"}
      assert {:error, {"does not match %{pattern}", _}} = FieldType.cast(coded, "ab12")
    end

    test "refuses a non-string and a malformed configuration" do
      {:ok, text} = FieldType.Text.from_config(%{})
      assert FieldType.cast(text, 12) == {:error, {"is not text", []}}

      assert FieldType.Text.from_config(%{"max_length" => "8"}) ==
               {:error, {"%{key} must be an integer", [key: "max_length"]}}

      assert FieldType.Text.from_config(%{"pattern" => "["}) ==
               {:error, {"%{key} is not a valid pattern", [key: "pattern"]}}

      assert FieldType.Text.from_config(%{"min_length" => 5, "max_length" => 2}) ==
               {:error,
                {"%{min_key} is above %{max_key}", [min_key: "min_length", max_key: "max_length"]}}
    end
  end

  describe "long_text" do
    test "casts and bounds like text, without a pattern" do
      {:ok, long} = FieldType.LongText.from_config(%{"max_length" => 5})

      assert FieldType.cast(long, "abcde") == {:ok, "abcde"}
      assert {:error, {"is longer than %{max} characters", _}} = FieldType.cast(long, "abcdef")
      assert FieldType.cast(long, :not_text) == {:error, {"is not text", []}}
      assert FieldType.canonical_value(long, "a") == "a"
      assert FieldType.options(long) == nil
      refute Map.has_key?(%FieldType.LongText{}, :pattern)
    end
  end

  describe "number" do
    test "takes integers and decimals within the configured bounds" do
      {:ok, number} = FieldType.Number.from_config(%{"min" => -10, "max" => 10.5})

      assert FieldType.cast(number, 0) == {:ok, 0}
      assert FieldType.cast(number, -10) == {:ok, -10}
      assert FieldType.cast(number, 10.5) == {:ok, 10.5}
      assert FieldType.canonical_value(number, 10.5) == 10.5

      assert FieldType.cast(number, -11) == {:error, {"is below %{min}", [min: -10]}}
      assert FieldType.cast(number, 11) == {:error, {"is above %{max}", [max: 10.5]}}
      assert FieldType.cast(number, "7") == {:error, {"is not a number", []}}
    end

    test "refuses what canon-v1 cannot encode exactly" do
      {:ok, number} = FieldType.Number.from_config(%{})

      assert FieldType.cast(number, 9_007_199_254_740_991) == {:ok, 9_007_199_254_740_991}

      assert {:error, {"exceeds the largest exactly representable number, %{max}", opts}} =
               FieldType.cast(number, 9_007_199_254_740_992)

      assert opts[:max] == 9_007_199_254_740_991

      assert {:error, {"exceeds what scale %{scale} can carry exactly", [scale: 4]}} =
               FieldType.cast(number, 1.0e15)
    end

    test "refuses a huge float rather than overflowing while measuring it" do
      {:ok, number} = FieldType.Number.from_config(%{})

      # Regression: the bound used to be tested as `abs(value) * 10_000`, which
      # overflows the float range — and Erlang raises `badarith` on float
      # overflow instead of producing an infinity. So the very values this
      # clause exists to refuse crashed a function documented to return an
      # error tuple.
      for value <- [1.0e305, 1.0e308, -1.0e308] do
        assert {:error, {"exceeds what scale %{scale} can carry exactly", [scale: 4]}} =
                 FieldType.cast(number, value)
      end

      # And the boundary itself still behaves: 2^53-1 at scale 4.
      assert {:ok, _value} = FieldType.cast(number, 900_719_925_474.0)
      assert {:error, _error} = FieldType.cast(number, 900_719_925_475.0)
    end

    test "refuses a malformed configuration" do
      assert FieldType.Number.from_config(%{"min" => "0"}) ==
               {:error, {"%{key} must be a number", [key: "min"]}}

      assert {:error, {"%{min_key} is above %{max_key}", _}} =
               FieldType.Number.from_config(%{"min" => 5, "max" => 1})
    end
  end

  describe "scale" do
    test "defaults to one through five and takes only whole numbers" do
      {:ok, scale} = FieldType.Scale.from_config(%{})

      assert scale.min == 1 and scale.max == 5
      assert FieldType.cast(scale, 1) == {:ok, 1}
      assert FieldType.cast(scale, 5) == {:ok, 5}
      assert FieldType.canonical_value(scale, 3) == 3
      assert FieldType.cast(scale, 0) == {:error, {"is below %{min}", [min: 1]}}
      assert FieldType.cast(scale, 6) == {:error, {"is above %{max}", [max: 5]}}
      assert FieldType.cast(scale, 3.0) == {:error, {"is not a whole number", []}}
      assert FieldType.cast(scale, "3") == {:error, {"is not a number", []}}
      assert FieldType.options(scale) == nil
    end

    test "carries the words at its ends" do
      {:ok, scale} =
        FieldType.Scale.from_config(%{
          "min" => 0,
          "max" => 10,
          "min_label" => "No pain",
          "max_label" => "Worst imaginable"
        })

      assert scale.min_label == "No pain"
      assert scale.max_label == "Worst imaginable"
      assert FieldType.cast(scale, 10) == {:ok, 10}
    end

    test "refuses a malformed configuration" do
      assert FieldType.Scale.from_config(%{"min" => 1.5}) ==
               {:error, {"%{key} must be an integer", [key: "min"]}}

      assert FieldType.Scale.from_config(%{"min_label" => 1}) ==
               {:error, {"%{key} must be a string", [key: "min_label"]}}

      assert {:error, {"%{min_key} is above %{max_key}", _}} =
               FieldType.Scale.from_config(%{"min" => 9, "max" => 2})
    end
  end

  describe "date" do
    test "casts a struct or an ISO string, and refuses a locale format" do
      {:ok, date} = FieldType.Date.from_config(%{})

      assert FieldType.cast(date, ~D[2026-09-07]) == {:ok, ~D[2026-09-07]}
      assert FieldType.cast(date, "2026-09-07") == {:ok, ~D[2026-09-07]}
      assert FieldType.canonical_value(date, ~D[2026-09-07]) == "2026-09-07"

      for raw <- ["07/09/2026", "2026-13-01", "yesterday", 20_260_907] do
        assert FieldType.cast(date, raw) ==
                 {:error, {"is not a date, %{format}", [format: "YYYY-MM-DD"]}}
      end
    end

    test "enforces its bounds, inclusive" do
      {:ok, date} = FieldType.Date.from_config(%{"min" => "2026-01-01", "max" => ~D[2026-12-31]})

      assert FieldType.cast(date, "2026-01-01") == {:ok, ~D[2026-01-01]}
      assert FieldType.cast(date, "2026-12-31") == {:ok, ~D[2026-12-31]}

      assert FieldType.cast(date, "2025-12-31") ==
               {:error, {"is before %{min}", [min: "2026-01-01"]}}

      assert FieldType.cast(date, "2027-01-01") ==
               {:error, {"is after %{max}", [max: "2026-12-31"]}}
    end

    test "refuses a malformed configuration" do
      assert FieldType.Date.from_config(%{"min" => "07/09/2026"}) ==
               {:error, {"%{key} must be a date, %{format}", [key: "min", format: "YYYY-MM-DD"]}}

      assert FieldType.Date.from_config(%{"max" => 2026}) ==
               {:error, {"%{key} must be a date, %{format}", [key: "max", format: "YYYY-MM-DD"]}}

      assert {:error, {"%{min_key} is above %{max_key}", _}} =
               FieldType.Date.from_config(%{"min" => "2026-06-01", "max" => "2026-01-01"})
    end
  end

  describe "time" do
    test "takes HH:MM, and refuses a string carrying seconds rather than truncating it" do
      {:ok, time} = FieldType.Time.from_config(%{})

      assert FieldType.cast(time, "09:05") == {:ok, ~T[09:05:00]}
      assert FieldType.canonical_value(time, ~T[09:05:00]) == "09:05"

      for raw <- ["09:05:30", "9:05", "25:00", "nine", 905] do
        assert FieldType.cast(time, raw) ==
                 {:error, {"is not a time of day, %{format}", [format: "HH:MM"]}}
      end
    end

    test "truncates a Time struct, which comes from a clock rather than a respondent" do
      {:ok, time} = FieldType.Time.from_config(%{})

      assert FieldType.cast(time, ~T[09:05:30.123456]) == {:ok, ~T[09:05:00]}
      assert FieldType.canonical_value(time, ~T[23:59:59]) == "23:59"
      assert FieldType.options(time) == nil
    end
  end

  describe "attachment" do
    test "records an opaque reference and nothing about the file" do
      {:ok, attachment} = FieldType.Attachment.from_config(%{"max_bytes" => 10})

      assert FieldType.cast(attachment, "file_9f3a") == {:ok, "file_9f3a"}
      assert FieldType.canonical_value(attachment, "file_9f3a") == "file_9f3a"
      assert FieldType.cast(attachment, "") == {:error, {"is not an attachment reference", []}}
      assert FieldType.cast(attachment, 9) == {:error, {"is not an attachment reference", []}}

      # A bound this library could not enforce is not a field it invents.
      assert Map.keys(Map.from_struct(%FieldType.Attachment{})) == []
    end
  end

  describe "select_one" do
    setup do
      {:ok, select} =
        FieldType.SelectOne.from_config(%{
          "options" => [
            %{"value" => "yes", "label" => "Yes"},
            %{"value" => "no", "label" => "No"}
          ]
        })

      %{select: select}
    end

    test "casts a known value and refuses an unknown one", %{select: select} do
      assert FieldType.cast(select, "yes") == {:ok, "yes"}
      assert FieldType.canonical_value(select, "yes") == "yes"
      assert FieldType.cast(select, "maybe") == {:error, {"is not one of the options", []}}
      assert FieldType.cast(select, ["yes"]) == {:error, {"is not one of the options", []}}
    end

    test "carries options in presentation order", %{select: select} do
      assert Enum.map(FieldType.options(select), & &1.label) == ["Yes", "No"]
    end

    test "refuses a malformed configuration" do
      assert FieldType.SelectOne.from_config(%{}) ==
               {:error, {"options must be a non-empty list", []}}

      assert FieldType.SelectOne.from_config(%{"options" => []}) ==
               {:error, {"options must be a non-empty list", []}}
    end
  end

  describe "select_many" do
    setup do
      {:ok, select} =
        FieldType.SelectMany.from_config(%{
          "options" => [
            %{"value" => "fever", "label" => "Fever"},
            %{"value" => "cough", "label" => "Cough"},
            %{"value" => "ache", "label" => "Ache"}
          ]
        })

      %{select: select}
    end

    test "sorts by byte order — and the ranking rule would fail here", %{select: select} do
      {:ok, value} = FieldType.cast(select, ["fever", "ache", "cough"])

      assert FieldType.canonical_value(select, value) == ["ache", "cough", "fever"]
      refute FieldType.canonical_value(select, value) == value
    end

    test "sorts by bytes, never by a locale-aware comparison" do
      {:ok, select} =
        FieldType.SelectMany.from_config(%{
          "options" => [
            %{"value" => "zebra", "label" => "Z"},
            %{"value" => "ábaco", "label" => "A with accent"},
            %{"value" => "apple", "label" => "A"}
          ]
        })

      {:ok, value} = FieldType.cast(select, ["ábaco", "zebra", "apple"])

      # A locale-aware sort would put "ábaco" beside "apple"; byte order does not.
      assert FieldType.canonical_value(select, value) == ["apple", "zebra", "ábaco"]
    end

    test "refuses unknown values, duplicates and non-lists", %{select: select} do
      assert FieldType.cast(select, ["fever", "chills"]) ==
               {:error, {"%{value} is not one of the options", [value: "chills"]}}

      assert FieldType.cast(select, ["fever", "fever"]) ==
               {:error, {"selects %{value} twice", [value: "fever"]}}

      assert FieldType.cast(select, [1]) == {:error, {"is not a list of options", []}}
      assert FieldType.cast(select, "fever") == {:error, {"is not a list of options", []}}
    end

    test "enforces how many may be selected" do
      {:ok, select} =
        FieldType.SelectMany.from_config(%{
          "options" => [
            %{"value" => "a", "label" => "A"},
            %{"value" => "b", "label" => "B"}
          ],
          "min_selected" => 1,
          "max_selected" => 1
        })

      assert FieldType.cast(select, ["a"]) == {:ok, ["a"]}
      assert FieldType.cast(select, []) == {:error, {"needs at least %{min} selected", [min: 1]}}

      assert FieldType.cast(select, ["a", "b"]) ==
               {:error, {"allows at most %{max} selected", [max: 1]}}
    end

    test "refuses counts the options cannot satisfy, as ranking does for top_n" do
      options = [%{"value" => "a", "label" => "A"}, %{"value" => "b", "label" => "B"}]

      # Regression: `min_selected: 5` with two options used to build fine, and
      # then refused every possible answer — the respondent finding out for us.
      assert FieldType.SelectMany.from_config(%{"options" => options, "min_selected" => 5}) ==
               {:error,
                {"%{key} must be between %{floor} and %{count}",
                 [key: "min_selected", floor: 0, count: 2]}}

      assert FieldType.SelectMany.from_config(%{"options" => options, "max_selected" => 3}) ==
               {:error,
                {"%{key} must be between %{floor} and %{count}",
                 [key: "max_selected", floor: 1, count: 2]}}

      assert FieldType.SelectMany.from_config(%{"options" => options, "max_selected" => 0}) ==
               {:error,
                {"%{key} must be between %{floor} and %{count}",
                 [key: "max_selected", floor: 1, count: 2]}}

      # The satisfiable ones still build: none selected is a legitimate floor.
      assert {:ok, _type} =
               FieldType.SelectMany.from_config(%{
                 "options" => options,
                 "min_selected" => 0,
                 "max_selected" => 2
               })
    end

    test "an empty selection is an answer when nothing requires one", %{select: select} do
      assert FieldType.cast(select, []) == {:ok, []}
      assert FieldType.canonical_value(select, []) == []
    end
  end

  describe "ranking" do
    setup do
      {:ok, ranking} =
        FieldType.Ranking.from_config(%{
          "options" => [
            %{"value" => "cost", "label" => "Cost"},
            %{"value" => "speed", "label" => "Speed"},
            %{"value" => "care", "label" => "Care"}
          ]
        })

      %{ranking: ranking}
    end

    test "preserves order — and the select_many rule would destroy it", %{ranking: ranking} do
      {:ok, value} = FieldType.cast(ranking, ["speed", "cost", "care"])

      assert FieldType.canonical_value(ranking, value) == ["speed", "cost", "care"]
      refute FieldType.canonical_value(ranking, value) == Enum.sort(value)
    end

    test "requires every option ranked, exactly once", %{ranking: ranking} do
      assert FieldType.cast(ranking, ["speed", "cost"]) ==
               {:error, {"must rank all %{count} options", [count: 3]}}

      assert FieldType.cast(ranking, ["speed", "speed", "cost"]) ==
               {:error, {"ranks %{value} twice", [value: "speed"]}}

      assert FieldType.cast(ranking, ["speed", "cost", "trust"]) ==
               {:error, {"ranks something that is not an option", []}}

      assert FieldType.cast(ranking, "speed") == {:error, {"is not a ranking", []}}
    end

    test "ranks only the top n when configured to" do
      {:ok, ranking} =
        FieldType.Ranking.from_config(%{
          "options" => [
            %{"value" => "a", "label" => "A"},
            %{"value" => "b", "label" => "B"},
            %{"value" => "c", "label" => "C"}
          ],
          "top_n" => 2
        })

      assert FieldType.cast(ranking, ["c", "a"]) == {:ok, ["c", "a"]}

      assert FieldType.cast(ranking, ["c"]) ==
               {:error, {"must rank exactly %{count} options", [count: 2]}}
    end

    test "refuses a top_n outside the options" do
      config = %{"options" => [%{"value" => "a", "label" => "A"}], "top_n" => 2}

      assert FieldType.Ranking.from_config(config) ==
               {:error, {"top_n must be between 1 and %{count}", [count: 1]}}
    end
  end

  describe "grid" do
    setup do
      config = %{
        "rows" => [
          %{"value" => "morning", "label" => "Morning"},
          %{"value" => "evening", "label" => "Evening"}
        ],
        "columns" => [
          %{"value" => "yes", "label" => "Yes"},
          %{"value" => "no", "label" => "No"}
        ]
      }

      {:ok, one} = FieldType.Grid.from_config(config)
      {:ok, many} = FieldType.Grid.from_config(Map.put(config, "mode", "select_many"))

      %{one: one, many: many}
    end

    test "answers only the rows that were answered", %{one: grid} do
      assert FieldType.cast(grid, %{"morning" => "yes"}) == {:ok, %{"morning" => "yes"}}
      assert FieldType.cast(grid, %{}) == {:ok, %{}}
    end

    test "refuses an unknown row or column", %{one: grid} do
      assert FieldType.cast(grid, %{"night" => "yes"}) ==
               {:error, {"%{row} is not a row", [row: "night"]}}

      assert FieldType.cast(grid, %{"morning" => "perhaps"}) ==
               {:error, {"%{value} is not a column", [value: "perhaps"]}}

      assert FieldType.cast(grid, ["morning"]) == {:error, {"is not a grid of answers", []}}
      assert FieldType.cast(grid, ~D[2026-09-07]) == {:error, {"is not a grid of answers", []}}
    end

    test "a select_one row takes one value, a select_many row a list", %{one: one, many: many} do
      assert {:error, {"a %{mode} row takes %{shape}", opts}} =
               FieldType.cast(one, %{"morning" => ["yes"]})

      assert opts == [mode: :select_one, shape: "one value"]

      assert {:error, {"a %{mode} row takes %{shape}", opts}} =
               FieldType.cast(many, %{"morning" => "yes"})

      assert opts == [mode: :select_many, shape: "a list of values"]
    end

    test "sorts each select_many row, and leaves a select_one row alone", %{
      one: one,
      many: many
    } do
      {:ok, value} = FieldType.cast(many, %{"morning" => ["yes", "no"]})
      assert FieldType.canonical_value(many, value) == %{"morning" => ["no", "yes"]}

      {:ok, value} = FieldType.cast(one, %{"morning" => "yes"})
      assert FieldType.canonical_value(one, value) == %{"morning" => "yes"}
    end

    test "refuses duplicate and unknown selections in a row", %{many: grid} do
      assert FieldType.cast(grid, %{"morning" => ["yes", "yes"]}) ==
               {:error, {"selects a column twice", []}}

      assert FieldType.cast(grid, %{"morning" => ["perhaps"]}) ==
               {:error, {"selects something that is not a column", []}}
    end

    test "the options a grid presents are its columns", %{one: grid} do
      assert Enum.map(FieldType.options(grid), & &1.value) == ["yes", "no"]
    end

    test "row values must be keys, because they become member names" do
      config = %{
        "rows" => [%{"value" => "Morning Shift", "label" => "Morning"}],
        "columns" => [%{"value" => "yes", "label" => "Yes"}]
      }

      assert {:error, {"row %{value} must match %{pattern}", opts}} =
               FieldType.Grid.from_config(config)

      assert opts[:value] == "Morning Shift"
    end

    test "refuses a malformed mode and missing sides" do
      rows = [%{"value" => "a", "label" => "A"}]

      assert FieldType.Grid.from_config(%{"rows" => rows, "columns" => rows, "mode" => "matrix"}) ==
               {:error, {"mode must be one of %{modes}", [modes: [:select_one, :select_many]]}}

      assert FieldType.Grid.from_config(%{"rows" => rows}) ==
               {:error, {"options must be a non-empty list", []}}

      assert {:ok, grid} =
               FieldType.Grid.from_config(%{
                 "rows" => rows,
                 "columns" => rows,
                 "mode" => :select_many
               })

      assert grid.mode == :select_many
      assert FieldType.Grid.modes() == [:select_one, :select_many]

      # Both spellings of both modes, because a mode arrives as a string from
      # `config` and as an atom from code.
      for mode <- ["select_one", :select_one, "select_many", :select_many] do
        assert {:ok, grid} =
                 FieldType.Grid.from_config(%{"rows" => rows, "columns" => rows, "mode" => mode})

        assert grid.mode ==
                 if(mode in ["select_one", :select_one], do: :select_one, else: :select_many)
      end
    end
  end
end
