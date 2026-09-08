defmodule EhSurveys.TestDefinition do
  @moduledoc false
  alias EhSurveys.{Definition, FieldType, Question}

  def content do
    [
      questions: [%Question{key: "a", label: "A", gate: :optional, type: %FieldType.Boolean{}}],
      entry: "a",
      edges: %{"a" => [%{target: {:terminal, "done"}}]}
    ]
  end

  def new(attrs), do: Definition.new(Keyword.merge(content(), attrs))
end
