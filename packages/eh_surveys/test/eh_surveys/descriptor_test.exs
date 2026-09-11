defmodule EhSurveys.DescriptorTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Descriptor
  alias EhSurveys.Descriptor.Field
  alias EhSurveys.FieldType
  alias EhSurveys.Grant
  alias EhSurveys.Question
  alias EhSurveys.Runner
  alias EhSurveys.Store.Conformance.Fixtures

  doctest Descriptor
  doctest Field

  defp published(questions, edges, entry) do
    {:ok, definition} =
      Definition.new(slug: "form", kind: :survey, assurance: :plain, signature_required: :none)

    {:ok, published, _warnings} =
      Definition.publish(%{definition | questions: questions, entry: entry, edges: edges})

    published
  end

  defp question(key, gate, type, label \\ "A question") do
    {:ok, question} = Question.new(%{key: key, label: label, gate: gate, type: type})
    question
  end

  # name and age share a page; colour is on its own.
  defp paged do
    {:ok, definition} =
      Definition.new(slug: "form", kind: :survey, assurance: :plain, signature_required: :none)

    questions = [
      %{question("name", :optional, %FieldType.Text{}, "Your name") | section: 0},
      %{question("age", :optional, %FieldType.Number{}, "Your age") | section: 0},
      question("colour", :optional, %FieldType.Text{}, "Favourite colour")
    ]

    {:ok, published, _warnings} =
      Definition.publish(%{
        definition
        | questions: questions,
          entry: "name",
          edges: %{
            "name" => [%{target: {:node, "age"}}],
            "age" => [%{target: {:node, "colour"}}],
            "colour" => [%{target: {:terminal, "done"}}]
          },
          sections: [
            %EhSurveys.Section{title: "About you", description: "Both at once."}
          ]
      })

    published
  end

  defp start(definition) do
    {:ok, grant} = Grant.new(identity_method: "kiosk_operator")
    {:ok, descriptor, state} = Runner.start(definition, grant, channel: "kiosk", ttl: {:hours, 1})
    {descriptor, state}
  end

  describe "the field being asked" do
    test "carries the question's own members and the value the draft holds" do
      definition =
        published(
          [
            question(
              "colour",
              :required,
              %FieldType.SelectOne{
                options: [
                  %FieldType.Option{value: "red", label: "Red"},
                  %FieldType.Option{value: "blue", label: "Blue"}
                ]
              },
              "Favourite colour"
            )
          ],
          %{"colour" => [%{target: {:terminal, "done"}}]},
          "colour"
        )

      {descriptor, state} = start(definition)
      field = Descriptor.asking(descriptor)

      assert field.key == "colour"
      assert field.type == "select_one"
      assert field.label == "Favourite colour"
      assert field.gate == :required
      assert field.value == nil
      assert field.outcome == nil

      {:reprompt, _errors, refused, _state} = Runner.answer(state, "colour", "green")
      assert Descriptor.errors(refused, "colour") != []
      assert Descriptor.asking(refused).value == nil
    end

    test "options are the author's order, and there is no shuffle field anywhere" do
      definition =
        published(
          [
            question("colour", :required, %FieldType.SelectOne{
              options: [
                %FieldType.Option{value: "red", label: "Red"},
                %FieldType.Option{value: "blue", label: "Blue"},
                %FieldType.Option{value: "green", label: "Green"}
              ]
            })
          ],
          %{"colour" => [%{target: {:terminal, "done"}}]},
          "colour"
        )

      {descriptor, _state} = start(definition)
      field = Descriptor.asking(descriptor)

      assert Enum.map(field.options, & &1.value) == ["red", "blue", "green"]

      # ADR 0011: not an empty shuffle member, not a nil one, not a seed.
      members = Map.keys(Map.from_struct(descriptor)) ++ Map.keys(Map.from_struct(field))

      refute Enum.any?(members, fn member ->
               String.contains?(Atom.to_string(member), ["shuffle", "permut", "random", "seed"])
             end)
    end

    test "a type with no options says so with nil rather than an empty list" do
      definition =
        published(
          [question("notes", :optional, %FieldType.Text{})],
          %{"notes" => [%{target: {:terminal, "done"}}]},
          "notes"
        )

      {descriptor, _state} = start(definition)

      assert Descriptor.asking(descriptor).options == nil
    end

    test "solicits_answer?/1 is false for the two types that produce no answer" do
      statement = Field.for(question("t", :optional, %FieldType.Statement{}), nil, nil)
      signature = Field.for(question("s", :optional, %FieldType.Signature{}), nil, nil)
      text = Field.for(question("n", :optional, %FieldType.Text{}), nil, nil)

      refute Field.solicits_answer?(statement)
      refute Field.solicits_answer?(signature)
      assert Field.solicits_answer?(text)
    end
  end

  describe "the next actions" do
    test "an optional question may be answered, skipped or refused" do
      definition =
        published(
          [question("notes", :optional, %FieldType.Text{})],
          %{"notes" => [%{target: {:terminal, "done"}}]},
          "notes"
        )

      {descriptor, _state} = start(definition)

      assert descriptor.actions == [
               %{action: :answer, question: "notes"},
               %{action: :skip, question: "notes"},
               %{action: :refuse, question: "notes"}
             ]

      assert Descriptor.permits?(descriptor, %{action: :skip, question: "notes"})
      refute Descriptor.permits?(descriptor, %{action: :complete})
    end

    test "a blocking question may only be answered" do
      definition =
        published(
          [question("consent", :blocking, %FieldType.Consent{})],
          %{"consent" => [%{target: {:terminal, "done"}}]},
          "consent"
        )

      {descriptor, _state} = start(definition)

      assert descriptor.actions == [%{action: :answer, question: "consent"}]
    end

    test "a statement is presented, and is not answered or skipped" do
      definition =
        published(
          [question("terms", :optional, %FieldType.Statement{})],
          %{"terms" => [%{target: {:terminal, "done"}}]},
          "terms"
        )

      {descriptor, _state} = start(definition)

      assert descriptor.actions == [%{action: :present, question: "terms"}]
    end

    test "a signature is signed, and may still be passed over when the gate allows" do
      definition =
        published(
          [question("sign", :optional, %FieldType.Signature{})],
          %{"sign" => [%{target: {:terminal, "done"}}]},
          "sign"
        )

      {descriptor, _state} = start(definition)

      assert descriptor.actions == [
               %{action: :sign, question: "sign"},
               %{action: :skip, question: "sign"},
               %{action: :refuse, question: "sign"}
             ]
    end

    test "a fill at a terminal offers completion and asks nothing" do
      definition =
        published(
          [question("notes", :optional, %FieldType.Text{})],
          %{"notes" => [%{target: {:terminal, "done"}}]},
          "notes"
        )

      {_descriptor, state} = start(definition)
      {:ok, descriptor, _state} = Runner.outcome(state, "notes", :skipped)

      assert descriptor.status == :complete
      assert descriptor.questions == []
      assert descriptor.actions == [%{action: :complete}]
      assert Descriptor.asking(descriptor) == nil
    end
  end

  describe "progress" do
    test "is the draft's estimate, and the status is what says whether it is over" do
      definition = Fixtures.definition(assurance: :plain)
      {:ok, published, _warnings} = Definition.publish(definition)
      {:ok, grant} = Grant.new(identity_method: "kiosk_operator")

      {:ok, descriptor, state} =
        Runner.start(published, grant, channel: "kiosk", ttl: {:hours, 1})

      assert descriptor.progress == %{
               questions: 16,
               recorded: 0,
               answered: 0,
               fraction: 0.0
             }

      {:ok, descriptor, _state} = Runner.answer(state, "consent", false)

      # One of sixteen recorded, and yet the fill is over: the graph decides,
      # not the count.
      assert descriptor.progress.recorded == 1
      assert descriptor.progress.fraction == 1 / 16
      assert descriptor.status == :complete
    end
  end

  describe "errors" do
    test "are keyed by question key, and a fill-level error has somewhere to go" do
      assert Descriptor.keyed([{"age", {"is above %{max}", [max: 120]}}]) == %{
               "age" => [{"is above %{max}", [max: 120]}]
             }

      assert Descriptor.keyed([{:channel, {"is required", []}}]) == %{
               "_" => [{"is required", []}]
             }
    end

    test "several errors for one key are kept in order" do
      errors = [
        {"age", {"is below %{min}", [min: 0]}},
        {"age", {"is not an integer", []}}
      ]

      assert Descriptor.keyed(errors) == %{
               "age" => [{"is below %{min}", [min: 0]}, {"is not an integer", []}]
             }
    end

    test "errors/2 answers with an empty list for a key with none" do
      definition =
        published(
          [question("notes", :optional, %FieldType.Text{})],
          %{"notes" => [%{target: {:terminal, "done"}}]},
          "notes"
        )

      {descriptor, _state} = start(definition)

      assert Descriptor.errors(descriptor, "notes") == []
    end
  end

  describe "a page" do
    test "offers every question of it, with the section's own text" do
      {descriptor, _state} = start(paged())

      assert Enum.map(descriptor.questions, & &1.key) == ["name", "age"]

      assert descriptor.section == %{
               position: 0,
               title: "About you",
               description: "Both at once."
             }

      assert Descriptor.asking(descriptor).key == "name"
    end

    test "offers the actions of each question, in the page's order" do
      {descriptor, _state} = start(paged())

      assert descriptor.actions == [
               %{action: :answer, question: "name"},
               %{action: :skip, question: "name"},
               %{action: :refuse, question: "name"},
               %{action: :answer, question: "age"},
               %{action: :skip, question: "age"},
               %{action: :refuse, question: "age"}
             ]
    end

    test "keeps offering a question that has been answered, and asks the next one" do
      {_descriptor, state} = start(paged())
      {:ok, descriptor, _state} = Runner.answer(state, "name", "Ada")

      assert Enum.map(descriptor.questions, & &1.key) == ["name", "age"]
      assert Enum.find(descriptor.questions, &(&1.key == "name")).value == "Ada"
      assert Descriptor.asking(descriptor).key == "age"
      assert Descriptor.permits?(descriptor, %{action: :answer, question: "name"})
    end

    test "carries no section for a question in none, and none at a terminal" do
      {_descriptor, state} = start(paged())
      {:ok, _d, state} = Runner.answer(state, "name", "Ada")
      {:ok, descriptor, state} = Runner.answer(state, "age", 37)

      assert Enum.map(descriptor.questions, & &1.key) == ["colour"]
      assert descriptor.section == nil

      {:ok, descriptor, _state} = Runner.answer(state, "colour", "anything")

      assert descriptor.questions == []
      assert descriptor.section == nil
      assert Descriptor.asking(descriptor) == nil
      assert descriptor.actions == [%{action: :complete}]
    end

    test "raises when the sections given do not carry the one the page names" do
      {_descriptor, state} = start(paged())

      assert_raise Enum.OutOfBoundsError, fn ->
        Descriptor.for(Runner.draft(state), Runner.position(state), channel: "kiosk")
      end
    end
  end

  describe "the whole form" do
    test "fields/2 is the definition's declared order with what the draft holds" do
      definition = Fixtures.definition(assurance: :plain)
      {:ok, published, _warnings} = Definition.publish(definition)
      {:ok, grant} = Grant.new(identity_method: "kiosk_operator")
      {:ok, _d, state} = Runner.start(published, grant, channel: "kiosk", ttl: {:hours, 1})
      {:ok, _d, state} = Runner.answer(state, "consent", true)

      fields = Descriptor.fields(Runner.draft(state), published.questions)

      assert Enum.map(fields, & &1.key) == Fixtures.keys()
      assert Enum.find(fields, &(&1.key == "consent")).value == true
      assert Enum.find(fields, &(&1.key == "notes")).value == nil
    end
  end

  # ── M39: the descriptor is sufficient to draw every type ───────────────────
  #
  # Each of the first three has an "other half", because a renderer that reads
  # nothing passes the first half of all of them: assert what is drawn, then
  # change the author's declaration and assert it changed.
  describe "config reaches the renderer" do
    defp grid(rows) do
      {:ok, grid} =
        FieldType.Grid.from_config(%{
          "rows" => rows,
          "columns" => [
            %{"value" => "yes", "label" => "Yes"},
            %{"value" => "no", "label" => "No"}
          ]
        })

      grid
    end

    defp row_labels(field), do: Enum.map(field.config["rows"], & &1["label"])

    test "a grid's rows are in the author's order, and reordering them reorders the field" do
      morning = %{"value" => "morning", "label" => "Morning"}
      evening = %{"value" => "evening", "label" => "Evening"}

      asked = Field.for(question("doses", :required, grid([morning, evening])), nil, nil)
      reordered = Field.for(question("doses", :required, grid([evening, morning])), nil, nil)

      # The rows are what was asked; `options` is the choice set, which for a
      # grid is the columns (`canon-v1` §6.5). Both are needed and they differ.
      assert row_labels(asked) == ["Morning", "Evening"]
      assert Enum.map(asked.options, & &1.value) == ["yes", "no"]

      assert row_labels(reordered) == ["Evening", "Morning"]
    end

    test "a scale carries its own range and the names of its ends" do
      {:ok, narrow} = FieldType.Scale.from_config(%{"min" => 1, "max" => 5})

      {:ok, wide} =
        FieldType.Scale.from_config(%{
          "min" => 0,
          "max" => 10,
          "min_label" => "Not at all",
          "max_label" => "Completely"
        })

      narrow = Field.for(question("mood", :required, narrow), nil, nil)
      wide = Field.for(question("mood", :required, wide), nil, nil)

      assert {narrow.config["min"], narrow.config["max"]} == {1, 5}
      assert {wide.config["min"], wide.config["max"]} == {0, 10}
      assert wide.config["min_label"] == "Not at all"
      assert wide.config["max_label"] == "Completely"

      # A scale has no options at all, so before `config` there was nothing on
      # the field to tell these two apart.
      assert narrow.options == nil
    end

    test "a ranking says how many entries cast/2 will accept" do
      options =
        Enum.map(~w(speed cost warmth hours), &%{"value" => &1, "label" => String.capitalize(&1)})

      {:ok, ranking} = FieldType.Ranking.from_config(%{"options" => options, "top_n" => 2})
      field = Field.for(question("priorities", :required, ranking), nil, nil)

      assert field.config["top_n"] == 2
      assert length(field.options) == 4

      # The other half, and it is the defect: a renderer that knew only
      # `options` would ask for all four, and every answer it collected would
      # be refused.
      assert {:ok, _value} = FieldType.cast(ranking, ["speed", "cost"])
      assert {:error, _error} = FieldType.cast(ranking, ~w(speed cost warmth hours))
    end

    test "a host field type's config arrives whole, including keys the library cannot know" do
      # Loaded the way a host's type is actually loaded — through `:loaders`,
      # from a stored row — rather than by holding the struct. `allow_other` is
      # a key this library has no concept of, and it is the one being read back.
      {:ok, loaded} =
        FieldType.Loader.load(
          %{
            "type" => "conformance_choice",
            "config" => %{
              "options" => [%{"value" => "a", "label" => "A"}],
              "allow_other" => true
            }
          },
          [EhSurveys.Store.Conformance.HostLoader]
        )

      field = Field.for(question("choice", :optional, loaded), nil, nil)

      assert field.type == "conformance_choice"
      assert field.config["allow_other"] == true
      assert field.config["options"] == [%{"value" => "a", "label" => "A"}]
    end

    test "every built-in type answers with a map, so a renderer may always read it" do
      for type <- FieldType.Loader.built_in() do
        {:ok, loaded} = FieldType.Loader.load(%{"type" => type, "config" => config_for(type)})
        field = Field.for(question("q", :optional, loaded), nil, nil)

        assert is_map(field.config), "#{type} did not carry a config map"
      end
    end

    # The configs the option-bearing types cannot be built without.
    defp config_for(type) when type in ["select_one", "select_many", "ranking"],
      do: %{"options" => [%{"value" => "a", "label" => "A"}]}

    defp config_for("grid"),
      do: %{
        "rows" => [%{"value" => "r", "label" => "R"}],
        "columns" => [%{"value" => "c", "label" => "C"}]
      }

    defp config_for(_type), do: %{}
  end
end
