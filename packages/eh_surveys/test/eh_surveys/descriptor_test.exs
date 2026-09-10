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
end
