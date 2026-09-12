defmodule EhSurveys.Authoring.ParamsTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Authoring.Params
  alias EhSurveys.FieldType
  alias EhSurveys.Question
  alias EhSurveys.Section
  alias EhSurveys.Store.Conformance.Fixtures

  defp whole(overrides \\ %{}) do
    Map.merge(
      %{
        "slug" => "intake",
        "kind" => "survey",
        "assurance" => "plain",
        "signature_required" => "none"
      },
      overrides
    )
  end

  describe "the members it reads" do
    test "string keys and atom keys are the same request" do
      {:ok, from_strings} = Params.definition(whole())

      {:ok, from_atoms} =
        Params.definition(%{
          slug: "intake",
          kind: :survey,
          assurance: :plain,
          signature_required: :none
        })

      assert from_strings == from_atoms
    end

    test "a keyword list is a map of attributes" do
      assert {:ok, attributes} =
               Params.definition(
                 slug: "intake",
                 kind: :survey,
                 assurance: :plain,
                 signature_required: :none
               )

      assert attributes[:slug] == "intake"
    end

    test "something that is not a map of attributes says so" do
      for given <- [nil, "intake", 42, [1, 2, 3], ~D[2026-01-01]] do
        assert Params.definition(given) ==
                 {:error, [definition: {"must be a map of attributes", []}]}
      end
    end

    test "a member the library does not have is an error, whatever key it arrived under" do
      assert {:error, [definition: {message, opts}]} =
               Params.definition(whole(%{"colour_scheme" => "dark"}))

      assert message == "does not have the member %{member}"
      assert opts[:member] == "colour_scheme"

      assert {:error, [definition: {_message, opts}]} =
               Params.definition(whole(%{colour_scheme: "dark"}))

      assert opts[:member] == "colour_scheme"

      assert {:error, [definition: {_message, opts}]} = Params.definition(%{1 => "one"})
      assert opts[:member] == "1"
    end
  end

  describe "the required members" do
    test "every one of them is named when it is missing" do
      assert {:error, errors} = Params.definition(%{})

      assert Keyword.keys(errors) == [:slug, :kind, :assurance, :signature_required]
      assert Enum.all?(errors, fn {_field, {message, _opts}} -> message == "is required" end)
    end

    test "a slug that is not a string says so, rather than being read as one" do
      assert {:error, [slug: {"must be a non-empty string", []}]} =
               Params.definition(whole(%{"slug" => ""}))

      assert {:error, [slug: {"must be a non-empty string", []}]} =
               Params.definition(whole(%{"slug" => 42}))
    end

    test "an enumeration is matched against the library's list, never converted" do
      assert {:ok, attributes} = Params.definition(whole(%{"assurance" => "sealed"}))
      assert attributes[:assurance] == :sealed

      assert {:error, [assurance: {message, opts}]} =
               Params.definition(whole(%{"assurance" => "gilt_edged"}))

      assert message == "must be one of %{options}"
      assert opts[:options] == EhSurveys.Assurance.levels()

      assert {:error, [assurance: _reason]} = Params.definition(whole(%{"assurance" => 3}))

      assert {:error, [assurance: _reason]} =
               Params.definition(whole(%{"assurance" => :sealed_ish}))
    end

    test "a classification this release has no code for is refused, not created" do
      assert {:error, [kind: {message, opts}]} =
               Params.definition(whole(%{"kind" => "a_kind_nothing_ever_named"}))

      assert message =~ "does not know"
      assert opts[:kind] == "a_kind_nothing_ever_named"

      assert {:error, [kind: {"must be a classification name", []}]} =
               Params.definition(whole(%{"kind" => 7}))
    end
  end

  describe "the optional members" do
    test "a version is a positive integer or absent" do
      assert {:ok, attributes} = Params.definition(whole(%{"version" => 3}))
      assert attributes[:version] == 3

      assert {:error, [version: _reason]} = Params.definition(whole(%{"version" => 0}))
      assert {:error, [version: _reason]} = Params.definition(whole(%{"version" => "3"}))
    end

    test "validity and retention arrive as a number, and null means indefinitely" do
      assert {:ok, attributes} =
               Params.definition(whole(%{"validity" => 30, "retention" => 7}))

      assert attributes[:validity] == {:days, 30}
      assert attributes[:retention] == {:statutory, 7}

      assert {:ok, attributes} =
               Params.definition(whole(%{"validity" => nil, "retention" => nil}))

      assert attributes[:validity] == nil
      assert attributes[:retention] == nil

      # An Elixir caller's tuple is read as itself.
      assert {:ok, attributes} = Params.definition(whole(%{validity: {:days, 30}}))
      assert attributes[:validity] == {:days, 30}

      assert {:error, [validity: _reason]} = Params.definition(whole(%{"validity" => -1}))
      assert {:error, [retention: _reason]} = Params.definition(whole(%{"retention" => "seven"}))
      assert {:error, [validity: _reason]} = Params.definition(whole(%{validity: {:weeks, 4}}))
    end

    test "an entry is the key of a question" do
      assert {:ok, attributes} = Params.definition(whole(%{"entry" => "agree"}))
      assert attributes[:entry] == "agree"

      assert {:error, [entry: _reason]} = Params.definition(whole(%{"entry" => 1}))
      assert {:error, [entry: _reason]} = Params.definition(whole(%{"entry" => ""}))
    end
  end

  describe "questions" do
    test "are built through the loader, configuration and all" do
      assert {:ok, attributes} =
               Params.definition(
                 whole(%{
                   "questions" => [
                     %{
                       "key" => "age",
                       "label" => "Your age",
                       "hint" => "In years",
                       "gate" => "required",
                       "type" => "number",
                       "config" => %{"min" => 0, "max" => 120}
                     }
                   ]
                 })
               )

      assert [%Question{} = question] = attributes[:questions]
      assert question.key == "age"
      assert question.hint == "In years"
      assert question.gate == :required
      assert question.type == %FieldType.Number{min: 0, max: 120}
    end

    test "a Question struct passes through untouched" do
      {:ok, question} =
        Question.new(%{key: "agree", label: "?", gate: :optional, type: %FieldType.Boolean{}})

      assert {:ok, attributes} = Params.definition(whole(%{"questions" => [question]}))
      assert attributes[:questions] == [question]
    end

    test "a field-type struct is accepted where a name would be" do
      assert {:ok, attributes} =
               Params.definition(
                 whole(%{
                   "questions" => [
                     %{
                       "key" => "agree",
                       "label" => "?",
                       "gate" => "optional",
                       "type" => %FieldType.Boolean{}
                     }
                   ]
                 })
               )

      assert [%Question{type: %FieldType.Boolean{}}] = attributes[:questions]
    end

    test "a host type is read when its loader is passed and refused when it is not" do
      attrs =
        whole(%{
          "questions" => [
            %{
              "key" => "clinic",
              "label" => "Which site?",
              "gate" => "optional",
              "type" => "conformance_choice",
              "config" => %{
                "options" => [%{"value" => "north", "label" => "North"}],
                "allow_other" => false
              }
            }
          ]
        })

      assert {:ok, _attributes} = Params.definition(attrs, loaders: Fixtures.loaders())
      assert {:error, [type: {"unknown field type %{type}", _opts}]} = Params.definition(attrs)
    end

    test "every problem in every question is reported at once" do
      assert {:error, errors} =
               Params.definition(
                 whole(%{
                   "questions" => [
                     %{"label" => "no key", "gate" => "optional", "type" => "boolean"},
                     %{"key" => "b", "gate" => "shouted", "type" => "boolean"},
                     %{"key" => "c", "label" => "C", "gate" => "optional"}
                   ]
                 })
               )

      assert Keyword.keys(errors) == [:key, :label, :gate, :type]
    end

    test "what is not a question at all says so" do
      assert {:error, [questions: {"must be a list", []}]} =
               Params.definition(whole(%{"questions" => %{"a" => 1}}))

      assert {:error, [questions: {"must each be a map of attributes", []}]} =
               Params.definition(whole(%{"questions" => ["agree"]}))

      assert {:error, [questions: {message, opts}]} =
               Params.question(%{"key" => "a", "label" => "A", "gate" => "optional", "why" => 1})

      assert message == "does not have the member %{member}"
      assert opts[:member] == "why"
    end

    test "a hint is a string or absent, and a type is a name" do
      base = %{"key" => "a", "label" => "A", "gate" => "optional", "type" => "boolean"}

      assert {:ok, %Question{hint: nil}} = Params.question(Map.put(base, "hint", nil))
      assert {:error, [hint: _reason]} = Params.question(Map.put(base, "hint", 7))

      assert {:error, [type: {"must be a field type name", []}]} =
               Params.question(Map.put(base, "type", 7))

      # An absent configuration is a type with no configuration; one that is
      # present and is not a map is a refusal, because reading it as none would
      # publish a definition whose bounds were silently dropped.
      assert {:ok, %Question{}} = Params.question(Map.delete(base, "config"))

      for given <- ["min 0", ["min", 0], 7, ~D[2026-01-01]] do
        assert {:error, [config: {message, []}]} =
                 Params.question(Map.put(base, "config", given))

        assert message =~ "must be a map of the type's own settings"
      end

      # And it reaches the type's own reader, so a bound that is not one is
      # still the type's error rather than this reader's.
      assert {:error, [type: _reason]} =
               Params.question(%{
                 "key" => "age",
                 "label" => "Age",
                 "gate" => "optional",
                 "type" => "number",
                 "config" => %{"max" => "many"}
               })
    end
  end

  describe "sections" do
    test "read as an ordered list, and a question names one by its ordinal" do
      assert {:ok, attributes} =
               Params.definition(
                 whole(%{
                   "sections" => [
                     %{"title" => "About you", "description" => "Both at once."},
                     %{"title" => "The visit"}
                   ],
                   "entry" => "name",
                   "questions" => [
                     %{
                       "key" => "name",
                       "label" => "Your name",
                       "gate" => "optional",
                       "type" => "text",
                       "section" => 0
                     },
                     %{
                       "key" => "seen",
                       "label" => "Seen on",
                       "gate" => "optional",
                       "type" => "date"
                     }
                   ],
                   "edges" => %{
                     "name" => [%{"target" => %{"node" => "seen"}}],
                     "seen" => [%{"target" => %{"terminal" => "done"}}]
                   }
                 })
               )

      assert [%Section{title: "About you", description: "Both at once."}, %Section{} = visit] =
               attributes[:sections]

      assert visit.description == nil

      assert Enum.map(attributes[:questions], & &1.section) == [0, nil]
    end

    test "an explicit null section is a question in none" do
      assert {:ok, question} =
               Params.question(%{
                 "key" => "name",
                 "label" => "Your name",
                 "gate" => "optional",
                 "type" => "text",
                 "section" => nil
               })

      assert question.section == nil
    end

    test "a section that is not an ordinal is refused" do
      for given <- ["0", -1, %{}] do
        assert {:error, [section: {message, []}]} =
                 Params.question(%{
                   "key" => "name",
                   "label" => "Your name",
                   "gate" => "optional",
                   "type" => "text",
                   "section" => given
                 })

        assert message =~ "ordinal"
      end
    end

    test "a section with no title is refused, and so is a member nobody knows" do
      assert {:error, [title: {message, []}]} =
               Params.definition(whole(%{"sections" => [%{"description" => "No title."}]}))

      assert message =~ "is required"

      assert {:error, [sections: {unknown, opts}]} =
               Params.definition(
                 whole(%{"sections" => [%{"title" => "About you", "heading" => "About you"}]})
               )

      assert unknown =~ "does not have the member"
      assert opts[:member] == "heading"
    end

    test "sections that are not a list, and entries that are not maps, are refused" do
      assert {:error, [sections: {message, []}]} =
               Params.definition(whole(%{"sections" => %{"0" => %{"title" => "About you"}}}))

      assert message =~ "ordered list"

      assert {:error, [sections: {entry, []}]} =
               Params.definition(whole(%{"sections" => ["About you"]}))

      assert entry =~ "map of attributes"
    end

    test "a section struct passes through, the way a question struct does" do
      assert {:ok, attributes} =
               Params.definition(whole(%{"sections" => [%Section{title: "About you"}]}))

      assert attributes[:sections] == [%Section{title: "About you"}]
    end
  end

  describe "edges" do
    test "targets arrive as exactly one of node or terminal" do
      assert {:ok, attributes} =
               Params.definition(
                 whole(%{
                   "edges" => %{
                     "a" => [
                       %{"guard" => ["eq", "a", true], "target" => %{"node" => "b"}},
                       %{"target" => %{"terminal" => "done"}}
                     ]
                   }
                 })
               )

      assert attributes[:edges] == %{
               "a" => [
                 %{target: {:node, "b"}, guard: ["eq", "a", true]},
                 %{target: {:terminal, "done"}}
               ]
             }
    end

    test "an Elixir caller's tuple target is read as itself" do
      assert {:ok, attributes} =
               Params.definition(whole(%{edges: %{"a" => [%{target: {:terminal, "done"}}]}}))

      assert attributes[:edges] == %{"a" => [%{target: {:terminal, "done"}}]}
    end

    test "an explicit null guard is the unguarded edge, not a guard of null" do
      assert {:ok, attributes} =
               Params.definition(
                 whole(%{
                   "edges" => %{"a" => [%{"guard" => nil, "target" => %{"terminal" => "done"}}]}
                 })
               )

      assert attributes[:edges] == %{"a" => [%{target: {:terminal, "done"}}]}
    end

    test "a target that is neither, or both, is refused and names the edge" do
      for target <- [
            %{},
            %{"node" => "b", "terminal" => "done"},
            %{"node" => ""},
            %{"node" => 1},
            "b"
          ] do
        assert {:error, [{"a", {message, opts}}]} =
                 Params.definition(whole(%{"edges" => %{"a" => [%{"target" => target}]}}))

        assert message =~ "needs a target of"
        assert opts[:edge] == 0
      end

      assert {:error, [{"a", {message, _opts}}]} =
               Params.definition(whole(%{"edges" => %{"a" => [%{"guard" => nil}]}}))

      assert message =~ "needs a target of"
    end

    test "an edge attribute the library does not know is refused" do
      assert {:error, [{"a", {message, opts}}]} =
               Params.definition(
                 whole(%{
                   "edges" => %{
                     "a" => [%{"target" => %{"terminal" => "done"}, "weight" => 3}]
                   }
                 })
               )

      assert message =~ "unsupported attribute"
      assert opts[:attribute] == "weight"
      assert opts[:edge] == 0
    end

    test "an edge list that is not a list, and a key that is not a key" do
      assert {:error, [edges: {"must map question keys to ordered edge lists", []}]} =
               Params.definition(whole(%{"edges" => [1, 2]}))

      assert {:error, [{"a", {"must carry an ordered list of edges", []}}]} =
               Params.definition(whole(%{"edges" => %{"a" => %{"target" => "b"}}}))

      assert {:error, [edges: {message, opts}]} =
               Params.definition(whole(%{"edges" => %{1 => []}}))

      assert message =~ "and a key is a question key"
      assert opts[:given] == "1"

      assert {:error, [{"a", {message, _opts}}]} =
               Params.definition(whole(%{"edges" => %{"a" => ["straight to done"]}}))

      assert message =~ "is not a map of edge attributes"
    end
  end

  describe "an edit reads the same members with nothing required" do
    test "one member is one member" do
      assert Params.changes(%{"assurance" => "sealed"}) == {:ok, [assurance: :sealed]}
      assert Params.changes(%{}) == {:ok, []}
      assert Params.changes([]) == {:ok, []}
    end

    test "a member that is present is validated exactly as a creation validates it" do
      assert {:error, [assurance: _reason]} = Params.changes(%{"assurance" => "gilt_edged"})
      assert {:error, [kind: _reason]} = Params.changes(%{"kind" => 7})
      assert {:error, [slug: _reason]} = Params.changes(%{"slug" => 7})

      assert {:error, [signature_required: _reason]} =
               Params.changes(%{"signature_required" => "x"})

      assert {:error, [subject_required: _reason]} =
               Params.changes(%{"subject_required" => "sometimes"})
    end

    test "subject_required is optional where signature_required is not" do
      # `signature_required` is one of the four a creating caller must answer.
      # `subject_required` is not, because `:either` is a defensible default
      # and an absent member is an answer rather than an omission.
      assert {:ok, attributes} = Params.definition(whole())
      refute Keyword.has_key?(attributes, :subject_required)

      assert {:ok, attributes} =
               Params.definition(whole(%{"subject_required" => "forbidden"}))

      assert attributes[:subject_required] == :forbidden
    end

    test "a null subject_required says :either, as the nullable column does" do
      assert {:ok, attributes} = Params.definition(whole(%{"subject_required" => nil}))
      assert attributes[:subject_required] == :either
    end

    test "a misspelt subject_required is refused rather than silently dropped" do
      assert {:error, errors} = Params.definition(whole(%{"subject_requried" => "required"}))
      assert [{:definition, {message, _options}}] = errors
      assert message =~ "does not have the member"
    end

    test "something that is not attributes is still not attributes" do
      assert Params.changes("nothing") ==
               {:error, [definition: {"must be a map of attributes", []}]}

      assert Params.changes([1, 2]) == {:error, [definition: {"must be a map of attributes", []}]}
    end
  end
end
