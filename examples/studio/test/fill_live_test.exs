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

  # A draft the store no longer holds used to draw `:not_found` beside a Submit
  # button that could not work. Reported by somebody whose fill was deleted
  # under an open page — `Studio.Schema.install/1` drops the schema on every
  # `mix demo` and every test run, so this is reachable by doing nothing wrong.
  test "a fill that is gone says so, and stops offering the buttons", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")

    # The draft goes out from under the open page, which is what a schema
    # reinstall does to every fill at once.
    opts = Studio.Options.for(Studio.Access.respondent("subject_from_the_host"))
    :ok = EhSurveys.Postgres.Store.delete_draft(ctx.id, opts)

    html = page(live, %{"name" => "Alex"})

    assert html =~ "This fill is not available"
    assert html =~ "no longer in the store"
    refute html =~ ":not_found"
    refute html =~ "Submit the form"
  end

  describe "declining is a choice on the page" do
    # The three defects `M49` closed, and they were one fact: the decline used
    # to write to the store on click, while every other control on the page
    # waits for Continue.

    test "the button carries its own pressed state, and a second press releases it", ctx do
      {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")

      pressed = fn html ->
        Regex.run(~r{<button[^>]*aria-pressed="([a-z]+)"[^>]*phx-value-question="notes"}, html,
          capture: :all_but_first
        )
      end

      assert pressed.(render(live)) == ["false"]

      html =
        live
        |> element(~s(button[phx-value-question="notes"][phx-click="outcome"]))
        |> render_click()

      assert pressed.(html) == ["true"]

      html =
        live
        |> element(~s(button[phx-value-question="notes"][phx-click="outcome"]))
        |> render_click()

      assert pressed.(html) == ["false"]
    end

    # It used to jump, and this is the page it jumped from: "Which department?"
    # holds one question and that question can be declined, so declining it
    # completed the page and the descriptor advanced with Continue untouched.
    # Declining anything on a page that still holds other questions could not
    # have shown it — which is why this walks to the single-question page.
    test "pressing it does not move the page", ctx do
      {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
      before = walk_to(live, "department")

      assert before =~ "Which department?"

      after_press =
        live
        |> element(~s(button[phx-value-question="department"][phx-click="outcome"]))
        |> render_click()

      assert after_press =~ "Which department?"

      assert Regex.scan(~r{<legend>([^<]+)</legend>}, after_press, capture: :all_but_first) ==
               Regex.scan(~r{<legend>([^<]+)</legend>}, before, capture: :all_but_first)
    end

    test "a held decline is recorded by the page's submit", ctx do
      {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")

      live
      |> element(~s(button[phx-value-question="notes"][phx-click="outcome"]))
      |> render_click()

      page(live, %{"leaflet" => "", "name" => "Alex", "first_visit" => "true"})

      {:ok, descriptor} =
        EhSurveys.Fill.descriptor(
          ctx.id,
          Studio.Options.for(Studio.Access.respondent("subject_from_the_host"))
        )

      assert Enum.find(descriptor.path, &(&1.question == "notes")).outcome == :refused
    end

    # Pressing one decline used to clear every box on the page: the click
    # redrew the form from `field.value` — what the **path** holds — and the
    # change events that carried what had been typed were being thrown away on
    # arrival. Reported by somebody typing three answers and declining a fourth.
    test "declining does not clear what the page has typed", ctx do
      {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")

      live
      |> form("#page", %{"answers" => %{"name" => "Alex", "waited" => "35"}})
      |> render_change()

      html =
        live
        |> element(~s(button[phx-value-question="notes"][phx-click="outcome"]))
        |> render_click()

      assert html =~ ~s(value="Alex")
      assert html =~ ~s(value="35")
    end

    # The page's own set is emptied by a move, so after going back the button
    # has to read the **path** instead — otherwise it would claim a question was
    # not declined while the record says it was, and releasing it would change
    # nothing, because a recorded step cannot be un-recorded.
    test "a submitted decline still reads as pressed after going back", ctx do
      {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")

      live
      |> element(~s(button[phx-value-question="notes"][phx-click="outcome"]))
      |> render_click()

      # Everything else the page asks, so it advances and there is an earlier
      # page to come back to. `notes` is left to the decline.
      page(live, %{
        "name" => "Alex",
        "waited" => "35",
        "seen_on" => "2026-09-07",
        "seen_at" => "09:05",
        "first_visit" => "true"
      })

      html = live |> element(~s(button[phx-click="back"])) |> render_click()

      assert Regex.run(
               ~r{<button[^>]*aria-pressed="([a-z]+)"[^>]*phx-value-question="notes"},
               html,
               capture: :all_but_first
             ) == ["true"]
    end

    # The criterion the user asked for in as many words: press, press again,
    # submit — and the question is unanswered rather than refused.
    test "a decline pressed twice records nothing at all", ctx do
      {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")

      live
      |> element(~s(button[phx-value-question="notes"][phx-click="outcome"]))
      |> render_click()

      live
      |> element(~s(button[phx-value-question="notes"][phx-click="outcome"]))
      |> render_click()

      page(live, %{"leaflet" => "", "name" => "Alex", "first_visit" => "true"})

      {:ok, descriptor} =
        EhSurveys.Fill.descriptor(
          ctx.id,
          Studio.Options.for(Studio.Access.respondent("subject_from_the_host"))
        )

      refute Enum.any?(descriptor.path, &(&1.question == "notes"))
    end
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

  # `M41`. The Back button is the demonstration the milestone asks for rather
  # than an extra: the operation is usable only if a screen a reader clicks can
  # reach it.
  test "a respondent can go back a page, and what they answered is still there", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    walk_to(live, "symptoms")

    html = render_click(live, "back")

    # The page before the one the fill is on, and the screen says so.
    assert html =~ "Where you were seen"
    assert html =~ "You are looking at a page you have already answered"

    # Back again is one page further, not the same page twice: `previous/1` is
    # computed from the path against the page on the screen, so a back view
    # walks backwards the same way the live page does.
    html = render_click(live, "back")

    assert html =~ "About you"
    assert html =~ ~s(value="Alex")

    # And the first page has nothing before it, so the button is gone.
    refute html =~ ~s(phx-click="back")
  end

  test "the fill does not move while the respondent looks at an earlier page", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    walk_to(live, "symptoms")

    {:ok, before} = EhSurveys.Fill.descriptor(ctx.id, respondent())
    render_click(live, "back")
    render_click(live, "back")
    {:ok, after_looking} = EhSurveys.Fill.descriptor(ctx.id, respondent())

    assert after_looking.path == before.path
    assert after_looking.progress == before.progress
    assert Enum.map(after_looking.questions, & &1.key) == Enum.map(before.questions, & &1.key)
  end

  test "changing an answer from a back view records it and returns to the fill", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    walk_to(live, "symptoms")

    render_click(live, "back")
    render_click(live, "back")

    html = page(live, %{"name" => "Bo"})

    # Back where the fill is, because the draft never went anywhere while they
    # were looking — a screen that stayed put would be the one lying about it.
    assert html =~ "What brought you in?"

    # And the change is recorded, read back through the operation this
    # milestone added.
    assert page_value(ctx.id, "name") == "Bo"
  end

  # A page whose fields are all left alone records nothing, so the submit
  # carries the back view straight back out. Trusting it would leave the
  # respondent on the earlier page with nothing left that moves them forward.
  test "submitting an earlier page unchanged still returns to where the fill is", ctx do
    {:ok, live, _html} = live(ctx.conn, "/fill/#{ctx.id}")
    walk_to(live, "symptoms")

    back = render_click(live, "back")
    assert back =~ "Where you were seen"
    assert back =~ "You are looking at a page you have already answered"

    # Nothing filled in: every field is skipped and no move is made.
    html = page(live, %{})

    assert html =~ "What brought you in?"
    refute html =~ "You are looking at a page you have already answered"
  end

  # `M44`. The assurance level reaches `Studio.Catalogue` from a
  # `phx-value-level`, which means from a browser — so a page a deploy old, or
  # anything typed into a console, must be refused rather than raise.
  # `String.to_existing_atom/1` on it raised `ArgumentError` until
  # `/code-review` caught it, which is trap 90 and the warning this example
  # already carries in `StudioWeb.FillLive`.
  test "a level the catalogue does not know is refused rather than raising" do
    refute Studio.Catalogue.level?("nonsense_level")
    assert Studio.Catalogue.level?("qualified")

    # The body still builds, and promises nothing it cannot keep.
    assert Studio.Catalogue.create("nonsense_level")["signature_required"] == "none"
  end

  test "the levels come from the library, with what each one costs" do
    levels = Studio.Catalogue.levels()

    assert Enum.map(levels, &elem(&1, 0)) ==
             Enum.map(EhSurveys.Assurance.levels(), &Atom.to_string/1)

    {_level, qualified} = Enum.find(levels, fn {level, _} -> level == "qualified" end)
    assert qualified.config_keys == [:qualified_signer]
  end

  defp respondent, do: Studio.Options.for(Studio.Access.respondent("subject_from_the_host"))

  defp page_value(id, key) do
    {:ok, descriptor} = EhSurveys.Fill.page_at(id, key, respondent())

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
