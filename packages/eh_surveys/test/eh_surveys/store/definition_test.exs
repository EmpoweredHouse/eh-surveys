# Three host types that are each wrong in one specific way, so that the store's
# own round-trip check has something to catch. A host type that cannot be read
# back is the failure this check exists for, and it cannot be provoked with a
# built-in one.
defmodule EhSurveys.Store.DefinitionTest.Lossy do
  @moduledoc false
  defstruct precision: :exact
end

defimpl EhSurveys.FieldType, for: EhSurveys.Store.DefinitionTest.Lossy do
  # Writes nothing about `precision`, so loading always produces the default.
  def config(_field), do: %{}
  def name(_field), do: "lossy"
  def solicits_answer?(_field), do: true
  def options(_field), do: nil
  def guard_operators(_field), do: %{}
  def cast(_field, value), do: {:ok, value}
  def canonical_value(_field, value), do: value
end

defmodule EhSurveys.Store.DefinitionTest.LossyLoader do
  @moduledoc false
  @behaviour EhSurveys.FieldType.Loader

  alias EhSurveys.Store.DefinitionTest.Lossy

  @impl true
  def from_row(%{"type" => "lossy"}), do: {:ok, %Lossy{}}
  def from_row(_row), do: :unknown
end

defmodule EhSurveys.Store.DefinitionTest.PlainLoader do
  @moduledoc false
  # Loads the conformance suite's host type without declaring where its options
  # live, which is the common case: they stay in `questions.config`.
  @behaviour EhSurveys.FieldType.Loader

  alias EhSurveys.Store.Conformance.HostType

  @impl true
  def from_row(%{"type" => "conformance_choice", "config" => config}),
    do: HostType.from_config(config)

  def from_row(_row), do: :unknown
end

defmodule EhSurveys.Store.DefinitionTest.Groupless do
  @moduledoc false
  # Declares an option group and then writes no configuration for it.
  defstruct []
end

defimpl EhSurveys.FieldType, for: EhSurveys.Store.DefinitionTest.Groupless do
  def config(_field), do: %{}
  def name(_field), do: "groupless"
  def solicits_answer?(_field), do: true
  def options(_field), do: nil
  def guard_operators(_field), do: %{}
  def cast(_field, value), do: {:ok, value}
  def canonical_value(_field, value), do: value
end

defmodule EhSurveys.Store.DefinitionTest.GrouplessLoader do
  @moduledoc false
  @behaviour EhSurveys.FieldType.Loader

  alias EhSurveys.Store.DefinitionTest.Groupless

  @impl true
  def from_row(%{"type" => "groupless"}), do: {:ok, %Groupless{}}
  def from_row(_row), do: :unknown

  @impl true
  def option_keys("groupless"), do: %{choice: "options", row: "rows"}
  def option_keys(_name), do: :unknown
end

defmodule EhSurveys.Store.DefinitionTest.Unreadable do
  @moduledoc false
  # Writes a configuration its own loader refuses.
  defstruct []
end

defimpl EhSurveys.FieldType, for: EhSurveys.Store.DefinitionTest.Unreadable do
  def config(_field), do: %{"min" => 10, "max" => 1}
  def name(_field), do: "unreadable"
  def solicits_answer?(_field), do: true
  def options(_field), do: nil
  def guard_operators(_field), do: %{}
  def cast(_field, value), do: {:ok, value}
  def canonical_value(_field, value), do: value
end

defmodule EhSurveys.Store.DefinitionTest.UnreadableLoader do
  @moduledoc false
  @behaviour EhSurveys.FieldType.Loader

  alias EhSurveys.FieldType.Config

  @impl true
  def from_row(%{"type" => "unreadable", "config" => config}) do
    with {:ok, min} <- Config.integer(config, "min"),
         {:ok, max} <- Config.integer(config, "max"),
         :ok <- Config.ordered(min, max, "min", "max") do
      {:ok, %EhSurveys.Store.DefinitionTest.Unreadable{}}
    end
  end

  def from_row(_row), do: :unknown
end

defmodule EhSurveys.Store.DefinitionTest.NotAnObject do
  @moduledoc false
  defstruct []
end

