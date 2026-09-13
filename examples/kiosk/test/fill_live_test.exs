defmodule KioskWeb.FillLiveTest do
  @moduledoc """
  The reference LiveView, driven headlessly.

  `Phoenix.LiveViewTest` runs the view server-side: it mounts it, sends the
  events a browser would send and reads the rendered HTML back. **No browser,
  no bundler, no asset pipeline and nothing downloaded** — which is what keeps
  this example inside the rule ADR 0016 retired the PDF milestone with, that a
  build must not acquire a runtime outside the BEAM.

  What that leaves unexecuted is exactly one file: `priv/static/pad.js`, the
  canvas that turns a finger on glass into normalised coordinates. Its server
  half, `Kiosk.Pad`, is tested; the canvas is not, and this example's README
  says so rather than letting it look tested.
  """
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  @endpoint KioskWeb.Endpoint

  setup_all do
    Kiosk.Schema.install()
    {_definition, _warnings} = Kiosk.Form.publish(opts())
    :ok
  end

  setup do
    device = "device_#{System.unique_integer([:positive])}"
    on_exit(fn -> Kiosk.Sessions.detach(device) end)
    %{conn: build_conn(), device: device}
  end

  # One question, one Next — the same event the button sends. Choosing holds;
  # this is what records and lets the graph route. A text question carries its
  # value here, the way `examples/studio`'s page submit does.
  defp next(live, answers \\ %{}) do
    render_submit(live, "next", %{"answers" => answers})
  end

  # Choose an option and then move, which is two gestures since `M49` and was
  # one before it.
  defp choose(live, value) do
    live |> element("button[value=#{value}]") |> render_click()
    next(live)
  end

  test "draws the first question from the descriptor and from nothing else", ctx do
    {:ok, _live, html} = live(ctx.conn, "/devices/#{ctx.device}")

    assert html =~ "Please read the information leaflet before you continue."
    assert html =~ "A copy is on the counter"
    # The statement solicits nothing, so the screen offers no yes and no no.
    refute html =~ ">Yes<"
  end

  # `/` used to answer a bare `Not found`, which is what a reader's fingers type
  # first — the same shape as trap 111, where the README was right and the
  # reflex was wrong.
  test "the root says which address a device's screen has", ctx do
    conn = get(ctx.conn, "/")

    body = html_response(conn, 200)

    assert body =~ "belongs to a <strong>device</strong>"
    assert body =~ ~s(href="/devices/counter_1")
  end

  describe "what the screen holds" do
    # All three were found by the local review of `M49` and are the same
    # mistake seen three ways: the screen treated what it was holding as
    # already spent.

    test "a question reached again with Back shows what the path recorded", ctx do
      {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

      live |> element("button", "I have read this") |> render_click()
      choose(live, "true")

      back = live |> element(~s(button[phx-click="back"])) |> render_click()

      assert back =~ "Have you had the chance to ask questions?"

      assert Regex.run(~r{<button[^>]*aria-pressed="([a-z]+)"[^>]*value="true"}, back,
               capture: :all_but_first
             ) == ["true"]
    end

    # Matching `[field | _rest]` on an empty page would raise and kill the
    # LiveView, which is the failure this file already refuses for an unknown
    # outcome eight lines above the handler.
    test "next on a page with nothing on it is refused rather than fatal", ctx do
      {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

      live |> element("button", "I have read this") |> render_click()
      choose(live, "true")
      choose(live, "true")
      render_click(live, "sign", signature())
      next(live)

      # The graph has reached a terminal: nothing is being asked.
      assert render(live) =~ "Submit"
      assert render_submit(live, "next", %{"answers" => %{}}) =~ "Submit"
    end
  end

  describe "going back" do
    # `M41` made this possible and only `examples/studio` used it. This medium
    # draws **one** question — the next one the graph has not recorded — and
    # that filter is why it had no Back button: going back lands on a question
    # that *is* recorded, so rejecting it drew an empty screen.

    test "there is no way back from the first question, because there is nowhere to go", ctx do
      {:ok, _live, html} = live(ctx.conn, "/devices/#{ctx.device}")

      refute html =~ ~s(phx-click="back")
    end

    test "it draws the earlier question, and the fill does not move", ctx do
      {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

      second = live |> element(~s(button[phx-click="outcome"])) |> render_click()
      assert second =~ "Have you had the chance to ask questions?"
      assert second =~ ~s(phx-click="back")

      {:ok, before} = Kiosk.Session.descriptor(ctx.device)

      back = live |> element(~s(button[phx-click="back"])) |> render_click()

      # The earlier question is drawn even though the path has recorded it —
      # which is the whole of what `M49` changed here.
      assert back =~ "Please read the information leaflet before you continue."

      # And nothing moved: `docs/adr/0038` makes going back a read.
      {:ok, unchanged} = Kiosk.Session.descriptor(ctx.device)
      assert length(unchanged.path) == length(before.path)
      assert Enum.map(unchanged.questions, & &1.key) == Enum.map(before.questions, & &1.key)
    end

    test "answering from the earlier view returns to where the graph asks", ctx do
      {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

      live |> element(~s(button[phx-click="outcome"])) |> render_click()
      live |> element(~s(button[phx-click="back"])) |> render_click()

      forward = live |> element(~s(button[phx-click="outcome"])) |> render_click()

      assert forward =~ "Have you had the chance to ask questions?"
    end
  end

  test "a blocking question offers no way to decline, because the gate says so", ctx do
    {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

    html = live |> element("button", "I have read this") |> render_click()

    assert html =~ "Have you had the chance to ask questions?"
    refute html =~ "I would rather not say"
  end

  # The one thing a test here can hold, and the reason it is worth holding:
  # `Phoenix.LiveViewTest` does **not** reproduce what a browser does to
  # `phx-value-value` on a `<button>`. LiveView's `extractMeta` collects the
  # `phx-value-*` attributes and then overwrites `meta.value` with `el.value`,
  # which on a button with no `value` attribute is `""` — so the browser sent
  # nothing while `render_click/1` on the same element sent `"true"`, and every
  # boolean, consent and select_one question was unanswerable on a screen while
  # this file was green. Shipped since `M31` and found by opening the page.
  #
  # So the value travels in the button's own `value` attribute, and this
  # asserts the markup rather than the behaviour, because the behaviour that
  # differs is the browser's. Trap 110.
  test "an answering button carries its value where a browser will read it", ctx do
    {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")
    html = live |> element("button[phx-click=outcome]") |> render_click()

    # `M49` renamed the event — choosing holds, `"next"` records — and the
    # hazard is unchanged: the value has to travel in the button's **own**
    # `value` attribute, because a browser overwrites `phx-value-value` with
    # the empty string on any element that has a `value` property.
    assert html =~ ~s(phx-click="hold")
    assert html =~ ~s(phx-value-question="understood")
    assert html =~ ~s(value="true")
    refute html =~ "phx-value-value"
  end

  test "answering routes the fill, and the screen follows the graph", ctx do
    {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

    live |> element("button", "I have read this") |> render_click()

    # Choosing no longer moves: `M49` made the screen hold the choice so a
    # mis-tap is not already in the consent. The graph routes on Next.
    held = live |> element("button[value=false]") |> render_click()
    assert held =~ "Have you had the chance to ask questions?"
    assert held =~ ~s(aria-pressed="true")

    html = next(live)

    assert html =~ "What would you still like to ask?"
    # `concerns` is `:required` and not `:blocking`, so this one may be declined
    # and the record will say it was.
    assert html =~ "I would rather not say"
  end

  test "a reply the medium cannot read redraws the same question with the reason", ctx do
    {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

    live |> element("button", "I have read this") |> render_click()
    render_click(live, "hold", %{"question" => "understood", "value" => "perhaps"})
    html = next(live)

    assert html =~ "Have you had the chance to ask questions?"
    assert html =~ "needs to be yes or no"
  end

  test "signing takes the strokes a pad would send and reaches the end", ctx do
    {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

    live |> element("button", "I have read this") |> render_click()
    choose(live, "true")
    html = choose(live, "true")

    assert html =~ "Please sign here."
    assert html =~ "Nothing but the shape is recorded"
    assert html =~ "no timing, no speed."

    held = render_click(live, "sign", signature())

    # Held, not recorded: `M49` stopped the first lift of a finger from ending
    # the signature, so the screen is still asking for one.
    assert held =~ "Please sign here."
    assert held =~ "Captured. Sign again to replace it"

    html = next(live)

    assert html =~ "Submit"

    html = live |> element("button", "Submit") |> render_click()

    assert html =~ "Thank you"
    assert html =~ "sha256:"
  end

  # The defect the user found by signing: the pad pushes on **every**
  # pointer-up, so the first lift of a finger recorded the signature and the
  # screen moved on. A name in two strokes, a crossed `t`, a dotted `i` — all
  # cut short, with nothing to see and no way to redo. Measured on 2026-09-13
  # against the running screen, then closed by holding the ink.
  test "a signature survives the lift of a finger between two strokes", ctx do
    {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

    live |> element("button", "I have read this") |> render_click()
    choose(live, "true")
    choose(live, "true")

    first =
      render_click(live, "sign", %{
        "question" => "signature",
        "strokes" => [[[0.1, 0.4], [0.3, 0.5]]],
        "w" => 640,
        "h" => 200
      })

    assert first =~ "Please sign here."

    second =
      render_click(live, "sign", %{
        "question" => "signature",
        "strokes" => [[[0.1, 0.4], [0.3, 0.5]], [[0.5, 0.4], [0.8, 0.6]]],
        "w" => 640,
        "h" => 200
      })

    assert second =~ "Please sign here."

    assert next(live) =~ "Submit"
  end

  test "a capture in pixels is refused on the screen rather than in the encoder", ctx do
    {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

    live |> element("button", "I have read this") |> render_click()
    choose(live, "true")
    choose(live, "true")

    html =
      render_click(live, "sign", %{
        "question" => "signature",
        "strokes" => [[[0, 0], [10, 10]]],
        "w" => 640,
        "h" => 200
      })

    assert html =~ "Please sign here."
    assert html =~ "has a coordinate outside"
  end

  # `String.to_existing_atom/1` on what a client sends **raises** for a string
  # that is not already an atom, so a stale page kept open across a deploy would
  # kill the view rather than be refused. This is the test that says so.
  test "an outcome the screen does not recognise is refused, not raised", ctx do
    {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

    html = render_click(live, "outcome", %{"question" => "leaflet", "outcome" => "presentedd"})

    assert html =~ "is not an outcome"
    assert html =~ "Please read the information leaflet"
    assert Process.alive?(live.pid)
  end

  test "an outcome that is an atom but not one of the four is refused too", ctx do
    {:ok, live, _html} = live(ctx.conn, "/devices/#{ctx.device}")

    html = render_click(live, "outcome", %{"question" => "leaflet", "outcome" => "ok"})

    assert html =~ "is not an outcome"
    assert Process.alive?(live.pid)
  end

  test "the screen carries no markup from the library", _ctx do
    # Everything drawn comes from `EhSurveys.Descriptor`, which is data: field
    # keys, types, labels, hints, gates, options and values. The library ships
    # no component, no class and no template, so the only place any of this
    # markup can have come from is this example.
    source = File.read!("lib/kiosk_web/fill_live.ex")

    refute source =~ "EhSurveys.Web"
    refute source =~ "EhSurveys.Components"
    assert source =~ "EhSurveys.Descriptor"
  end

  defp signature do
    strokes = [for(step <- 0..120, do: [step / 120, 0.5 + 0.2 * :math.sin(step / 12)])]
    %{"question" => "signature", "strokes" => strokes, "w" => 640, "h" => 200}
  end

  defp opts do
    [
      store: EhSurveys.Postgres.Store,
      draft_store: EhSurveys.Postgres.Store,
      channel: Kiosk.Channel,
      context: %{operator: "counter_staff", subject: "patient_ref_from_the_host"},
      repo: Kiosk.Repo,
      prefix: Kiosk.Schema.prefix()
    ]
  end
end
