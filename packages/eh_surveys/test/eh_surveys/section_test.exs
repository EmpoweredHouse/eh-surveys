defmodule EhSurveys.SectionTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Descriptor
  alias EhSurveys.FieldType
  alias EhSurveys.Grant
  alias EhSurveys.Question
  alias EhSurveys.Runner
  alias EhSurveys.Section
  alias EhSurveys.Submission

  doctest Section

  @answers %{
    "full_name" => "Ada Lovelace",
    "age" => 37,
    "notes" => "nothing to add",
    "colour" => "red"
  }

  describe "new/1" do
    test "takes a title and an optional description" do
      assert {:ok, section} = Section.new(%{title: "About you", description: "Two questions."})
      assert section.title == "About you"
      assert section.description == "Two questions."

      assert {:ok, %Section{description: nil}} = Section.new(%{title: "About you"})
    end

    test "refuses a title that is not text a renderer can show" do
      assert {:error, [title: {message, []}]} = Section.new(%{title: nil})
      assert message =~ "text a renderer can show"

      assert {:error, [title: _]} = Section.new(%{title: ""})
      assert {:error, [title: _]} = Section.new(%{title: :about_you})
    end

    test "refuses a description that is present and empty" do
      assert {:error, [description: {message, []}]} =
               Section.new(%{title: "About you", description: ""})

      assert message =~ "text, or absent"
    end

    test "raises without a title, because a page grouping with no name is not one" do
      assert_raise ArgumentError, fn -> Section.new(%{description: "Two questions."}) end
    end
  end

  describe "validate/1" do
    test "reports both members at once" do
      errors = Section.validate(%Section{title: "", description: ""})

      assert Keyword.keys(errors) == [:title, :description]
    end

    test "refuses anything that is not a section" do
      assert [sections: {"must be a %{struct}", [struct: Section]}] = Section.validate(nil)
    end
  end

  describe "a definition carrying sections" do
    test "validates each of them, naming which one is wrong" do
      {:ok, draft} = draft()

      assert {:error, errors} =
               Definition.new(
                 draft
                 |> Map.from_struct()
                 |> Map.put(:sections, [%Section{title: ""}])
               )

      assert [title: {_message, opts}] = errors
      assert opts[:section] == 0
    end

    test "refuses sections that are not a list" do
      {:ok, draft} = draft()

      assert {:error, [sections: {message, _opts}]} =
               Definition.new(draft |> Map.from_struct() |> Map.put(:sections, %{}))

      assert message =~ "ordered list"
    end
  end

  describe "the record does not know a section exists" do
    test "the same answers produce identical bytes and one digest, page-wise or one at a time" do
      sectioned = published(sections: true)
      plain = published(sections: false)

      assert sectioned.checksum != plain.checksum,
             "a section is content, so it must move the definition's checksum"

      paged = complete(fill(sectioned, ["full_name", "age", "notes", "colour"]))
      one_at_a_time = complete(fill(plain, ["full_name", "age", "notes", "colour"]))

      assert Submission.bytes(paged) == Submission.bytes(one_at_a_time)
      assert Submission.digest(paged) == Submission.digest(one_at_a_time)

      assert :ok = Submission.verify(paged)
    end

    test "the order the page was filled in does not reach the record either" do
      sectioned = published(sections: true)

      forwards = complete(fill(sectioned, ["full_name", "age", "notes", "colour"]))
      backwards = complete(fill(sectioned, ["notes", "age", "full_name", "colour"]))

      assert Submission.bytes(forwards) == Submission.bytes(backwards)

      assert Enum.map(Submission.path(forwards), & &1.question) == [
               "full_name",
               "age",
               "notes",
               "colour"
             ]
    end

    test "the payload's question entries carry the five members canon-v1 §6.5 lists" do
      record = complete(fill(published(sections: true), ["full_name", "age", "notes", "colour"]))

      for {_key, question} <- Submission.questions(record) do
        assert Enum.sort(Map.keys(question)) == ~w(gate hint label options type)
      end
    end
  end

  defp draft do
    Definition.new(slug: "intake", kind: :survey, assurance: :sealed, signature_required: :none)
  end

  # Two definitions of one slug and one version, differing in nothing but their
  # sections — so `template` is the same pair and the bytes have no licence to
  # differ. The definition checksum is not in the payload, which is what makes
  # the comparison possible at all.
  defp published(sections: sections?) do
    {:ok, definition} = draft()

    questions = [
      question("full_name", "Your name", %FieldType.Text{}, sections? && 0),
      question("age", "Your age", %FieldType.Number{}, sections? && 0),
      question("notes", "Anything else?", %FieldType.LongText{}, sections? && 0),
      question("colour", "Favourite colour", colour(), sections? && 1)
    ]

    edges = %{
      "full_name" => [%{target: {:node, "age"}}],
      "age" => [%{target: {:node, "notes"}}],
      "notes" => [%{target: {:node, "colour"}}],
      "colour" => [%{target: {:terminal, "done"}}]
    }

    declared =
      if sections? do
        [
          %Section{title: "About you", description: "Three at once."},
          %Section{title: "Preferences"}
        ]
      else
        []
      end

    {:ok, published, warnings} =
      Definition.publish(%{
        definition
        | questions: questions,
          entry: "full_name",
          edges: edges,
          sections: declared
      })

    # Section 1 holds one question, which `flow-v1` §9.2's reading makes a
    # warning rather than an error — and a warning never blocks.
    if sections?, do: assert(Keyword.keys(warnings) == [:sections]), else: assert(warnings == [])

    published
  end

  defp question(key, label, type, section) do
    {:ok, question} =
      Question.new(%{
        key: key,
        label: label,
        gate: :optional,
        type: type,
        section: section || nil
      })

    question
  end

  defp colour do
    %FieldType.SelectOne{
      options: [
        %FieldType.Option{value: "red", label: "Red"},
        %FieldType.Option{value: "blue", label: "Blue"}
      ]
    }
  end

  defp fill(definition, order) do
    {:ok, grant} = Grant.new(identity_method: "kiosk_operator")

    {:ok, descriptor, state} =
      Runner.start(definition, grant,
        channel: "kiosk",
        ttl: {:hours, 1},
        started_at: ~U[2026-09-07 08:00:00.000000Z]
      )

    order
    |> Enum.reduce({descriptor, state}, fn key, {descriptor, state} ->
      # The descriptor offered the key before it was answered, whatever order
      # the respondent works through the page in. On the unsectioned
      # definition that makes the same list of calls a strictly sequential
      # fill, which is the comparison the test is making.
      assert Descriptor.permits?(descriptor, %{action: :answer, question: key}),
             "#{key} must be on the page before it is answered"

      {:ok, descriptor, state} =
        Runner.answer(state, key, Map.fetch!(@answers, key), now: ~U[2026-09-07 08:05:00Z])

      {descriptor, state}
    end)
    |> elem(1)
  end

  defp complete(state) do
    {:ok, record} =
      Runner.complete(state,
        id: "record-1",
        submitted_at: ~U[2026-09-07 08:30:00.123456Z],
        received_at: ~U[2026-09-07 08:30:01.000000Z]
      )

    assert Submission.sealed?(record)

    record
  end
end