defimpl EhSurveys.FieldType, for: EhSurveys.Store.DefinitionTest.NotAnObject do
  def config(_field), do: [not: "an object"]
  def name(_field), do: "not_an_object"
  def solicits_answer?(_field), do: true
  def options(_field), do: nil
  def guard_operators(_field), do: %{}
  def cast(_field, value), do: {:ok, value}
  def canonical_value(_field, value), do: value
end

defmodule EhSurveys.Store.DefinitionTest.BadGroup do
  @moduledoc false
  defstruct options: []
end

defimpl EhSurveys.FieldType, for: EhSurveys.Store.DefinitionTest.BadGroup do
  def config(field), do: %{"options" => field.options}
  def name(_field), do: "bad_group"
  def solicits_answer?(_field), do: true
  def options(_field), do: nil
  def guard_operators(_field), do: %{}
  def cast(_field, value), do: {:ok, value}
  def canonical_value(_field, value), do: value
end

defmodule EhSurveys.Store.DefinitionTest.BadGroupLoader do
  @moduledoc false
  @behaviour EhSurveys.FieldType.Loader

  alias EhSurveys.Store.DefinitionTest.BadGroup

  @impl true
  def from_row(%{"type" => "bad_group"}), do: {:ok, %BadGroup{}}
  def from_row(_row), do: :unknown

  @impl true
  def option_keys("bad_group"), do: %{choice: "options"}
  def option_keys(_name), do: :unknown
end

