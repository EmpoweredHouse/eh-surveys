defmodule StudioWeb.FillLiveTest do
  @moduledoc """
  The screen, driven headlessly through all fifteen field types.

  `Phoenix.LiveViewTest` mounts the view server-side, sends the events a
  browser would send and reads the rendered HTML back. No browser, no bundler,
  nothing downloaded — the rule ADR 0016 retired the PDF milestone with.

  What that leaves unexecuted is one file, `priv/static/pad.js`, exactly as in
  `examples/kiosk`: its server half `Studio.Pad` is tested and the canvas is
  not. The README says so rather than letting it look tested.

  The three tests worth reading first are `grid`, `scale` and `ranking`. Each
  asserts something the screen can only know from `field.config`, which
  `EhSurveys.Descriptor.Field` did not carry until `M39` — so each is an
  execution of ADR 0036 rather than a rendering test.
  """
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint StudioWeb.Endpoint

  setup_all do
    :ok = Studio.Schema.install()
    opts = Studio.Options.for(Studio.Access.author())

    {:ok, _draft} = EhSurveys.Authoring.create_definition(Studio.Catalogue.create(), opts)

    {:ok, _published, _warnings} =
      EhSurveys.Authoring.publish_definition(Studio.Catalogue.slug(), 1, opts)

    :ok
  end

  setup do
    id = Studio.Ids.mint()
    opts = Studio.Options.for(Studio.Access.respondent("subject_from_the_host"))

    {:ok, _descriptor} =
      EhSurveys.Fill.open(Studio.Catalogue.slug(), Keyword.merge(opts, id: id, ttl: {:hours, 1}))

    %{conn: build_conn(), id: id}
  end

  defp answer(live, key, value) do
    render_submit(live, "answer", %{"question" => key, "value" => value})
  end

  # Walks to the page a question is on, so a test about one field does not
  # restate the eleven before it.
  defp walk_to(live, key) do
    steps = [
      {"leaflet", :present},
      {"name", "Alex"},
      {"notes", "Nothing in particular."},
      {"waited", "35"},
      {"seen_on", "2026-09-07"},
      {"seen_at", "09:05"},
      {"first_visit", "true"},
      {"department", "imaging"},
      {"symptoms", ["fever"]},
      {"pain", "7"},
      {"doses", %{"morning" => "yes", "evening" => "no"}},
      {"priorities", ["speed", "warmth"]}
    ]

    Enum.reduce_while(steps, render(live), fn
      {^key, _value}, html ->
        {:halt, html}

      {"leaflet", :present}, _html ->
        {:cont,
         render_click(live, "outcome", %{"question" => "leaflet", "outcome" => "presented"})}

      {step, value}, _html ->
        {:cont, answer(live, step, value)}
    end)
  end

  test "draws the first page from the descriptor, and the section's own text", ctx do
    {:ok, _live, html} = live(ctx.conn, "/fill/#{ctx.id}")

    assert html =~ "About you"
    assert html =~ "Please read the information leaflet."
    assert html =~ "A copy is on the counter."
  end

  test "a grid draws the rows the author declared, which are not its options", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    html = walk_to(live, "doses")

    # The rows are in `config` and nowhere else. Before M39 this screen had the
    # columns and nothing to put down the left-hand side.
    assert html =~ "Morning"
    assert html =~ "Evening"
    # And the columns, which are what `options` carries for a grid.
    assert html =~ ~s(name="value[morning]")
    assert html =~ ~s(value="yes")
  end

  test "a scale draws the author's range and the names of its ends", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    html = walk_to(live, "pain")

    assert html =~ "Not at all"
    assert html =~ "Unbearable"
    # 0..10, not the 1..5 default a screen with no config would have guessed.
    assert html =~ ~s(value="0")
    assert html =~ ~s(value="10")
    refute html =~ ~s(value="11")
  end

  test "a ranking offers exactly as many places as cast/2 will accept", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    html = walk_to(live, "priorities")

    # `top_n` is 2 over four options. A screen reading only `options` would
    # offer four places and collect an answer the library refuses every time.
    places = html |> String.split(~s(name="value[]")) |> length() |> Kernel.-(1)
    assert places == 2
    assert html =~ "Being seen quickly"
  end

  test "a blocking question offers no way to decline, because the gate says so", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    html = walk_to(live, "first_visit")

    assert html =~ "Is this your first visit?"
    refute html =~ "I would rather not say"
  end

  test "a reprompt writes nothing and asks again", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    walk_to(live, "waited")

    html = answer(live, "waited", "thirty-five")

    # Neither an answer nor an error: the draft did not move and the question
    # is still on the screen.
    assert html =~ "How long did you wait, in minutes?"
    assert html =~ "is not a number"
  end

  test "an attachment answer is the host's reference, and the file is the host's", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    walk_to(live, "referral")

    {:ok, reference} = Studio.Attachments.put("a referral letter", "referral.txt")
    html = answer(live, "referral", reference)

    assert html =~ "Do you consent to us keeping this record?"
    assert {:ok, "a referral letter"} = Studio.Attachments.fetch(reference)
  end

  test "the whole form, signed and sealed through the screen", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    walk_to(live, "referral")

    {:ok, reference} = Studio.Attachments.put("a referral letter", "referral.txt")
    answer(live, "referral", reference)
    answer(live, "consent", "true")

    points = for step <- 0..40, do: [step / 40, 0.5 + :math.sin(step / 4) / 6]

    html =
      render_click(live, "sign", %{
        "question" => "signature",
        "strokes" => [points],
        "w" => 600,
        "h" => 200
      })

    assert html =~ "Submit"

    html = live |> element("button", "Submit") |> render_click()

    assert html =~ "Recorded"
    assert html =~ "sha256:"
  end
end
