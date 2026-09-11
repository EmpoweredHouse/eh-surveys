defmodule KioskWeb.Router do
  @moduledoc """
  Two routes: the kiosk screen, and a health check for whoever mounted the
  device on the wall.

  `eh_surveys_web` is not here at all. A kiosk does not need a JSON API — its
  loop is a LiveView calling `Kiosk.Session`, which calls `EhSurveys.Fill`.
  `examples/headless` is the one that mounts the router.
  """

  use Phoenix.Router

  import Phoenix.LiveView.Router

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:put_root_layout, html: {KioskWeb.Layouts, :root})
  end

  scope "/", KioskWeb do
    pipe_through(:browser)

    live("/devices/:device_ref", FillLive, :fill)
  end
end
