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

  # A form a `:signed` definition can honour. `:signed` promises a captured
  # signature, and only a `:blocking` node is one a route cannot pass
  # unanswered, so the plain `content/0` above is publishable at `:sealed` and
  # below and refused above it.
  def signed_content do
    [
      questions: [
        %Question{key: "a", label: "A", gate: :optional, type: %FieldType.Boolean{}},
        %Question{key: "sign", label: "Sign here", gate: :blocking, type: %FieldType.Signature{}}
      ],
      entry: "a",
      edges: %{"a" => [%{target: {:node, "sign"}}], "sign" => [%{target: {:terminal, "done"}}]}
    ]
  end

  def new(attrs), do: Definition.new(Keyword.merge(content(), attrs))

  def new_signed(attrs), do: Definition.new(Keyword.merge(signed_content(), attrs))
end
