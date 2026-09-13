defmodule KioskWeb.Router do
  @moduledoc """
  One route: the kiosk screen.

  `eh_surveys_web` is not here at all. A kiosk does not need a JSON API — its
  loop is a LiveView calling `Kiosk.Session`, which calls `EhSurveys.Fill`.
  `examples/headless` is the one that mounts the router.
  """

  use Phoenix.Router

  import Phoenix.LiveView.Router

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)

    # LiveView does not work without this, and nothing here posts a form to a
    # controller — which is why it was missing for as long as it was. The root
    # layout's `get_csrf_token/0` hands the page a token; `Plug.CSRFProtection`
    # is what puts the matching one in the session. Without it no session is
    # written at all, the socket's join cannot be verified, and the client is
    # told `stale` and reloads — for ever. `docs/traps.md` 108.
    plug(:protect_from_forgery)
    plug(:put_root_layout, html: {KioskWeb.Layouts, :root})
  end

  scope "/", KioskWeb do
    pipe_through(:browser)

    # `/` names no device, so it cannot open a fill. It says so rather than
    # answering `Not found` to the address a reader's fingers type first.
    get("/", Entrance, :index)

    live("/devices/:device_ref", FillLive, :fill)
  end
end
