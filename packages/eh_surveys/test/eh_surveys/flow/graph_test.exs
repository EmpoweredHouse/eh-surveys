defmodule EhSurveys.Flow.GraphTest do
  use ExUnit.Case, async: true

  alias EhSurveys.FieldType
  alias EhSurveys.Flow.Graph
  alias EhSurveys.Question

  doctest Graph

  defp linear do
    %{
      entry: "a",
      nodes: %{
        "a" => %{edges: [%{target: {:node, "b"}}]},
        "b" => %{edges: [%{target: {:terminal, "done"}}]}
      }
    }
  end

  defp compile(attrs), do: Graph.compile(attrs)

  defp errors(attrs) do
    assert {:error, errors} = compile(attrs)
    errors
  end

  defp messages(attrs),
    do: attrs |> errors() |> Enum.map(fn {_field, {message, _opts}} -> message end)

  test "unsupported graph attributes are rejected instead of silently dropping requested behavior" do
    for key <- [:shuffle_groups, :permutations, "shuffle_groups", :unknown],
        value <- [%{"group" => ["a", "b"]}, %{}, [], nil, false, 42] do
      assert {:error, [graph: {"unsupported graph attribute %{attribute}", [attribute: ^key]}]} =
               compile(Map.put(linear(), key, value))
    end
  end

  describe "a graph that compiles" do
    test "keeps the edges in the order they were given, with their ordinals" do
      attrs =
        put_in(linear().nodes["a"], %{
          edges: [
            %{guard: ["eq", "a", true], target: {:node, "b"}},
            %{target: {:terminal, "bypassed"}}
          ]
        })

      assert {:ok, graph} = compile(attrs)
      assert Enum.map(graph.nodes["a"].edges, & &1.ordinal) == [0, 1]
      assert [%{guard: {:cmp, :eq, "a", true}}, %{guard: nil}] = graph.nodes["a"].edges
    end

    test "permits convergence, which §3.4.2 says is not a cycle" do
      assert {:ok, _graph} =
               compile(%{
                 entry: "a",
                 nodes: %{
                   "a" => %{
                     edges: [
                       %{guard: ["eq", "a", true], target: {:node, "b"}},
                       %{target: {:node, "c"}}
                     ]
                   },
                   "b" => %{edges: [%{target: {:node, "d"}}]},
                   "c" => %{edges: [%{target: {:node, "d"}}]},
                   "d" => %{edges: [%{target: {:terminal, "done"}}]}
                 }
               })
    end

    test "permits a guard on a node reached only on some routes, per the §4.2.2 reading" do
      # `b` is answered on one branch and not on the other. §9.1 rejects a
      # forward reference because it can only ever be unknown; this one is
      # determinable on the route that passes through it, so it compiles and
      # falls through to the default on the route that does not.
      assert {:ok, _graph} =
               compile(%{
                 entry: "a",
                 nodes: %{
                   "a" => %{
                     edges: [
                       %{guard: ["eq", "a", true], target: {:node, "b"}},
                       %{target: {:node, "c"}}
                     ]
                   },
                   "b" => %{edges: [%{target: {:node, "c"}}]},
                   "c" => %{
                     edges: [
                       %{guard: ["eq", "b", 1], target: {:terminal, "one"}},
                       %{target: {:terminal, "done"}}
                     ]
                   }
                 }
               })
    end
  end

  describe "§9.1, the checks that make a definition unpublishable" do
    test "a cycle" do
      attrs = put_in(linear().nodes["b"], %{edges: [%{target: {:node, "a"}}]})
      assert ["%{node} is reachable from itself"] = messages(attrs)
    end

    test "a node that is its own target" do
      attrs = put_in(linear().nodes["b"], %{edges: [%{target: {:node, "b"}}]})
      assert ["%{node} is reachable from itself"] = messages(attrs)
    end

    test "a node not reachable from the entry" do
      attrs = put_in(linear().nodes["orphan"], %{edges: [%{target: {:terminal, "done"}}]})
      assert [{:nodes, {"%{node} is not reachable from the entry", opts}}] = errors(attrs)
      assert opts[:node] == "orphan"
    end

    test "a last edge that carries a guard" do
      attrs =
        put_in(linear().nodes["a"], %{
          edges: [%{guard: ["eq", "a", true], target: {:terminal, "done"}}]
        })

      assert [{:edges, {message, opts}}] = errors(attrs)
      assert message =~ "not total"
      assert {opts[:node], opts[:edge]} == {"a", 0}
    end

    test "a node with no outgoing edges" do
      attrs = put_in(linear().nodes["b"], %{edges: []})
      assert ["%{node} has no outgoing edges, so it is not total"] = messages(attrs)
    end

    test "a target that names no node" do
      attrs = put_in(linear().nodes["a"], %{edges: [%{target: {:node, "nowhere"}}]})

      assert [{:target, {"edge %{edge} of %{node} targets %{to}, which is not a node", _o}}] =
               errors(attrs)
    end

    test "a guard referencing a key that is not a node" do
      attrs =
        put_in(linear().nodes["a"], %{
          edges: [
            %{guard: ["eq", "nowhere", 1], target: {:node, "b"}},
            %{target: {:terminal, "done"}}
          ]
        })

      assert [{:guard, {"%{ref} is not a node", opts}}] = errors(attrs)
      assert opts[:ref] == "nowhere"
      assert opts[:node] == "a"
    end

    test "a forward reference, which can only ever be unknown" do
      attrs =
        put_in(linear().nodes["a"], %{
          edges: [
            %{guard: ["eq", "b", 1], target: {:node, "b"}},
            %{target: {:terminal, "done"}}
          ]
        })

      assert [{:guard, {message, opts}}] = errors(attrs)
      assert message =~ "can only be unknown"
      assert opts[:ref] == "b"
    end

    test "a guard whose literal is incompatible with the question type" do
      attrs =
        put_in(linear().nodes["a"], %{
          type: "boolean",
          edges: [
            %{guard: ["gte", "a", 8], target: {:node, "b"}},
            %{target: {:terminal, "done"}}
          ]
        })

      assert [{:guard, {"%{op} is not defined for %{ref}, which is a %{type}", _o}}] =
               errors(attrs)
    end

    test "an empty membership list, reported with the edge it is on" do
      attrs =
        put_in(linear().nodes["a"], %{
          edges: [
            %{guard: ["in", "a", []], target: {:node, "b"}},
            %{target: {:terminal, "done"}}
          ]
        })

      assert [{:guard, {"a membership list must be non-empty", opts}}] = errors(attrs)
      assert {opts[:node], opts[:edge]} == {"a", 0}
    end

    test "an operator outside the grammar" do
      attrs =
        put_in(linear().nodes["a"], %{
          edges: [
            %{guard: ["gt", ["add", "a", 1], 5], target: {:node, "b"}},
            %{target: {:terminal, "done"}}
          ]
        })

      assert [{:guard, {"a reference is a question key, not %{ref}", _o}}] = errors(attrs)
    end
  end

  describe "the shape a caller hands in" do
    test "an entry that is not a key" do
      assert [{:entry, {message, _opts}}] = errors(%{linear() | entry: "Not A Key"})
      assert message =~ "entry must be a key"
    end

    test "an entry that is a key but not a node" do
      assert [{:entry, {"the entry %{entry} is not a node", _o}}] =
               errors(%{linear() | entry: "elsewhere"})
    end

    test "no nodes at all" do
      assert [{:nodes, {"a graph has at least one node", []}}] = errors(%{entry: "a", nodes: %{}})
      assert [{:nodes, _error}] = errors(%{entry: "a", nodes: nil})
    end

    test "a node key that is not a key" do
      attrs = put_in(linear().nodes["Bad Key"], %{edges: [%{target: {:terminal, "done"}}]})
      assert Enum.any?(messages(attrs), &(&1 =~ "is not a key matching"))
    end

    test "a type, options or gate of the wrong shape, each named separately" do
      attrs = put_in(linear().nodes["a"], %{edges: [%{target: {:node, "b"}}], type: :boolean})
      assert [{:type, {"the type of %{node} is a name, not %{type}", _o}}] = errors(attrs)

      attrs = put_in(linear().nodes["a"], %{edges: [%{target: {:node, "b"}}], options: "cats"})
      assert [{:options, {"the options of %{node} are a list, not %{given}", _o}}] = errors(attrs)

      attrs = put_in(linear().nodes["a"], %{edges: [%{target: {:node, "b"}}], options: [1]})
      assert [{:options, {"the options of %{node} are strings", _o}}] = errors(attrs)

      attrs = put_in(linear().nodes["a"], %{edges: [%{target: {:node, "b"}}], gate: :mandatory})
      assert [{:gate, {"%{gate} is not a gate of %{node}", _o}}] = errors(attrs)
    end

    test "a node written as the bare edge list nodes/2 takes, rather than its output" do
      # The mistake this catches is one function call, and before it was fixed
      # it came back as an ArgumentError out of a function whose whole contract
      # is an error list.
      attrs = %{entry: "a", nodes: %{"a" => [%{target: {:terminal, "done"}}]}}

      assert [{:nodes, {"%{node} is %{given}, and a node is %{shape}", opts}}] = errors(attrs)
      assert opts[:node] == "a"
    end

    test "a node that is neither a map nor a keyword list" do
      attrs = %{entry: "a", nodes: %{"a" => "onwards"}}
      assert [{:nodes, {"%{node} is %{given}, and a node is %{shape}", _o}}] = errors(attrs)
    end

    test "a node written as a keyword list, which is the same node" do
      assert {:ok, _graph} =
               compile(%{entry: "a", nodes: %{"a" => [edges: [%{target: {:terminal, "x"}}]]}})
    end

    test "edges that are not a list, reported as that rather than as no edges" do
      attrs = put_in(linear().nodes["a"], %{edges: "onwards"})

      assert [{:edges, {"the edges of %{node} are a list, not %{given}", opts}}] = errors(attrs)
      assert opts[:given] == "onwards"
    end

    test "an edge that is not a map, and a target that is neither shape" do
      for given <- ["onwards", ["target", "b"], 7] do
        attrs = put_in(linear().nodes["a"], %{edges: [given]})
        assert [{:edges, {"edge %{edge} of %{node} is %{given}", _o}}] = errors(attrs)
      end

      attrs = put_in(linear().nodes["a"], %{edges: [%{target: "b"}]})
      assert [{:target, {message, _opts}}] = errors(attrs)
      assert message =~ "neither a node nor a terminal"

      attrs = put_in(linear().nodes["a"], %{edges: [%{target: {:terminal, ""}}]})
      assert [{:target, _error}] = errors(attrs)
    end

    test "every error of one pass is reported at once, so one fix is one round" do
      attrs = %{
        entry: "a",
        nodes: %{
          "a" => %{edges: [%{target: {:node, "b"}}], gate: :mandatory, type: :boolean}
        }
      }

      assert length(errors(attrs)) == 2
    end

    test "keyword lists are accepted wherever a map is, because callers write both" do
      assert {:ok, _graph} =
               compile(entry: "a", nodes: %{"a" => [edges: [[target: {:terminal, "done"}]]]})
    end
  end

  describe "nodes/2" do
    test "reads the three things a node knows off a question, and nothing else" do
      {:ok, options} =
        FieldType.SelectOne.from_config(%{
          "options" => [
            %{"value" => "cats", "label" => "Cats"},
            %{"value" => "dogs", "label" => "Dogs"}
          ]
        })

      {:ok, question} =
        Question.new(%{key: "pet", label: "Which?", gate: :required, type: options})

      nodes = Graph.nodes(%{"pet" => [%{target: {:terminal, "done"}}]}, [question])

      assert nodes["pet"].type == "select_one"
      assert nodes["pet"].options == ["cats", "dogs"]
      assert nodes["pet"].gate == :required
    end

    test "leaves a node with no matching question untyped rather than guessing" do
      nodes = Graph.nodes(%{"a" => [%{target: {:terminal, "done"}}]}, [])

      assert nodes["a"] == %{
               edges: [%{target: {:terminal, "done"}}],
               type: nil,
               options: nil,
               gate: nil
             }
    end

    test "produces exactly what compile/1 takes" do
      {:ok, question} =
        Question.new(%{
          key: "a",
          label: "Agreed?",
          gate: :blocking,
          type: %FieldType.Boolean{}
        })

      nodes =
        Graph.nodes(
          %{
            "a" => [
              %{guard: ["eq", "a", true], target: {:node, "b"}},
              %{target: {:terminal, "done"}}
            ],
            "b" => [%{target: {:terminal, "done"}}]
          },
          [question]
        )

      assert {:ok, graph} = compile(%{entry: "a", nodes: nodes})
      assert graph.nodes["a"].gate == :blocking
    end
  end

  describe "reachable/2" do
    test "follows edges and stops at terminals" do
      {:ok, graph} = compile(linear())
      assert Graph.reachable(graph, "a") == MapSet.new(["b"])
      assert Graph.reachable(graph, "b") == MapSet.new([])
      assert Graph.reachable(graph, "not_a_node") == MapSet.new([])
    end
  end

  test "malformed top-level graph attributes return errors" do
    for attrs <- [nil, ["edges"], %URI{}] do
      assert {:error, [graph: _]} = EhSurveys.Flow.compile(attrs)
    end
  end
end