defmodule EhSurveys.Store.DefinitionTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.FieldType
  alias EhSurveys.Question
  alias EhSurveys.Section
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Store.Definition, as: Rows
  alias EhSurveys.Store.DefinitionTest.BadGroup
  alias EhSurveys.Store.DefinitionTest.BadGroupLoader
  alias EhSurveys.Store.DefinitionTest.Lossy
  alias EhSurveys.Store.DefinitionTest.LossyLoader
  alias EhSurveys.Store.DefinitionTest.Groupless
  alias EhSurveys.Store.DefinitionTest.GrouplessLoader
  alias EhSurveys.Store.DefinitionTest.NotAnObject
  alias EhSurveys.Store.DefinitionTest.Unreadable
  alias EhSurveys.Store.DefinitionTest.UnreadableLoader
  alias EhSurveys.Store.DefinitionTest.PlainLoader

  doctest Rows

  defp fixture(opts \\ []), do: Fixtures.definition(opts)
  defp loaders, do: [loaders: Fixtures.loaders()]

  defp rows!(definition, opts \\ []) do
    {:ok, rows} = Rows.to_rows(definition, Keyword.merge(loaders(), opts))
    rows
  end

  describe "what the rows carry" do
    test "questions keep the author's order as their position" do
      rows = rows!(fixture())

      assert Enum.map(rows.questions, & &1.key) == Fixtures.keys()
      assert Enum.map(rows.questions, & &1.position) == Enum.to_list(0..15)
    end

    test "a built-in option list becomes ordered rows and leaves the configuration" do
      colour = question_row(rows!(fixture()), "colour")

      assert colour.config == %{}
      assert colour.options_present

      assert Enum.map(colour.options, &{&1.kind, &1.position, &1.value}) ==
               [{:choice, 0, "red"}, {:choice, 1, "blue"}]
    end

    test "a grid's rows and columns are two groups, told apart by kind" do
      times = question_row(rows!(fixture()), "times")

      assert times.config == %{"mode" => "select_many"}

      assert Enum.map(times.options, &{&1.kind, &1.position, &1.value}) == [
               {:choice, 0, "yes"},
               {:choice, 1, "no"},
               {:row, 0, "morning"},
               {:row, 1, "evening"}
             ]
    end

    test "a type with no options says so, rather than storing an empty group" do
      age = question_row(rows!(fixture()), "age")

      assert age.config == %{"min" => 0, "max" => 120}
      refute age.options_present
      assert age.options == []
    end

    test "a host type's declared group is normalised like a built-in one" do
      clinic = question_row(rows!(fixture()), "clinic")

      assert clinic.config == %{"allow_other" => false}
      assert Enum.map(clinic.options, & &1.value) == ["north", "south"]
    end

    test "a host loader that declares no group keeps its options in the configuration" do
      clinic = question_row(rows!(fixture(), loaders: [PlainLoader]), "clinic")

      assert clinic.config == %{
               "allow_other" => false,
               "options" => [
                 %{"value" => "north", "label" => "North"},
                 %{"value" => "south", "label" => "South"}
               ]
             }

      assert clinic.options == []
    end

    test "an edge's guard is stored with the questions it consults" do
      rows = rows!(fixture())
      [guarded, unguarded] = Enum.filter(rows.edges, &(&1.from_key == "consent"))

      assert guarded.guard == ["eq", "consent", false]
      assert guarded.dependencies == ["consent"]
      assert guarded.terminal == "declined"
      assert is_nil(guarded.to_key)

      assert is_nil(unguarded.guard)
      assert unguarded.dependencies == []
      assert unguarded.to_key == "terms"
    end

    test "validity and retention become their units" do
      rows = rows!(fixture())

      assert rows.validity_days == 30
      assert rows.retention_years == 7
    end

    test "a definition with neither validity nor retention stores neither" do
      {:ok, definition} =
        Definition.new(
          slug: "bare",
          kind: :survey,
          assurance: :plain,
          signature_required: :none,
          questions: [boolean_question()],
          entry: "a",
          edges: %{"a" => [%{target: {:terminal, "done"}}]}
        )

      rows = rows!(definition)

      assert is_nil(rows.validity_days)
      assert is_nil(rows.retention_years)
      assert {:ok, ^definition} = Rows.from_rows(rows, loaders())
    end
  end

  describe "sections" do
    test "become rows numbered from zero, and questions name one by its ordinal" do
      rows = rows!(fixture())

      assert Enum.map(rows.sections, &{&1.position, &1.title}) == [
               {0, "About you"},
               {1, "The visit"}
             ]

      assert Enum.find(rows.sections, &(&1.position == 1)).description == nil

      membership =
        for row <- rows.questions, not is_nil(row.section_position), into: %{} do
          {row.key, row.section_position}
        end

      assert membership == Fixtures.membership()
      assert question_row(rows, "consent").section_position == nil
    end

    test "come back as the list whose index each question named" do
      {:ok, definition} = Rows.from_rows(rows!(fixture()), loaders())

      assert definition.sections == Fixtures.sections()

      assert Map.new(definition.questions, &{&1.key, &1.section}) ==
               Map.new(fixture().questions, &{&1.key, &1.section})
    end

    test "refuse a question naming a section the definition does not declare" do
      definition = fixture()

      broken = %{
        definition
        | questions:
            Enum.map(definition.questions, fn question ->
              if question.key == "consent", do: %{question | section: 2}, else: question
            end)
      }

      assert {:error, [{"consent", {message, opts}}]} = Rows.to_rows(broken, loaders())
      assert message =~ "declares"
      assert opts[:section] == 2
      assert opts[:declared] == 2
    end

    test "refuse a membership that is not an ordinal of a declared section" do
      definition = fixture()

      for given <- [2, -1, "0", :first] do
        broken = %{
          definition
          | questions:
              Enum.map(definition.questions, fn question ->
                if question.key == "consent", do: %{question | section: given}, else: question
              end)
        }

        assert {:error, [{"consent", {message, opts}}]} = Rows.to_rows(broken, loaders())
        assert message =~ "declares"
        assert opts[:section] == given
        assert opts[:declared] == 2
      end
    end

    test "refuse stored rows whose membership names a section they do not carry" do
      rows = rows!(fixture())

      broken = %{
        rows
        | questions:
            Enum.map(rows.questions, fn row ->
              if row.key == "consent", do: %{row | section_position: 7}, else: row
            end)
      }

      assert {:error, [{"consent", {message, opts}}]} = Rows.from_rows(broken, loaders())
      assert message =~ "declares"
      assert opts[:section] == 7
    end

    test "refuse a section that is not one" do
      assert {:error, [sections: {message, opts}]} =
               Rows.to_rows(%{fixture() | sections: [:about_you]}, loaders())

      assert message =~ "not a section"
      assert opts[:section] == 0
    end

    test "refuse a section whose title a renderer could not show" do
      assert {:error, [title: {_message, opts}]} =
               Rows.to_rows(%{fixture() | sections: [%Section{title: ""}]}, loaders())

      assert opts[:section] == 0
    end

    test "refuse sections that are not a list" do
      assert {:error, [sections: {message, _opts}]} =
               Rows.to_rows(%{fixture() | sections: %{}}, loaders())

      assert message =~ "ordered list"
    end

    test "refuse stored rows numbered with a gap, which would renumber every section after it" do
      rows = rows!(fixture())

      gapped = %{
        rows
        | sections: [
            %{position: 0, title: "About you", description: nil},
            %{position: 2, title: "The visit", description: nil}
          ]
      }

      assert {:error, [sections: {message, opts}]} = Rows.from_rows(gapped, loaders())
      assert message =~ "numbered from zero with no gaps"
      assert opts[:positions] == [0, 2]
    end

    test "refuse stored rows whose title is not text" do
      rows = rows!(fixture())
      broken = %{rows | sections: [%{position: 0, title: nil, description: nil}]}

      assert {:error, [title: _]} = Rows.from_rows(broken, loaders())
    end

    test "refuse stored rows that are not a list" do
      assert {:error, [sections: {message, []}]} =
               Rows.from_rows(%{rows!(fixture()) | sections: nil}, loaders())

      assert message =~ "list of stored rows"
    end
  end

  describe "the default options" do
    test "are no host loaders, which is what a definition of built-in types needs" do
      {:ok, definition} =
        Definition.new(
          slug: "builtin_only",
          kind: :survey,
          assurance: :plain,
          signature_required: :none,
          questions: [boolean_question()],
          entry: "a",
          edges: %{"a" => [%{target: {:terminal, "done"}}]}
        )

      assert {:ok, rows} = Rows.to_rows(definition)
      assert {:ok, ^definition} = Rows.from_rows(rows)
    end
  end

  describe "normalisation" do
    test "collapses an edge carrying a nil guard onto one carrying no guard key" do
      explicit = with_edges(fixture(), "sign", [%{target: {:terminal, "done"}, guard: nil}])
      implicit = with_edges(fixture(), "sign", [%{target: {:terminal, "done"}}])

      assert rows!(explicit) == rows!(implicit)
      assert {:ok, loaded} = Rows.from_rows(rows!(explicit), loaders())
      assert loaded.edges["sign"] == [%{target: {:terminal, "done"}}]
    end

    test "leaves a declared group absent from the configuration as no option rows" do
      question = %Question{key: "a", label: "A", gate: :optional, type: %Groupless{}}

      rows =
        rows!(
          %{fixture() | questions: [question], edges: %{"a" => [%{target: {:terminal, "done"}}]}},
          loaders: [GrouplessLoader]
        )

      assert [%{options: [], config: %{}}] = rows.questions
    end
  end

  describe "a validity or retention a store must not silently drop" do
    test "refuses a validity that is not a period" do
      assert {:error, [validity: {message, options}]} =
               Rows.to_rows(%{fixture() | validity: :forever}, loaders())

      assert message =~ "must be nil or"
      assert options[:given] == ":forever"
    end

    test "refuses a retention that is not a period" do
      assert {:error, [retention: {_message, _options}]} =
               Rows.to_rows(%{fixture() | retention: {:statutory, 0}}, loaders())
    end
  end

  describe "a moment on the way through" do
    test "comes back at the precision the column holds" do
      {:ok, published, []} =
        Definition.publish(fixture(), published_at: ~U[2026-09-07 08:00:00Z])

      rows = rows!(published)

      assert rows.published_at == ~U[2026-09-07 08:00:00.000000Z]
      assert {:ok, stored} = Rows.from_rows(rows, loaders())
      assert stored.published_at == ~U[2026-09-07 08:00:00.000000Z]
      assert Definition.checksum(stored) == published.checksum
    end

    test "in another zone comes back in the one the column holds" do
      offset = %DateTime{
        year: 2026,
        month: 9,
        day: 7,
        hour: 10,
        minute: 0,
        second: 0,
        microsecond: {0, 0},
        time_zone: "Europe/Warsaw",
        zone_abbr: "CEST",
        utc_offset: 3600,
        std_offset: 3600
      }

      assert {:ok, rows} = Rows.to_rows(%{fixture() | published_at: offset}, loaders())
      assert rows.published_at == ~U[2026-09-07 08:00:00.000000Z]
    end

    test "that is not a moment at all is an error" do
      assert {:error, [published_at: {"must be a %{struct}", [struct: DateTime]}]} =
               Rows.to_rows(%{fixture() | published_at: "2026-09-07"}, loaders())
    end
  end

  describe "a definition a store must not write" do
    test "refuses an edge out of a question that does not exist" do
      broken = with_edges(fixture(), "ghost", [%{target: {:terminal, "done"}}])

      assert {:error, [{"ghost", {message, []}}]} = Rows.to_rows(broken, loaders())
      assert message =~ "not a question of this definition"
    end

    test "refuses an edge into a question that does not exist" do
      broken = with_edges(fixture(), "sign", [%{target: {:node, "ghost"}}])

      assert {:error, [{"sign", {message, options}}]} = Rows.to_rows(broken, loaders())
      assert message =~ "not a question of this definition"
      assert options[:edge] == 0
    end

    test "refuses a target that is neither a node nor a named terminal" do
      for target <- [{:terminal, ""}, {:elsewhere, "done"}, "done", nil] do
        broken = with_edges(fixture(), "sign", [%{target: target}])

        assert {:error, [{"sign", {message, _options}}]} = Rows.to_rows(broken, loaders())
        assert message =~ "a target is a node or a named terminal"
      end
    end

    test "refuses an edge attribute it cannot store" do
      broken = with_edges(fixture(), "sign", [%{target: {:terminal, "done"}, weight: 3}])

      assert {:error, [{"sign", {message, options}}]} = Rows.to_rows(broken, loaders())
      assert message =~ "unsupported attribute"
      assert options[:attribute] == :weight
    end

    test "refuses an edge that is not a map of attributes" do
      broken = with_edges(fixture(), "sign", [{:terminal, "done"}])

      assert {:error, [{"sign", {message, _options}}]} = Rows.to_rows(broken, loaders())
      assert message =~ "not a map of edge attributes"
    end

    test "refuses a node whose edges are not a list" do
      broken = with_edges(fixture(), "sign", %{target: {:terminal, "done"}})

      assert {:error, [{"sign", {message, []}}]} = Rows.to_rows(broken, loaders())
      assert message =~ "ordered list of edges"
    end

    test "refuses a guard outside the grammar" do
      broken =
        with_edges(fixture(), "sign", [%{guard: ["add", "age", 1], target: {:terminal, "x"}}])

      assert {:error, [{"sign", {message, _options}}]} = Rows.to_rows(broken, loaders())
      assert message =~ "not a guard in the grammar"
    end

    test "refuses a guard that is not an array" do
      broken = with_edges(fixture(), "sign", [%{guard: "age > 1", target: {:terminal, "x"}}])

      assert {:error, [{"sign", {message, _options}}]} = Rows.to_rows(broken, loaders())
      assert message =~ "not an expression array"
    end

    test "refuses a guard consulting a question the definition does not declare" do
      broken =
        with_edges(fixture(), "sign", [
          %{guard: ["eq", "ghost", 1], target: {:terminal, "x"}},
          %{target: {:terminal, "done"}}
        ])

      assert {:error, [{"sign", {message, options}}]} = Rows.to_rows(broken, loaders())
      assert message =~ "consults"
      assert options[:reference] == "ghost"
    end

    test "refuses edges that are not a map" do
      assert {:error, [edges: {message, []}]} =
               Rows.to_rows(%{fixture() | edges: [{"a", []}]}, loaders())

      assert message =~ "map question keys"
    end

    test "refuses questions that are not a list" do
      assert {:error, [questions: {message, _options}]} =
               Rows.to_rows(%{fixture() | questions: %{}}, loaders())

      assert message =~ "must be a list"
    end

    test "refuses something in the question list that is not a question" do
      assert {:error, [questions: {message, _options}]} =
               Rows.to_rows(%{fixture() | questions: [:a_question]}, loaders())

      assert message =~ "not a question"
    end

    test "refuses a question whose type implements nothing" do
      question = %Question{key: "a", label: "A", gate: :optional, type: %URI{}}

      assert {:error, [{"a", {message, _options}}]} =
               Rows.to_rows(%{fixture() | questions: [question]}, loaders())

      assert message =~ "does not implement"
    end

    test "refuses a question with no type at all" do
      question = %Question{key: "a", label: "A", gate: :optional, type: nil}

      assert {:error, [{"a", {"has no field type", []}}]} =
               Rows.to_rows(%{fixture() | questions: [question]}, loaders())
    end

    test "refuses a host type whose configuration does not read back as itself" do
      question = %Question{
        key: "a",
        label: "A",
        gate: :optional,
        type: %Lossy{precision: :approximate}
      }

      assert {:error, [{"a", {message, options}}]} =
               Rows.to_rows(%{fixture() | questions: [question]}, loaders: [LossyLoader])

      assert message =~ "does not read back as itself"
      assert options[:type] == "lossy"
    end

    test "refuses a type whose configuration its own loader will not read" do
      question = %Question{key: "a", label: "A", gate: :optional, type: %Unreadable{}}

      assert {:error, [{"a", {message, _options}}]} =
               Rows.to_rows(%{fixture() | questions: [question]}, loaders: [UnreadableLoader])

      assert message =~ "is above"
    end

    test "refuses a type whose configuration is not an object" do
      question = %Question{key: "a", label: "A", gate: :optional, type: %NotAnObject{}}

      assert {:error, [{"a", {message, _options}}]} =
               Rows.to_rows(%{fixture() | questions: [question]}, loaders())

      assert message =~ "not an object"
    end

    test "refuses a declared option group that is not a list" do
      question = %Question{key: "a", label: "A", gate: :optional, type: %BadGroup{options: "red"}}

      assert {:error, [{"a", {message, []}}]} =
               Rows.to_rows(%{fixture() | questions: [question]}, loaders: [BadGroupLoader])

      assert message =~ "not a list"
    end

    test "refuses an option that is not a value and a label" do
      question = %Question{key: "a", label: "A", gate: :optional, type: %BadGroup{options: ["red"]}}

      assert {:error, [{"a", {message, _options}}]} =
               Rows.to_rows(%{fixture() | questions: [question]}, loaders: [BadGroupLoader])

      assert message =~ "not"
    end

    test "refuses something that is not a definition" do
      assert {:error, [definition: {message, _options}]} = Rows.to_rows(%{}, loaders())
      assert message =~ "must be an"
    end
  end

  describe "rows a store must not return" do
    test "refuse a classification this node does not know" do
      rows = %{rows!(fixture()) | kind: "a_kind_no_module_declares"}

      assert {:error, [kind: {message, _options}]} = Rows.from_rows(rows, loaders())
      assert message =~ "does not know"
    end

    test "refuse a classification that is not an identifier" do
      rows = %{rows!(fixture()) | kind: "Survey"}

      assert {:error, [kind: {"must match %{pattern}", _options}]} = Rows.from_rows(rows, loaders())
    end

    test "refuse an enumeration that is neither an atom nor text" do
      rows = %{rows!(fixture()) | assurance: 3}

      assert {:error, [assurance: {message, _options}]} = Rows.from_rows(rows, loaders())
      assert message =~ "must be one of"
    end

    test "refuse a classification that is not text at all" do
      rows = %{rows!(fixture()) | kind: 3}

      assert {:error, [kind: {message, _options}]} = Rows.from_rows(rows, loaders())
      assert message =~ "not a classification"
    end

    test "accept a classification already given as an atom" do
      rows = %{rows!(fixture()) | kind: :survey}

      assert {:ok, definition} = Rows.from_rows(rows, loaders())
      assert definition.kind == :survey
    end

    test "accept the enumerations as text, which is how a column holds them" do
      original = fixture()

      rows =
        rows!(original)
        |> Map.merge(%{assurance: "sealed", signature_required: "none", status: "draft"})
        |> Map.update!(:questions, fn questions ->
          Enum.map(questions, &%{&1 | gate: Atom.to_string(&1.gate)})
        end)

      assert {:ok, ^original} = Rows.from_rows(rows, loaders())
    end

    test "refuse an enumeration nothing declares" do
      for {field, value} <- [assurance: "notarised", signature_required: "stamped", status: "live"] do
        rows = Map.put(rows!(fixture()), field, value)

        assert {:error, [{^field, {message, _options}}]} = Rows.from_rows(rows, loaders())
        assert message =~ "must be one of"
      end
    end

    test "refuse a gate nothing declares" do
      rows =
        Map.update!(rows!(fixture()), :questions, fn [first | rest] ->
          [%{first | gate: "mandatory"} | rest]
        end)

      assert {:error, [{"consent", {message, _options}}]} = Rows.from_rows(rows, loaders())
      assert message =~ "must be one of"
    end

    test "refuse a field type nothing can load" do
      rows =
        Map.update!(rows!(fixture()), :questions, fn [first | rest] ->
          [%{first | type: "carrier_pigeon"} | rest]
        end)

      assert {:error, [{"consent", {message, options}}]} = Rows.from_rows(rows, loaders())
      assert message =~ "unknown field type"
      assert options[:type] == "carrier_pigeon"
    end

    test "refuse a question the constructor would refuse" do
      rows =
        Map.update!(rows!(fixture()), :questions, fn [first | rest] ->
          [%{first | label: ""} | rest]
        end)

      assert {:error, [label: {message, []}]} = Rows.from_rows(rows, loaders())
      assert message =~ "text the respondent can read"
    end

    test "refuse a draft carrying publication fields" do
      rows = %{rows!(fixture()) | checksum: "d2-sha256:whatever"}

      assert {:error, [status: {message, []}]} = Rows.from_rows(rows, loaders())
      assert message =~ "carries publication fields"
    end

    test "refuse a published version with no moment" do
      {:ok, published, []} = Definition.publish(fixture())
      rows = %{rows!(published) | published_at: nil}

      assert {:error, [published_at: {message, []}]} = Rows.from_rows(rows, loaders())
      assert message =~ "absent from a published version"
    end

    test "refuse a published version with no checksum" do
      {:ok, published, []} = Definition.publish(fixture())
      rows = %{rows!(published) | checksum: ""}

      assert {:error, [checksum: {message, []}]} = Rows.from_rows(rows, loaders())
      assert message =~ "absent from a published version"
    end

    test "refuse a published moment that is not a moment" do
      {:ok, published, []} = Definition.publish(fixture())
      rows = %{rows!(published) | published_at: "yesterday"}

      assert {:error, [published_at: _]} = Rows.from_rows(rows, loaders())
    end

    test "refuse questions or edges that are not lists of rows" do
      assert {:error, [questions: {message, []}]} =
               Rows.from_rows(%{rows!(fixture()) | questions: %{}}, loaders())

      assert message =~ "list of stored rows"

      assert {:error, [edges: {message, []}]} =
               Rows.from_rows(%{rows!(fixture()) | edges: %{}}, loaders())

      assert message =~ "list of stored rows"
    end

    test "refuse a definition the constructor would refuse" do
      rows = %{rows!(fixture()) | version: 0}

      assert {:error, [version: _]} = Rows.from_rows(rows, loaders())
    end

    test "refuse something that is not a row set at all" do
      assert {:error, [definition: {message, []}]} = Rows.from_rows(:nothing, loaders())
      assert message =~ "stored rows of a definition"
    end
  end

  describe "load_type/2" do
    test "reads a type back without a whole definition" do
      row = %{type: "boolean", config: %{}, options: []}

      assert Rows.load_type(row) == {:ok, %FieldType.Boolean{}}
    end

    test "leaves a name no loader claims to its own configuration" do
      row = %{
        type: Fixtures.loaders() |> hd() |> then(fn _ -> "conformance_choice" end),
        config: %{"options" => [%{"value" => "a", "label" => "A"}]},
        options: []
      }

      assert {:ok, type} = Rows.load_type(row, Fixtures.loaders())
      assert Enum.map(FieldType.options(type), & &1.value) == ["a"]
    end
  end

  defp question_row(rows, key), do: Enum.find(rows.questions, &(&1.key == key))

  defp with_edges(definition, key, edges) do
    %{definition | edges: Map.put(definition.edges, key, edges)}
  end

  defp boolean_question do
    %Question{key: "a", label: "A", gate: :optional, type: %FieldType.Boolean{}}
  end
end
