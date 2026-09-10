defmodule EhSurveys.FlowTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.FieldType
  alias EhSurveys.Flow
  alias EhSurveys.Flow.Error
  alias EhSurveys.Question
  alias EhSurveys.Submission

  doctest Flow

  defp graph!(attrs) do
    {:ok, graph} = Flow.compile(attrs)
    graph
  end

  defp screener(overrides \\ %{}) do
    nodes = %{
      "is_adult" => %{
        type: "boolean",
        edges: [
          %{guard: ["eq", "is_adult", false], target: {:node, "guardian"}},
          %{target: {:node, "consent"}}
        ]
      },
      "guardian" => %{type: "text", edges: [%{target: {:node, "consent"}}]},
      "consent" => %{type: "consent", edges: [%{target: {:terminal, "done"}}]}
    }

    graph!(%{entry: "is_adult", nodes: Map.merge(nodes, overrides)})
  end

  defp traverse!(graph, answers, outcomes \\ %{}) do
    {:ok, traversal} = Flow.traverse(graph, answers, outcomes)
    traversal
  end

  defp keys(traversal), do: Enum.map(traversal.path, & &1.question)

  # a -> [b -> c -> d] -> e. `sections: false` is the same graph with the page
  # taken out of it, which is what the path comparison needs.
  defp paged(opts \\ []) do
    section = if Keyword.get(opts, :sections, true), do: 0, else: nil

    graph!(%{
      entry: "a",
      nodes: %{
        "a" => %{type: "text", edges: [%{target: {:node, "b"}}]},
        "b" => %{type: "text", section: section, edges: [%{target: {:node, "c"}}]},
        "c" => %{type: "text", section: section, edges: [%{target: {:node, "d"}}]},
        "d" => %{type: "text", section: section, edges: [%{target: {:node, "e"}}]},
        "e" => %{type: "text", edges: [%{target: {:terminal, "done"}}]}
      }
    })
  end

  describe "the path" do
    test "holds the nodes presented, in the order they were presented" do
      traversal =
        traverse!(screener(), %{"is_adult" => false, "guardian" => "A", "consent" => true})

      assert keys(traversal) == ["is_adult", "guardian", "consent"]
      assert Enum.map(traversal.path, & &1.edge) == [0, 0, 0]
      assert traversal.terminal == "done"
    end

    test "has no entry at all for a node never reached, per §6.3.2" do
      traversal = traverse!(screener(), %{"is_adult" => true, "consent" => true})

      assert keys(traversal) == ["is_adult", "consent"]
      refute Enum.any?(traversal.path, &(&1.question == "guardian"))
    end

    test "distinguishes absent from skipped, which is what §6.3.3 is for" do
      absent = traverse!(screener(), %{"is_adult" => true, "consent" => true})
      skipped = traverse!(screener(), %{"is_adult" => false, "consent" => true})

      refute "guardian" in keys(absent)
      assert "guardian" in keys(skipped)
      assert Enum.find(skipped.path, &(&1.question == "guardian")).outcome == :skipped
    end

    test "records the edge ordinal, which is how one terminal is told from another" do
      graph =
        graph!(%{
          entry: "a",
          nodes: %{
            "a" => %{
              edges: [
                %{guard: ["eq", "a", true], target: {:terminal, "kept"}},
                %{target: {:terminal, "declined"}}
              ]
            }
          }
        })

      assert [%{edge: 0}] = traverse!(graph, %{"a" => true}).path
      assert traverse!(graph, %{"a" => true}).terminal == "kept"
      assert [%{edge: 1}] = traverse!(graph, %{"a" => false}).path
      assert traverse!(graph, %{"a" => false}).terminal == "declined"
    end
  end

  describe "the outcome recorded at a node" do
    test "is the one given, then answered, then presented for a statement, then skipped" do
      graph =
        screener(%{"guardian" => %{type: "statement", edges: [%{target: {:node, "consent"}}]}})

      given = traverse!(graph, %{"is_adult" => false, "consent" => true}, %{"is_adult" => :refused})
      assert Enum.find(given.path, &(&1.question == "is_adult")).outcome == :refused

      statement = traverse!(graph, %{"is_adult" => false, "consent" => true})
      assert Enum.find(statement.path, &(&1.question == "guardian")).outcome == :presented

      assert Enum.find(statement.path, &(&1.question == "consent")).outcome == :answered

      skipped = traverse!(screener(), %{"is_adult" => false})
      assert Enum.find(skipped.path, &(&1.question == "guardian")).outcome == :skipped
    end

    test "refuses skipped or refused on a blocking node, per §6.2.3" do
      graph =
        screener(%{
          "consent" => %{type: "consent", gate: :blocking, edges: [%{target: {:terminal, "done"}}]}
        })

      for outcome <- [:skipped, :refused] do
        assert {:error, [{:outcomes, {message, opts}}]} =
                 Flow.traverse(graph, %{"is_adult" => true}, %{"consent" => outcome})

        assert message =~ "does not permit the outcome"
        assert opts[:node] == "consent"
        assert opts[:gate] == :blocking
      end

      assert {:ok, _traversal} =
               Flow.traverse(graph, %{"is_adult" => true, "consent" => true}, %{})
    end

    test "refuses any outcome but presented on a statement, per §6.2.2" do
      graph =
        screener(%{"guardian" => %{type: "statement", edges: [%{target: {:node, "consent"}}]}})

      assert {:error, [{:outcomes, {message, _opts}}]} =
               Flow.traverse(graph, %{"is_adult" => false, "guardian" => "signed"}, %{})

      assert message =~ "can only be presented"

      assert {:error, [{:outcomes, _error}]} =
               Flow.traverse(graph, %{"is_adult" => false}, %{"guardian" => :refused})
    end

    test "refuses presented on anything that is not a statement" do
      assert {:error, [{:outcomes, {message, _opts}}]} =
               Flow.traverse(screener(), %{"is_adult" => true}, %{"is_adult" => :presented})

      assert message =~ "only a statement is presented"
    end

    test "leaves an untyped node alone, because nothing declared what it is" do
      graph =
        graph!(%{entry: "a", nodes: %{"a" => %{edges: [%{target: {:terminal, "done"}}]}}})

      assert {:ok, traversal} = Flow.traverse(graph, %{}, %{"a" => :presented})
      assert [%{outcome: :presented}] = traversal.path
    end
  end

  describe "the answers a guard sees" do
    test "are the answers as recorded, not the answers the draft retained" do
      # §6.4.1 permits a draft to keep this value; §2.2 says the question is
      # unanswered all the same, because it was skipped. A guard that read the
      # draft would route this fill down the branch nobody took.
      graph =
        graph!(%{
          entry: "a",
          nodes: %{
            "a" => %{
              edges: [
                %{guard: ["eq", "a", true], target: {:node, "b"}},
                %{target: {:terminal, "bypassed"}}
              ]
            },
            "b" => %{edges: [%{target: {:terminal, "done"}}]}
          }
        })

      retained = traverse!(graph, %{"a" => true}, %{"a" => :skipped})

      assert retained.terminal == "bypassed"
      assert retained.answers == %{}
      assert traverse!(graph, %{"a" => true}, %{}).terminal == "done"
    end

    test "do not invent one for a node recorded as answered with nothing to record" do
      # A host may record `:answered` for a node whose value it holds
      # elsewhere — a signature's geometry is in `ink`, not in `answers`. The
      # outcome stands and the answer set stays as it was.
      graph =
        graph!(%{
          entry: "a",
          nodes: %{
            "a" => %{
              type: "signature",
              edges: [
                %{guard: ["answered", "a"], target: {:terminal, "with"}},
                %{target: {:terminal, "without"}}
              ]
            }
          }
        })

      traversal = traverse!(graph, %{}, %{"a" => :answered})

      assert [%{outcome: :answered}] = traversal.path
      assert traversal.answers == %{}
      assert traversal.terminal == "without"
    end

    test "include the node's own answer while its own edges are evaluated (§6.1.2)" do
      graph =
        graph!(%{
          entry: "a",
          nodes: %{
            "a" => %{
              edges: [
                %{guard: ["answered", "a"], target: {:terminal, "answered"}},
                %{target: {:terminal, "not"}}
              ]
            }
          }
        })

      assert traverse!(graph, %{"a" => 1}).terminal == "answered"
      assert traverse!(graph, %{}).terminal == "not"
    end
  end

  describe "pruning at completion, per §6.4.2" do
    test "drops an answer on a branch the fill did not take" do
      traversal =
        traverse!(screener(), %{"is_adult" => true, "guardian" => "stale", "consent" => true})

      assert traversal.answers == %{"is_adult" => true, "consent" => true}
    end

    test "drops an answer to a node that was presented and not answered" do
      traversal =
        traverse!(screener(), %{"is_adult" => false, "guardian" => "kept"}, %{
          "guardian" => :refused
        })

      assert traversal.answers == %{"is_adult" => false}
    end

    test "drops a value for a type that solicits none, which canon-v1 §6.4.2 forbids" do
      graph =
        screener(%{"guardian" => %{type: "signature", edges: [%{target: {:node, "consent"}}]}})

      traversal = traverse!(graph, %{"is_adult" => false, "guardian" => "strokes"})

      assert traversal.answers == %{"is_adult" => false}
    end

    test "keeps an untyped node's answer, because nothing said it solicits nothing" do
      graph = graph!(%{entry: "a", nodes: %{"a" => %{edges: [%{target: {:terminal, "done"}}]}}})

      assert traverse!(graph, %{"a" => 1}).answers == %{"a" => 1}
    end
  end

  describe "what traverse/3 refuses" do
    test "an answer or an outcome for something that is not a node" do
      assert {:error, errors} =
               Flow.traverse(screener(), %{"nowhere" => 1}, %{"elsewhere" => :skipped})

      # Each error is keyed by the field it came from, so a host renders it
      # beside the input that caused it.
      assert [{:answers, _answer_error}, {:outcomes, _outcome_error}] = errors
    end

    test "an outcome outside the four" do
      assert {:error, [{:outcomes, {"%{outcome} is not an outcome of %{key}", opts}}]} =
               Flow.traverse(screener(), %{}, %{"is_adult" => :abandoned})

      assert opts[:outcome] == :abandoned
    end
  end

  describe "§5.3.4 through the public function" do
    test "raises, and the documentation says so" do
      # Only reachable through an untyped node: a declared type makes this
      # guard a compile error instead, which is the whole point of §4.3.1.
      graph =
        graph!(%{
          entry: "a",
          nodes: %{
            "a" => %{
              edges: [
                %{guard: ["gte", "a", 8], target: {:terminal, "urgent"}},
                %{target: {:terminal, "done"}}
              ]
            }
          }
        })

      assert_raise Error, ~r/flow-v1 §5.3.4/, fn ->
        Flow.traverse(graph, %{"a" => "eight"}, %{})
      end
    end
  end

  describe "the seam with the record" do
    test "a traversal's path completes a draft with no conversion in between" do
      # `EhSurveys.Submission.step/0` is a map of the three members a step has,
      # and a `EhSurveys.Flow.Step` is one. Asserting it here is what keeps the
      # two milestones joined: a path that had to be reshaped on the way into
      # the record is a path two pieces of code disagree about.
      {:ok, definition} =
        EhSurveys.TestDefinition.new(
          slug: "intake",
          kind: :consent,
          assurance: :sealed,
          signature_required: :none
        )

      {:ok, allergy} =
        Question.new(%{
          key: "allergy",
          label: "Any drug allergies?",
          gate: :required,
          type: %FieldType.Boolean{}
        })

      {:ok, details} =
        Question.new(%{
          key: "allergy_details",
          label: "Which ones?",
          gate: :optional,
          type: %FieldType.Text{}
        })

      definition = %{
        definition
        | questions: [allergy, details],
          entry: "allergy",
          edges: %{
            "allergy" => [
              %{guard: ["eq", "allergy", true], target: {:node, "allergy_details"}},
              %{target: {:terminal, "done"}}
            ],
            "allergy_details" => [%{target: {:terminal, "done"}}]
          }
      }

      {:ok, published, _warnings} = Definition.publish(definition)
      graph = EhSurveys.Flow.Analysis.run(published).graph

      {:ok, draft} =
        Draft.new(%{definition: published, questions: [allergy, details], ttl: {:hours, 2}})

      {:ok, draft} = Draft.put_answer(draft, "allergy", true)
      {:ok, draft} = Draft.put_answer(draft, "allergy_details", "penicillin")

      traversal = traverse!(graph, draft.answers)

      assert {:ok, submission} =
               Submission.complete(draft,
                 definition: published,
                 path: traversal.path,
                 channel: "kiosk",
                 identity_method: "session",
                 flow_version: "flow-v1",
                 submitted_at: ~U[2026-09-07 11:02:04.318Z]
               )

      assert Submission.verify(submission) == :ok
      assert Submission.answers(submission) == traversal.answers
    end
  end

  describe "the page advance/3 reports" do
    test "is one key for a node in no section, and empty at a terminal" do
      graph = screener()

      {:ok, position} = Flow.advance(graph, %{}, %{})
      assert Flow.Position.page(position) == ["is_adult"]
      assert Flow.Position.section(position) == nil
      assert Flow.Position.question(position) == "is_adult"

      {:ok, position} = Flow.advance(graph, %{"is_adult" => true, "consent" => true}, %{})
      assert Flow.Position.page(position) == []
      assert Flow.Position.section(position) == nil
      assert Flow.Position.question(position) == nil
    end

    test "is the whole run of a section, from the entry onward" do
      {:ok, position} = Flow.advance(paged(), %{}, %{})

      assert position.next == {:question, "a"}
      assert position.page == ["a"]

      {:ok, position} = Flow.advance(paged(), %{"a" => "x"}, %{})

      assert position.next == {:question, "b"}
      assert position.page == ["b", "c", "d"]
      assert position.section == 0
    end

    test "keeps the members already behind it, so the page does not shrink as it is filled" do
      answers = %{"a" => "x", "b" => "y"}

      {:ok, position} = Flow.advance(paged(), answers, %{})

      assert position.next == {:question, "c"}
      assert Enum.map(position.steps, & &1.question) == ["a", "b"]
      assert position.page == ["b", "c", "d"]

      {:ok, position} = Flow.advance(paged(), Map.put(answers, "c", "z"), %{})

      assert position.next == {:question, "d"}
      assert position.page == ["b", "c", "d"]
    end

    test "is the rest of the page when a question of it is answered out of order" do
      {:ok, position} = Flow.advance(paged(), %{"a" => "x", "c" => "z"}, %{})

      assert position.next == {:question, "b"}
      assert position.page == ["b", "c", "d"]
    end

    test "moves on once every question of the page carries an outcome" do
      {:ok, position} =
        Flow.advance(paged(), %{"a" => "x", "b" => "y", "c" => "z", "d" => "w"}, %{})

      assert position.next == {:question, "e"}
      assert position.page == ["e"]
      assert position.section == nil
    end

    test "is not affected by a route that enters the section in the middle" do
      graph =
        graph!(%{
          entry: "a",
          nodes: %{
            "a" => %{
              type: "boolean",
              edges: [
                %{guard: ["eq", "a", false], target: {:node, "c"}},
                %{target: {:node, "b"}}
              ]
            },
            "b" => %{section: 0, type: "text", edges: [%{target: {:node, "c"}}]},
            "c" => %{section: 0, type: "text", edges: [%{target: {:node, "d"}}]},
            "d" => %{section: 0, type: "text", edges: [%{target: {:terminal, "done"}}]}
          }
        })

      {:ok, whole} = Flow.advance(graph, %{"a" => true}, %{})
      assert whole.page == ["b", "c", "d"]

      {:ok, part} = Flow.advance(graph, %{"a" => false}, %{})
      assert part.page == ["c", "d"]
    end

    test "leaves the path exactly as a fill with no sections produces it" do
      answers = %{"a" => "x", "b" => "y", "c" => "z", "d" => "w", "e" => "v"}

      paged = traverse!(paged(), answers)
      plain = traverse!(paged(sections: false), answers)

      assert keys(paged) == ["a", "b", "c", "d", "e"]
      assert keys(paged) == keys(plain)
      assert paged.answers == plain.answers
      assert paged.terminal == plain.terminal
    end
  end

  test "answered requires a value for a value-bearing node, including blocking nodes" do
    for gate <- [:optional, :blocking] do
      graph =
        graph!(%{
          entry: "a",
          nodes: %{"a" => %{type: "boolean", gate: gate, edges: [%{target: {:terminal, "done"}}]}}
        })

      assert {:error, [answers: _]} = Flow.traverse(graph, %{}, %{"a" => :answered})
    end
  end
end
