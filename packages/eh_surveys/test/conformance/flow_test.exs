defmodule EhSurveys.Conformance.FlowTest do
  @moduledoc """
  Executes every `flow-v1` vector in the shared corpus.

  Red until `M13`. See `EhSurveys.Conformance.require!/4`.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Conformance

  @moduletag :conformance
  @moduletag :flow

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

      case @vector["expect"] do
        %{"error" => true} ->
          # Any raised error conforms; see the note in `canon_test.exs`.
          assert catch_error(apply(EhSurveys.Flow, :traverse, [definition, answers, outcomes]))

        %{"path" => path, "terminal" => terminal} = expect ->
          result = apply(EhSurveys.Flow, :traverse, [definition, answers, outcomes])
          assert result.path == path
          assert result.terminal == terminal

          # `expect.answers` is the **pruned** answer set (`flow-v1` §6.4.2),
          # and it is the whole point of the vector that carries it: an
          # implementation that keeps an answer to a node it did not present
          # would otherwise pass this vector green.
          case expect do
            %{"answers" => pruned} -> assert result.answers == pruned
            _absent -> :ok
          end
      end
    end
  end
end
