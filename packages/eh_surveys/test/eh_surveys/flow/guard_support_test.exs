defmodule EhSurveys.Flow.GuardSupportTest do
  use ExUnit.Case, async: true
  alias EhSurveys.{Definition, FieldType, Flow, Question}
  alias EhSurveys.Flow.{Analysis, GuardSupport}

  defmodule HostType do
    defstruct declaration: %{eq: [:integer], gt: [:integer]}, name: "host_score"
  end

  defimpl FieldType, for: HostType do
    def name(field), do: field.name
    def config(field), do: %{"name" => field.name}
    def guard_operators(field), do: field.declaration
    def solicits_answer?(_), do: true
    def options(_), do: nil
    def cast(_, value) when is_integer(value), do: {:ok, value}
    def cast(_, _), do: {:error, {"must be an integer", []}}
    def canonical_value(_, value), do: value
  end

  defp question(type) do
    Question.new(%{key: "score", label: "Score", gate: :optional, type: type})
  end

  test "a host protocol implementation branches through publication and the existing evaluator" do
    assert {:ok, q} = question(%HostType{})

    assert {:ok, draft} =
             Definition.new(
               slug: "scores",
               kind: :survey,
               assurance: :plain,
               signature_required: :none,
               questions: [q],
               entry: q.key,
               edges: %{
                 q.key => [
                   %{guard: ["gt", q.key, 5], target: {:terminal, "high"}},
                   %{target: {:terminal, "low"}}
                 ]
               }
             )

    assert {:ok, _, _} = Definition.publish(draft)
    assert %Analysis{errors: [], graph: graph} = Analysis.run(draft)
    assert {:ok, %{terminal: "high"}} = Flow.traverse(graph, %{"score" => 6}, %{})
    assert {:ok, %{terminal: "low"}} = Flow.traverse(graph, %{"score" => 2}, %{})
    assert {:ok, %{terminal: "low"}} = Flow.traverse(graph, %{}, %{})
  end

  test "malformed declarations return errors even without a guard using them" do
    for bad <- [
          %{eq: [:integer | :bad]},
          nil,
          false,
          3,
          "eq",
          [],
          [eq: [:integer]],
          MapSet.new(),
          %{eq: nil},
          %{eq: :integer},
          %{eq: []},
          %{eq: [:integer, :integer]},
          %{eq: [:integer, :string]},
          %{eq: [:null]},
          %{lt: [:boolean]},
          %{execute: [:string]},
          %{"eq" => [:string]},
          %{contains: [:string], eq: [:string]},
          %{eq: [:string], gt: [:integer]}
        ] do
      assert {:error, _} = GuardSupport.validate(bad)
      assert {:ok, expr} = Flow.Expr.parse(["eq", "score", 1])

      assert {:error, _} =
               Flow.Expr.check(expr, %{"score" => %{type: "host_score", guard_operators: bad}})

      assert {:error, [guard_operators: _]} = question(%HostType{declaration: bad})

      assert {:error, [_ | _]} =
               Flow.compile(%{
                 entry: "score",
                 nodes: %{
                   "score" => %{
                     type: "host_score",
                     guard_operators: bad,
                     edges: [%{target: {:terminal, "done"}}]
                   }
                 }
               })
    end
  end

  test "all built-ins declare the frozen table and cannot be overridden" do
    for name <- FieldType.Loader.built_in() do
      assert {:ok, operators} = FieldType.Loader.guard_operators(name)
      assert :ok = GuardSupport.validate(operators)
      assert {:ok, ^operators} = GuardSupport.resolve(name, nil)
      assert {:ok, ^operators} = GuardSupport.resolve(name, operators)
      assert {:error, _} = GuardSupport.resolve(name, %{invented: [:string]})
    end

    assert {:error, _} = question(%HostType{name: "boolean"})
    assert :unknown = FieldType.Loader.guard_operators(:unknown)
  end

  test "supported families are declarative restrictions of the existing operators" do
    for good <- [
          %{},
          %{eq: [:boolean]},
          %{in: [:integer, :decimal]},
          %{lt: [:string]},
          %{contains: [:integer]},
          %{eq: [:decimal]}
        ] do
      assert :ok = GuardSupport.validate(good)
    end
  end
end
