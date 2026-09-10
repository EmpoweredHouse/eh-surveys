defmodule EhSurveys.Flow.AnalysisTest do
  use ExUnit.Case, async: true
  alias EhSurveys.{Definition, FieldType, Flow, Question}
  alias EhSurveys.Flow.{Analysis, Render}

  defp question(key, gate \\ :optional, type \\ %FieldType.Boolean{}, section \\ nil) do
    %Question{key: key, label: key, gate: gate, type: type, section: section}
  end

  defp definition(questions, edges, entry \\ "a", sections \\ []) do
    {:ok, definition} =
      Definition.new(
        slug: "survey",
        kind: :survey,
        assurance: :plain,
        signature_required: :none,
        questions: questions,
        edges: edges,
        entry: entry,
        sections: sections
      )

    definition
  end

  # a -> [b -> c] -> d, with one declared section holding b and c. `:sections`
  # overrides how many are declared and `:membership` which question is in
  # which, so a test can break exactly one of the two.
  defp paged(opts \\ []) do
    membership = Keyword.get(opts, :membership, %{"b" => 0, "c" => 0})
    declared = Keyword.get(opts, :sections, 1)

    definition(
      for key <- ~w(a b c d) do
        question(key, :optional, %FieldType.Boolean{}, Map.get(membership, key))
      end,
      %{
        "a" => [to_node("b")],
        "b" => [to_node("c")],
        "c" => [to_node("d")],
        "d" => [terminal()]
      },
      "a",
      List.duplicate(%EhSurveys.Section{title: "Together"}, declared)
    )
  end

  defp terminal(name \\ "done"), do: %{target: {:terminal, name}}
  defp to_node(key), do: %{target: {:node, key}}
  defp guarded(edge, guard), do: Map.put(edge, :guard, guard)

  test "linear graph reports questions, edges, unique terminals and node-length paths" do
    d = definition([question("a"), question("b")], %{"a" => [to_node("b")], "b" => [terminal()]})
    a = Analysis.run(d)
    assert a.errors == [] and a.warnings == []
    assert a.report == %{nodes: 2, edges: 2, terminals: 1, longest_path: 2, path_upper_bound: 1}
    assert {:ok, published, []} = Definition.publish(d)
    assert published.questions == d.questions
  end

  test "convergence counts shared suffixes and edge ordinals separately" do
    d =
      definition(Enum.map(~w(a b c), &question/1), %{
        "a" => [guarded(to_node("b"), ["eq", "a", true]), to_node("c")],
        "b" => [to_node("c")],
        "c" => [guarded(terminal(), ["eq", "c", true]), terminal()]
      })

    a = Analysis.run(d)
    assert a.report == %{nodes: 3, edges: 5, terminals: 1, longest_path: 3, path_upper_bound: 4}
  end

  test "the path bound scales to exponentially many routes without enumerating them" do
    keys = Enum.map(1..60, &"q#{&1}")

    edges =
      keys
      |> Enum.with_index()
      |> Map.new(fn {key, index} ->
        target = if index == 59, do: terminal(), else: to_node(Enum.at(keys, index + 1))
        {key, [guarded(target, ["eq", key, true]), target]}
      end)

    a = Analysis.run(definition(Enum.map(keys, &question(&1, :blocking)), edges, hd(keys)))
    assert a.report.path_upper_bound == Integer.pow(2, 60)
    assert a.report.longest_path == 60
    assert a.warnings == []
  end

  test "all structural §9.1 errors refuse publication, including disconnected questions" do
    cases = [
      {[question("a")], %{"a" => [to_node("a")]}, "reachable from itself"},
      {[question("a"), question("b")], %{"a" => [terminal()], "b" => [terminal()]},
       "not reachable"},
      {[question("a")], %{"a" => [guarded(terminal(), ["eq", "a", true])]}, "last edge"},
      {[question("a")], %{"a" => []}, "no outgoing"},
      {[question("a")], %{}, "no outgoing"},
      {[question("a")], %{"a" => [guarded(terminal(), ["eq", "absent", true]), terminal()]},
       "not a node"},
      {[question("a"), question("b")],
       %{"a" => [guarded(to_node("b"), ["eq", "b", true]), to_node("b")], "b" => [terminal()]},
       "cannot have been answered"},
      {[question("a")], %{"a" => [guarded(terminal(), ["eq", "a", "wrong"]), terminal()]},
       "not comparable"},
      {[question("a", :optional, %FieldType.Text{})],
       %{"a" => [guarded(terminal(), ["in", "a", []]), terminal()]}, "non-empty"},
      {[question("a")], %{"a" => [guarded(terminal(), ["host_code", "a"]), terminal()]}, "grammar"}
    ]

    for {questions, edges, message} <- cases do
      d = definition(questions, edges)
      assert {:error, errors} = Definition.publish(d)
      assert Enum.any?(errors, fn {_, {text, _}} -> text =~ message end), inspect(errors)
      assert %Analysis{report: nil, graph: nil} = Analysis.run(d)
    end
  end

  test "declared option values are checked at publish" do
    type = %FieldType.SelectOne{options: [%FieldType.Option{value: "yes", label: "Yes"}]}

    d =
      definition([question("a", :optional, type)], %{
        "a" => [guarded(terminal(), ["eq", "a", "no"]), terminal()]
      })

    assert {:error, [guard: {message, _}]} = Definition.publish(d)
    assert message =~ "not one of the options"
  end

  test "missing, malformed and duplicate question declarations cannot be published" do
    d = definition([question("a")], %{"a" => [terminal()]})

    for changed <- [
          %{d | questions: []},
          %{d | questions: nil},
          %{d | edges: []},
          %{d | questions: [nil]},
          %{d | questions: [question("a"), question("a")]},
          %{d | questions: [%{question("a") | type: nil}]},
          %{d | edges: %{"a" => [terminal()], "b" => [terminal()]}},
          %{d | edges: %{"a" => :wrong}},
          %{d | entry: nil}
        ] do
      assert {:error, [_ | _]} = Definition.publish(changed)
    end
  end

  test "unanswered references warn, while total presence guards and masks do not" do
    for guard <- [["eq", "a", true], ["not", ["eq", "a", true]]] do
      d = definition([question("a")], %{"a" => [guarded(terminal(), guard), terminal()]})
      assert {:ok, _, [guard: {message, opts}]} = Definition.publish(d)
      assert message =~ "unknown" and opts[:refs] == ["a"]
    end

    for guard <- [
          ["answered", "a"],
          ["blank", "a"],
          ["all", [["answered", "a"], ["eq", "a", true]]],
          ["any", [["blank", "a"], ["eq", "a", true]]]
        ] do
      d = definition([question("a")], %{"a" => [guarded(terminal(), guard), terminal()]})
      assert {:ok, _, []} = Definition.publish(d)
    end
  end

  test "a blocking dependency on a sibling branch can still be unpresented" do
    d =
      definition([question("a", :blocking), question("b", :blocking), question("c")], %{
        "a" => [guarded(to_node("b"), ["eq", "a", true]), to_node("c")],
        "b" => [to_node("c")],
        "c" => [guarded(terminal(), ["eq", "b", true]), terminal()]
      })

    assert {:ok, _, warnings} = Definition.publish(d)
    assert Enum.any?(warnings, fn {_, {message, _}} -> message =~ "bypassed" end)

    assert Enum.any?(warnings, fn {_, {message, opts}} ->
             message =~ "unknown" and opts[:refs] == ["b"]
           end)
  end

  test "a required question can remain unanswered but this is only a warning" do
    d = definition([question("a", :required)], %{"a" => [terminal()]})
    assert {:ok, _, [gate: {message, _}]} = Definition.publish(d)
    assert message =~ "required"
    a = Analysis.run(d)
    assert {:ok, %{answers: %{}}} = Flow.traverse(a.graph, %{}, %{"a" => :skipped})
  end

  test "statement outcomes are checked at traversal, not invented at publication" do
    d = definition([question("a", :required, %FieldType.Statement{})], %{"a" => [terminal()]})
    assert {:ok, _, []} = Definition.publish(d)
    graph = Analysis.run(d).graph
    assert {:ok, _} = Flow.traverse(graph, %{}, %{})

    for outcome <- [:answered, :skipped, :refused] do
      assert {:error, [_ | _]} = Flow.traverse(graph, %{}, %{"a" => outcome})
    end
  end

  test "constant false guards and shadowed edges warn without blocking" do
    for guards <- [[nil, nil], [["any", []], nil], [["all", []], nil], [["not", ["all", []]], nil]] do
      d =
        definition([question("a"), question("b")], %{
          "a" => [guarded(to_node("b"), hd(guards)), guarded(terminal(), List.last(guards))],
          "b" => [terminal()]
        })

      assert {:ok, _, [_ | _]} = Definition.publish(d)
    end

    d = definition([question("a")], %{"a" => [terminal(), terminal("other")]})
    a = Analysis.run(d)
    assert a.report.terminals == 2
    assert Render.text(a) =~ "shadowed"
  end

  test "the checksum covers content, and versioning preserves it without mutating the source" do
    d = definition([question("a")], %{"a" => [terminal()]})
    {:ok, published, []} = Definition.publish(d)

    for changed <- [
          %{d | questions: [%{question("a") | label: "Changed"}]},
          %{d | questions: [%{question("a") | hint: "Read this"}]},
          %{d | questions: [question("a", :blocking)]},
          %{d | questions: [question("a", :optional, %FieldType.Text{max_length: 5})]},
          %{d | edges: %{"a" => [terminal("other")]}},
          %{d | entry: "b"}
        ] do
      refute Definition.checksum(changed) == published.checksum
    end

    {:ok, draft} = Definition.draft_from(published)
    assert draft.questions == published.questions and draft.edges == published.edges
    {:ok, duplicate} = Definition.duplicate(published, "copy")
    assert duplicate.questions == published.questions
    {:ok, restored} = Definition.restore(published, 4)
    assert restored.edges == published.edges and restored.version == 5
  end

  test "hand-built type structs cannot hide malformed option declarations" do
    for options <- [nil, 42, [], [nil], [%FieldType.Option{value: "x", label: ""}]] do
      d =
        definition(
          [question("a", :optional, %FieldType.SelectOne{options: options})],
          %{"a" => [terminal()]}
        )

      assert {:error, [options: _]} = Definition.publish(d)
    end
  end

  describe "sections" do
    test "a question naming a section the definition does not declare is an error" do
      d = paged(sections: 0)

      assert %Analysis{errors: errors, graph: nil, report: nil} = Analysis.run(d)
      assert for({:sections, {_message, opts}} <- errors, do: opts[:node]) == ["b", "c"]
      assert [{_field, {message, opts}} | _rest] = errors
      assert message =~ "declares"
      assert opts[:section] == 0
      assert opts[:declared] == 0

      assert {:error, [sections: _, sections: _]} = Definition.publish(d)
    end

    test "a full page publishes with no warning about it" do
      assert {:ok, _published, []} = Definition.publish(paged())
    end

    test "a section holding no questions at all is warned about, not silently ignored" do
      d = paged(membership: %{}, sections: 1)

      assert {:ok, _published, warnings} = Definition.publish(d)
      assert [{message, opts}] = for({:sections, warning} <- warnings, do: warning)
      assert message =~ "a page of one is what a node already is"
      assert opts[:count] == 0
    end

    test "sections that are not a list are a content error, like edges" do
      d = %{paged() | sections: %{}}

      assert %Analysis{errors: [sections: {message, _opts}], graph: nil} = Analysis.run(d)
      assert message =~ "ordered list"
    end

    test "a section holding fewer than two questions is a warning, not an error" do
      d = paged(membership: %{"b" => 0})

      assert {:ok, _published, warnings} = Definition.publish(d)
      assert [sections: {message, opts}] = warnings
      assert message =~ "a page of one is what a node already is"
      assert opts[:section] == 0
      assert opts[:count] == 1
    end

    test "a route entering a section after its first question is a warning" do
      d =
        definition(
          [
            question("a"),
            question("b", :optional, %FieldType.Boolean{}, 0),
            question("c", :optional, %FieldType.Boolean{}, 0)
          ],
          %{
            "a" => [guarded(to_node("c"), ["eq", "a", false]), to_node("b")],
            "b" => [to_node("c")],
            "c" => [terminal()]
          },
          "a",
          [%EhSurveys.Section{title: "Together"}]
        )

      # The guarded bypass out of `a` also earns §9.2's `unknown` warning, so
      # the section warning is picked out rather than asserted alone.
      assert {:ok, _published, warnings} = Definition.publish(d)
      assert [{message, opts}] = for({:sections, warning} <- warnings, do: warning)
      assert message =~ "from outside it"
      assert opts[:node] == "a"
      assert opts[:to] == "c"
      assert opts[:head] == "b"
    end

    test "the rendering shows each node's section, so the grouping is inspectable" do
      text = Render.text(Analysis.run(paged()))

      assert text =~ "b (boolean, optional, section 0)"
      assert text =~ "a (boolean, optional)\n"
    end
  end

  test "unsatisfiable incoming edges warn on their target and disconnected suffix" do
    d =
      definition(Enum.map(~w(a b c), &question/1), %{
        "a" => [guarded(to_node("b"), ["any", []]), terminal()],
        "b" => [to_node("c")],
        "c" => [terminal()]
      })

    assert {:ok, _, warnings} = Definition.publish(d)
    assert for({:nodes, {_, opts}} <- warnings, do: opts[:node]) == ["b", "c"]
    assert Analysis.run(d).report.nodes == 3
  end
end
