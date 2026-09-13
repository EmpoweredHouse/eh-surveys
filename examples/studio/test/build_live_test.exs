defmodule StudioWeb.BuildLiveTest do
  @moduledoc """
  The builder screen's markup, which had no test of any kind until `M47`
  rearranged a hundred lines of it.

  Nothing automated reached this page. `mix demo` drives the library and the
  JSON API directly and never mounts the view, and the example's other two test
  files cover `fill_live.ex` and a field-type count read from disk — so a
  fieldset deleted or mis-nested here shipped green, which is the same shape as
  the defect that opened `M47` one file over.

  It is tested through `render/1` rather than `live/2`, and that is not a
  shortcut. `mount/3` calls `reset/2`, which asks this example's **own** JSON
  API over a socket — `Studio.Client`'s moduledoc argues at length why the
  authoring half goes over the wire — and the test environment sets
  `server: false`, so mounting raises `:econnrefused`. Starting an endpoint for
  the suite would put a second listener on 4042 while `scripts/examples.sh` is
  already starting one, which is a port collision traded for a test.

  So these assert the template: what a reader of the page depends on, and what
  a refactor is likeliest to break.
  """
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  # Everything `render/1` reads, in the state a first visit puts it in: nothing
  # posted, nothing published, one version live. `__changed__: nil` renders
  # every branch rather than a diff.
  defp html do
    %{
      __changed__: nil,
      assurance: "signed",
      live: %{"slug" => "catalogue", "version" => 1},
      next: 2,
      slug: "catalogue",
      posted: nil,
      read_back: nil,
      sent: nil,
      published: nil,
      warnings: [],
      refusal: nil
    }
    |> StudioWeb.BuildLive.render()
    |> rendered_to_string()
  end

  # The library hands back a sentence with `%{placeholders}` and the values
  # apart from it, so a host can translate it. This screen printed both halves
  # raw, and a reader met `%{level} is lower than version %{version} %{"level"
  # => "plain", ...}` and reasonably read the page as broken.
  test "a publication warning reads as a sentence, not as a template" do
    page =
      %{
        __changed__: nil,
        assurance: "plain",
        live: %{"slug" => "catalogue", "version" => 1},
        next: 2,
        slug: "catalogue",
        posted: nil,
        read_back: nil,
        sent: nil,
        published: %{"version" => 2},
        warnings: [
          %{
            "message" => "%{level} is lower than version %{version}, which is %{previous}",
            "params" => %{"level" => "plain", "version" => 1, "previous" => "signed"}
          },
          %{
            "message" => "%{keys} ask somebody to consent or to sign",
            "params" => %{"keys" => ["consent", "signature"]}
          }
        ],
        refusal: nil
      }
      |> StudioWeb.BuildLive.render()
      |> rendered_to_string()

    assert page =~ "plain is lower than version 1, which is signed"
    assert page =~ "consent, signature ask somebody to consent or to sign"

    refute page =~ "%{level}"
    refute page =~ "%{keys}"
    refute page =~ ~s(=&gt;)
  end

  test "the steps are numbered in the order they are performed" do
    legends = ~r{<legend>([^<]+)</legend>} |> Regex.scan(html(), capture: :all_but_first)

    assert List.flatten(legends) == [
             "Fill in the form",
             "1. Choose the level",
             "2. Post a definition",
             "3. Read it back",
             "4. Publish it"
           ]
  end

  # The level is an `EhSurveys.Definition` member, fixed when the draft is
  # created — so the control that sets it belongs before the step that posts
  # one, and the page has to say so while the buttons can still be used. That
  # sentence was guarded `:if={@posted}` until `M47`, which meant it appeared
  # only once they had closed.
  test "the level says which step it feeds, before a draft exists" do
    assert html() =~ "This is the level <strong>step 2</strong> posts the definition at"
  end

  # `M47`'s read of this page recorded that the selected level was shown by
  # **disabling** its button, while the same attribute also meant "the choice is
  # closed because a draft is posted" — two meanings on one signal, and a
  # disabled control conventionally reads as unavailable rather than chosen.
  # `M49` split them.
  test "the chosen level is pressed, not disabled" do
    page = html()

    assert page =~ ~s(aria-pressed="true" phx-click="level" phx-value-level="signed")

    for level <- ~w(plain sealed timestamped qualified) do
      assert page =~ ~s(aria-pressed="false" phx-click="level" phx-value-level=\"#{level}\")
    end

    # Nothing is posted in this state, so nothing is locked.
    refute page =~ ~r{<button[^>]*phx-click="level"[^>]*disabled}
  end

  # Trap 113. This page has no form today, so none of its buttons can submit
  # one — but `decline/1` in `fill_live.ex` had no form around it either, until
  # somebody wrapped that page in one and every click began submitting it. A
  # button that states its type cannot acquire the defect later.
  test "every button states what kind of button it is" do
    buttons = ~r{<button[^>]*>} |> Regex.scan(html()) |> List.flatten()

    refute buttons == []

    for button <- buttons do
      assert button =~ ~s(type="), "a button with no type is a submit button: #{button}"
    end
  end
end
