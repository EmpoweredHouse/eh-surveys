defmodule EhSurveys.Conformance.FlowTest do
  @moduledoc """
  Executes every `flow-v1` vector in the shared corpus.

  Red until `M13`. See `EhSurveys.Conformance.require!/4`.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Conformance

  @moduletag :conformance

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
          assert_raise ArgumentError, fn ->
            apply(EhSurveys.Flow, :traverse, [definition, answers, outcomes])
          end

        %{"path" => path, "terminal" => terminal} ->
          result = apply(EhSurveys.Flow, :traverse, [definition, answers, outcomes])
          assert result.path == path
          assert result.terminal == terminal
      end
    end
  end
end
