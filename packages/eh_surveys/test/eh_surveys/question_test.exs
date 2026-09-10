defmodule EhSurveys.QuestionTest do
  use ExUnit.Case, async: true

  alias EhSurveys.FieldType
  alias EhSurveys.Gate
  alias EhSurveys.Question

  doctest Question

  @valid %{
    key: "consent_given",
    label: "Do you consent to the procedure?",
    hint: "You may withdraw at any time.",
    gate: :blocking,
    type: %FieldType.Consent{}
  }

  describe "construction" do
    test "@enforce_keys covers what a question cannot be without" do
      for key <- [:key, :label, :gate, :type] do
        assert_raise ArgumentError, fn -> Question.new(Map.delete(@valid, key)) end
      end
    end

    test "a hint is optional, and defaults to absent" do
      {:ok, question} = Question.new(Map.delete(@valid, :hint))
      assert question.hint == nil

      assert {:error, [hint: {"must be text, or absent", []}]} =
               Question.new(%{@valid | hint: ""})
    end

    test "refuses a key that is not a key, per canon-v1 §5.1" do
      assert {:error, [key: {"must match %{pattern}", [pattern: pattern]}]} =
               Question.new(%{@valid | key: "Consent Given"})

      assert pattern == EhSurveys.Key.pattern()
    end

    test "refuses a label the respondent could not read" do
      for label <- ["", nil, :label] do
        assert {:error, [label: {"must be text the respondent can read", []}]} =
                 Question.new(%{@valid | label: label})
      end
    end

    test "refuses a gate outside the three" do
      assert {:error, [gate: {"must be one of %{gates}", [gates: gates]}]} =
               Question.new(%{@valid | gate: :mandatory})

      assert gates == Gate.gates()
    end

    test "refuses a type that does not implement the protocol" do
      for type <- [:consent, %{}, nil] do
        assert {:error, [type: {"must be a struct implementing %{protocol}", opts}]} =
                 Question.new(%{@valid | type: type})

        assert opts == [protocol: FieldType]
      end
    end

    test "reports every problem at once, in the changeset shape" do
      assert {:error, errors} =
               Question.new(%{@valid | key: "Bad Key", label: "", gate: :mandatory})

      assert Keyword.keys(errors) == [:key, :label, :gate]

      for {_field, {message, opts}} <- errors do
        assert is_binary(message)
        assert is_list(opts)
      end
    end
  end

  describe "required is the gate" do
    test "there is no separate required flag to disagree with it" do
      {:ok, question} = Question.new(@valid)

      refute Map.has_key?(question, :required)

      assert Enum.sort(Map.keys(Map.from_struct(question))) ==
               [:gate, :hint, :key, :label, :section, :type]
    end

    test "the three gates say it once, and blocking is the strongest" do
      for gate <- Gate.gates() do
        assert {:ok, question} = Question.new(%{@valid | gate: gate})
        assert question.gate == gate
      end

      {:ok, question} = Question.new(@valid)
      assert Gate.blocking?(question.gate)
      assert Gate.answer_expected?(question.gate)
      refute Gate.permits_outcome?(question.gate, :refused)
    end
  end

  describe "delegating to the field type" do
    test "casts, reports its name, and refuses what the type refuses" do
      {:ok, question} = Question.new(@valid)

      assert Question.cast(question, true) == {:ok, true}
      assert Question.cast(question, "accepted") == {:error, {"is not true or false", []}}
      assert Question.canonical_value(question, true) == true
      assert Question.type_name(question) == "consent"
      assert Question.solicits_answer?(question)
      assert Question.options(question) == nil
    end

    test "carries the options a select type presents" do
      {:ok, type} =
        FieldType.SelectOne.from_config(%{
          "options" => [%{"value" => "a", "label" => "A"}, %{"value" => "b", "label" => "B"}]
        })

      {:ok, question} =
        Question.new(%{key: "choice", label: "Choose", gate: :required, type: type})

      assert Enum.map(Question.options(question), & &1.value) == ["a", "b"]
    end

    test "a statement solicits nothing, whatever its gate says" do
      {:ok, question} =
        Question.new(%{
          key: "terms",
          label: "The terms",
          gate: :optional,
          type: %FieldType.Statement{}
        })

      refute Question.solicits_answer?(question)

      assert Question.cast(question, "read") ==
               {:error, {"%{type} solicits no answer", [type: "statement"]}}
    end
  end

  describe "the description a question shows is its hint" do
    test "and it travels into the record, per canon-v1 §6.5.2" do
      {:ok, question} = Question.new(@valid)

      assert question.hint == "You may withdraw at any time."

      # There is no sixth payload member to put a description in: §6.5 is
      # frozen at gate, hint, label, options and type.
      refute Map.has_key?(question, :description)
    end
  end

  describe "the section a question is in" do
    test "defaults to none, and takes the ordinal of one" do
      assert {:ok, %Question{section: nil}} = Question.new(@valid)
      assert {:ok, %Question{section: 0}} = Question.new(Map.put(@valid, :section, 0))
      assert {:ok, %Question{section: 3}} = Question.new(Map.put(@valid, :section, 3))
    end

    test "must be an ordinal, because that is a section's identity" do
      for given <- [-1, "0", 1.0, :about_you] do
        assert {:error, [section: {message, []}]} =
                 Question.new(Map.put(@valid, :section, given))

        assert message =~ "ordinal of a section"
      end
    end
  end
end
