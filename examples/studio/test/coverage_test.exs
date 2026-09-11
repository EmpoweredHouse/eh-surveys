defmodule StudioWeb.CoverageTest do
  @moduledoc """
  `M37`'s second and third criteria, checked against the tree rather than
  against a number somebody has to remember.

  The count is read from
  `packages/eh_surveys/lib/eh_surveys/field_type/` — the same directory
  `scripts/docs-check.py` counts — so a sixteenth field type turns this red
  without anybody editing a test. A literal fifteen here would be a literal
  fifteen to update, and the whole point is that nobody has to.
  """
  use ExUnit.Case, async: true

  @screen Path.expand("../lib/studio_web/fill_live.ex", __DIR__)
  @types Path.expand("../../../packages/eh_surveys/lib/eh_surveys/field_type", __DIR__)

  # `config.ex`, `loader.ex` and `option.ex` are the protocol's machinery
  # rather than types a form can ask for, which is the same subtraction
  # `scripts/docs-check.py` makes.
  @not_types ~w(config loader option)

  defp field_types do
    @types
    |> Path.join("*.ex")
    |> Path.wildcard()
    |> Enum.map(&(&1 |> Path.basename(".ex")))
    |> Enum.reject(&(&1 in @not_types))
    |> MapSet.new()
  end

  defp drawn do
    source = File.read!(@screen)

    single = Regex.scan(~r/defp field\(%\{field: %\{type: "([a-z_]+)"\}\}/, source)

    shared =
      Regex.scan(~r/defp field\(%\{field: %\{type: type\}\}.*?type in \[([^\]]+)\]/s, source)

    names =
      Enum.map(single, fn [_whole, name] -> [name] end) ++
        Enum.map(shared, fn [_whole, list] ->
          Regex.scan(~r/"([a-z_]+)"/, list) |> Enum.map(fn [_w, n] -> n end)
        end)

    names |> List.flatten() |> MapSet.new()
  end

  test "every field type the library ships has a clause on this screen" do
    missing = MapSet.difference(field_types(), drawn())

    assert MapSet.size(missing) == 0,
           "no render clause for: #{Enum.join(Enum.sort(missing), ", ")}"
  end

  test "and the screen draws nothing the library does not ship" do
    extra = MapSet.difference(drawn(), field_types())

    assert MapSet.size(extra) == 0,
           "a clause for a type that is not in the library: #{Enum.join(Enum.sort(extra), ", ")}"
  end

  test "there is no catch-all clause" do
    source = File.read!(@screen)

    # `examples/kiosk` ends its clauses with `defp field(assigns)`, which sends
    # every type it does not know to a text input. That is how six of the
    # fifteen stayed unexercised across four examples that all appeared to
    # render them. Here an unknown type raises, which is loud and local.
    refute source =~ ~r/defp field\(assigns\)/,
           "a catch-all clause makes an unrendered type look rendered"
  end

  test "the count is read from the tree, so this test can fail" do
    # The counterfactual: if the directory listing broke, both tests above
    # would pass vacuously on two empty sets.
    assert MapSet.size(field_types()) > 10
    assert MapSet.size(drawn()) > 10
  end
end
