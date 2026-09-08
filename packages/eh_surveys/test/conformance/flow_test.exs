defmodule EhSurveys.Conformance.FlowTest do
  @moduledoc """
  Executes every `flow-v1` vector in the shared corpus.

  Green since `M13`, and tagged `:flow` so that it runs in every `mix test`
  rather than only when somebody remembers to ask for it.

  ## The translation, and why it is written out

  A vector carries the graph in the portable shape of `spec/vectors/README.md`
  and this library holds it in structs, so something has to convert. Everything
  that does is in this file and is total: a node's edges, its declared type,
  its option **values** and its gate go in; a path of `EhSurveys.Flow.Step`
  comes back out as the three JSON members the vector states. Nothing here
  decides anything — a vector that declares no type produces a node with no
  type, rather than a plausible default, because inventing one would test a
  graph the corpus did not describe.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Conformance
  alias EhSurveys.Flow

  @moduletag :conformance
  @moduletag :flow

  # Both vocabularies are read from the modules that own them, at compile time,
  # and turned into an explicit lookup. `String.to_existing_atom/1` would have
  # done it in one line and would depend on whether the owning module happened
  # to be loaded — which is a property of the run, not of the corpus.
  @outcomes Map.new(EhSurveys.Outcome.outcomes(), &{Atom.to_string(&1), &1})

  @gates Map.new(EhSurveys.Gate.gates(), &{Atom.to_string(&1), &1})

  vectors = Conformance.load("flow")

  test "the corpus is present and non-empty" do
    assert length(Conformance.load("flow")) > 0,
           "no flow vectors found under #{Conformance.root()}"
  end

  for vector <- vectors do
    @vector vector
    test "#{vector["id"]}: #{vector["description"]}" do
      Conformance.require!(EhSurveys.Flow, :traverse, 3, "M13")

      %{"definition" => definition, "answers" => answers, "outcomes" => outcomes} =
        @vector["input"]

      result = run(definition, answers, outcomes)

      case @vector["expect"] do
        %{"error" => true} = e ->
          # Any refusal conforms. `spec/vectors/README.md`: error codes are
          # deliberately not part of the contract, and a runner asserts failure
          # rather than a particular failure. It does assert the *shape* this
          # library promises — a non-empty error list rather than an exception —
          # because a raise out of a function documented to return
          # `{:error, errors}` is the defect this project keeps finding.
          assert {:error, [_ | _]} = result

          _ = e["reason"]

        %{"path" => path, "terminal" => terminal} = expect ->
          assert {:ok, traversal} = result
          assert Enum.map(traversal.path, &step/1) == path
          assert traversal.terminal == terminal

          # `expect.answers` is the **pruned** answer set (`flow-v1` §6.4.2),
          # and it is the whole point of the vector that carries it: an
          # implementation that keeps an answer to a node it did not present
          # would otherwise pass this vector green.
          case expect do
            %{"answers" => pruned} -> assert traversal.answers == pruned
            _absent -> :ok
          end
      end
    end
  end

  defp run(definition, answers, outcomes) do
    with {:ok, graph} <- Flow.compile(attrs(definition)),
         {:ok, outcomes} <- outcomes(outcomes) do
      Flow.traverse(graph, answers, outcomes)
    end
  end

  defp attrs(%{"entry" => entry, "nodes" => nodes} = definition) do
    types = Map.get(definition, "types", %{})
    options = Map.get(definition, "options", %{})
    gates = Map.get(definition, "gates", %{})

    %{
      entry: entry,
      nodes:
        Map.new(nodes, fn {key, edges} ->
          {key,
           %{
             edges: Enum.map(edges, &edge/1),
             type: Map.get(types, key),
             options: Map.get(options, key),
             gate: gate(Map.get(gates, key))
           }}
        end)
    }
  end

  defp edge(%{"guard" => guard, "target" => target}),
    do: %{guard: guard, target: target(target)}

  defp target(%{"node" => key}), do: {:node, key}
  defp target(%{"terminal" => terminal}), do: {:terminal, terminal}

  defp gate(nil), do: nil
  defp gate(name), do: Map.fetch!(@gates, name)

  defp outcomes(outcomes) do
    Enum.reduce_while(outcomes, {:ok, %{}}, fn {key, name}, {:ok, acc} ->
      case Map.fetch(@outcomes, name) do
        {:ok, outcome} -> {:cont, {:ok, Map.put(acc, key, outcome)}}
        :error -> {:halt, {:error, [{:outcomes, {"%{name} is not an outcome", [name: name]}}]}}
      end
    end)
  end

  defp step(step),
    do: %{
      "question" => step.question,
      "edge" => step.edge,
      "outcome" => Atom.to_string(step.outcome)
    }
end
