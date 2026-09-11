defmodule KioskWeb.Endpoint do
  @moduledoc """
  The host's endpoint. Nothing in `packages/` starts one.

  `Plug.Static` serves `phoenix.js` and `phoenix_live_view.js` straight out of
  their own packages' `priv/static`, which is why this example has no esbuild,
  no npm and no `assets/` directory. Both ship prebuilt as browser globals, so
  three `<script>` tags are the whole asset pipeline.
  """

  use Phoenix.Endpoint, otp_app: :kiosk

  # The host's session cookie, which has nothing to do with a fill: the library
  # owns no identity, no session and no cookie, and a draft is a row addressed
  # by an identifier the host minted.
  @session_options [
    store: :cookie,
    key: "_kiosk_session",
    signing_salt: "kiosk_example_session",
    same_site: "Lax"
  ]

  socket("/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]])

  plug(Plug.Static, at: "/js/phoenix", from: :phoenix, gzip: false, only: ["phoenix.js"])

  plug(Plug.Static,
    at: "/js/live_view",
    from: :phoenix_live_view,
    gzip: false,
    only: ["phoenix_live_view.js"]
  )

  plug(Plug.Static, at: "/js", from: {:kiosk, "priv/static"}, gzip: false, only: ["pad.js"])

  plug(Plug.Parsers, parsers: [:urlencoded, :multipart, :json], json_decoder: Jason)
  plug(Plug.Session, @session_options)
  plug(KioskWeb.Router)
end
