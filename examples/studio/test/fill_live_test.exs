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

  # One page, one submit — the same event the Continue button sends. A page of
  # nine questions is nine `Fill.answer/4` moves behind one click, which is the
  # library's model presented the way a form is usually presented.
  defp page(live, answers) do
    render_submit(live, "page", %{"answers" => answers})
  end

  defp answer(live, key, value) do
    page(live, %{key => value})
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
        {:cont, page(live, %{})}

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
    assert html =~ ~s(name="answers[doses][morning]")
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
    places = html |> String.split(~s(name="answers[priorities][]")) |> length() |> Kernel.-(1)
    assert places == 2
    assert html =~ "Being seen quickly"
  end

  test "a blocking question offers no way to decline, because the gate says so", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    html = walk_to(live, "first_visit")

    assert html =~ "Is this your first visit?"

    # Scoped to its own fieldset: the page it shares carries five questions
    # that *may* be declined, so asserting over the whole page would pass for a
    # screen that offered the button everywhere.
    blocking =
      html
      |> String.split("Is this your first visit?")
      |> List.last()
      |> String.split("</fieldset>")
      |> List.first()

    refute blocking =~ "I would rather not say"
  end

  test "a reprompt writes nothing and asks again", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    walk_to(live, "waited")

    html = answer(live, "waited", "thirty-five")

    # Neither an answer nor an error: the draft did not move and the question
    # is still on the screen.
    assert html =~ "How long did you wait, in minutes?"
    assert html =~ "is not a number"

    # And it arrived as a reprompt rather than as a refused channel callback.
    # `EhSurveys.Channel`'s `t:normalized/0` wants `{template, bindings}`; a
    # bare sentence is refused by the contract and reaches the screen as a
    # wrapped `{:validation, …}` term against the *fill* instead of against the
    # question. The assertion above cannot tell the two apart, because
    # `inspect/1` of the wrapper quotes the sentence inside it — so the shape
    # is what has to be pinned.
    refute html =~ "normalize/2"
    refute html =~ ":validation"
  end

  # One page is several `Fill.answer/4` moves, so a refusal partway down it
  # leaves the store holding the moves that were accepted. The screen has to
  # redraw *that*, not the page the submit started from.
  test "a refusal partway down a page keeps the answers the page already recorded", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")

    html = page(live, %{"name" => "Alex", "waited" => "thirty-five"})

    # The refused question is on the screen with its reason, as ever.
    assert html =~ "is not a number"

    # And the accepted one before it is still answered, because it was
    # recorded before the refusal and nothing takes it back.
    assert html =~ ~s(value="Alex")

    # The store agrees, which is what makes the rendering above a defect rather
    # than a preference: the descriptor read fresh carries the same value.
    assert stored_value(ctx.id, "name") == "Alex"
  end

  defp stored_value(id, key) do
    {:ok, descriptor} =
      EhSurveys.Fill.descriptor(
        id,
        Studio.Options.for(Studio.Access.respondent("subject_from_the_host"))
      )

    Enum.find_value(descriptor.questions, fn field ->
      if field.key == key, do: field.value
    end)
  end

  # The upload is driven the way a browser drives it, so the reference in the
  # record is one this host minted from bytes that actually arrived.
  defp attach(live, contents) do
    live
    |> file_input("#page", :attachment, [
      %{name: "referral.txt", content: contents, type: "text/plain"}
    ])
    |> render_upload("referral.txt")

    page(live, %{})
  end

  test "an attachment answer is the host's reference, and the file is the host's", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    walk_to(live, "referral")

    html = attach(live, "a referral letter")

    assert html =~ "Do you consent to us keeping this record?"

    # The record keeps a reference this host minted; the bytes are the host's to
    # resolve and only the host can. `EhSurveys` never opened the file.
    reference = stored_reference(ctx.id)

    assert is_binary(reference)
    assert String.starts_with?(reference, "file://")
    assert {:ok, "a referral letter"} = Studio.Attachments.fetch(reference)
  end

  defp stored_reference(id), do: stored_value(id, "referral")

  test "the whole form, signed and sealed through the screen", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    walk_to(live, "referral")

    attach(live, "a referral letter")
    answer(live, "consent", "true")

    points = for step <- 0..40, do: [step / 40, 0.5 + :math.sin(step / 4) / 6]

    html =
      render_click(live, "sign", %{
        "question" => "signature",
        "strokes" => [points],
        "w" => 600,
        "h" => 200
      })

    # The pad pushes on pointer-up, which is before this page has been
    # submitted — so the ink is held and recorded by the page, in order, like
    # every other field.
    assert html =~ "Signature captured"

    html = page(live, %{})

    # Only then does the page's action change: it stops being "Continue" and
    # becomes the completion, which is its own act — reaching a terminal is not
    # consent to seal (ADR 0020).
    assert html =~ "Submit the form"
    assert html =~ "not consent to seal it"

    html = live |> element("button", "Submit the form") |> render_click()

    assert html =~ "Recorded"
    assert html =~ "sha256:"
  end
end
