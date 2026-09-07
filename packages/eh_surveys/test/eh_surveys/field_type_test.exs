defmodule EhSurveys.FieldTypeTest do
  use ExUnit.Case, async: true

  alias EhSurveys.FieldType
  alias EhSurveys.FieldType.Loader

  doctest FieldType

  # Every built-in type, with a configuration that loads, so that a claim made
  # about "every type" is actually made about every type.
  @configs %{
    "grid" => %{
      "rows" => [%{"value" => "a", "label" => "A"}],
      "columns" => [%{"value" => "y", "label" => "Y"}]
    },
    "ranking" => %{"options" => [%{"value" => "a", "label" => "A"}]},
    "select_many" => %{"options" => [%{"value" => "a", "label" => "A"}]},
    "select_one" => %{"options" => [%{"value" => "a", "label" => "A"}]}
  }

  defp built_in_fields do
    for type <- Loader.built_in() do
      {:ok, field} = Loader.load(%{"type" => type, "config" => Map.get(@configs, type, %{})})
      {type, field}
    end
  end

  test "the fifteen specified types all exist and answer every protocol function" do
    fields = built_in_fields()

    assert length(fields) == 15

    for {type, field} <- fields do
      assert FieldType.name(field) == type
      assert is_boolean(FieldType.solicits_answer?(field))
      assert match?(nil, FieldType.options(field)) or is_list(FieldType.options(field))
      assert match?({:error, {_message, _opts}}, FieldType.cast(field, make_ref()))
    end
  end

  test "a type name is stored forever, so no two types share one" do
    names = Enum.map(built_in_fields(), &elem(&1, 0))
    assert names == Enum.uniq(names)
  end

  test "only statement and signature solicit no answer, per §6.4.2" do
    silent =
      for {type, field} <- built_in_fields(), not FieldType.solicits_answer?(field), do: type

    assert silent == ["signature", "statement"]
  end

  test "options are a list or nil, never an empty list, per §6.5.4" do
    for {type, field} <- built_in_fields() do
      case FieldType.options(field) do
        nil -> :ok
        options -> assert options != [], "#{type} presented an empty option list"
      end
    end
  end

  test "config is the only per-type tail: no type invents a column of its own" do
    # `key`, `label`, `hint` and `gate` are columns on the question and belong to
    # `EhSurveys.Question`. A field type carrying one would be a second home for
    # the same fact, and the two would eventually disagree.
    columns = [:key, :label, :hint, :gate, :position, :type, :definition_id, :section_id]

    for {type, field} <- built_in_fields() do
      invented = Enum.filter(Map.keys(Map.from_struct(field)), &(&1 in columns))

      assert invented == [], "#{type} carries #{inspect(invented)}, which belongs to the question"
    end
  end

  test "every type documents one value it accepts and one it refuses" do
    for {type, field} <- built_in_fields() do
      moduledoc = moduledoc(field)
      examples = moduledoc |> String.split("iex>") |> length() |> Kernel.-(1)

      assert examples >= 2,
             "#{type} has #{examples} doctest example(s); it needs a valid and a rejected one"

      assert moduledoc =~ "{:error,", "#{type} documents no rejected value"

      if FieldType.solicits_answer?(field) do
        assert moduledoc =~ "{:ok,", "#{type} documents no accepted value"
      else
        # A type that solicits no answer has no accepted value to document, and
        # documents that instead — which is the fact a reader actually needs.
        assert moduledoc =~ "solicits_answer?",
               "#{type} does not document that it takes no answer"
      end
    end
  end

  test "every type cites the clause it implements" do
    for {type, field} <- built_in_fields() do
      assert moduledoc(field) =~ "canon-v1", "#{type} does not say which clause it implements"
    end
  end

  defp moduledoc(field) do
    {:docs_v1, _line, _lang, _format, %{"en" => moduledoc}, _meta, _docs} =
      Code.fetch_docs(field.__struct__)

    moduledoc
  end
end
