defmodule Mix.Tasks.EhSurveys.GraphTest do
  use ExUnit.Case, async: false
  alias EhSurveys.Flow.{Analysis, Render}

  defmodule Valid do
    def definition do
      {:ok, definition} =
        EhSurveys.TestDefinition.new(
          slug: "survey",
          kind: :survey,
          assurance: :plain,
          signature_required: :none
        )

      definition
    end
  end

  defmodule Invalid do
    def definition, do: %{Valid.definition() | edges: %{}}
  end

  defmodule Warning do
    def definition do
      d = Valid.definition()
      %{d | questions: Enum.map(d.questions, &%{&1 | gate: :required})}
    end
  end

  defmodule WrongResult do
    def definition, do: :wrong
  end

  setup do
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)
    on_exit(fn -> Mix.shell(shell) end)
  end

  test "renders entry, typed nodes, ordinals, targets and the report" do
    Mix.Tasks.EhSurveys.Graph.run([inspect(Valid)])
    assert_received {:mix_shell, :info, [output]}
    assert output =~ "Entry: a"
    assert output =~ "a (boolean, optional)"
    assert output =~ "e0 -> terminal \"done\" when true"
    assert output =~ "path_upper_bound: 1"
    assert output =~ "satisfiability detection is incomplete"
  end

  test "prints errors before failing, while warnings succeed" do
    assert_raise Mix.Error, ~r/publish errors/, fn ->
      Mix.Tasks.EhSurveys.Graph.run([inspect(Invalid)])
    end

    assert_received {:mix_shell, :info, [output]}
    assert output =~ "ERROR edges" and output =~ "No valid compiled graph"
    Mix.Tasks.EhSurveys.Graph.run([inspect(Warning)])
    assert_received {:mix_shell, :info, [output]}
    assert output =~ "WARNING gate"
  end

  test "bad arguments and provider contracts fail clearly" do
    for args <- [[], ["a", "b"], ["NoSuchSurveyModule"], ["String"], [inspect(WrongResult)]] do
      assert_raise Mix.Error, fn -> Mix.Tasks.EhSurveys.Graph.run(args) end
    end
  end

  test "rendering is deterministic and includes guard conditions" do
    d = Valid.definition()

    d = %{
      d
      | edges: %{
          "a" => [
            %{guard: ["eq", "a", true], target: {:terminal, "yes"}},
            %{target: {:terminal, "done"}}
          ]
        }
    }

    a = Analysis.run(d)
    assert Render.text(a) == Render.text(Analysis.run(d))
    assert Render.text(a) =~ ~s({:cmp, :eq, "a", true})
  end
end
