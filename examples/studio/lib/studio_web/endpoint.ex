defmodule StudioWeb.Endpoint do
  @moduledoc """
  The host's endpoint. Nothing in `packages/` starts one.

  `Plug.Static` serves `phoenix.js` and `phoenix_live_view.js` straight out of
  their own packages' `priv/static`, which is why this example has no esbuild,
  no npm and no `assets/` directory.
  """

  use Phoenix.Endpoint, otp_app: :studio

  @session_options [
    store: :cookie,
    key: "_studio_session",
    signing_salt: "studio_example_session",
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

  plug(Plug.Static, at: "/js", from: {:studio, "priv/static"}, gzip: false, only: ["pad.js"])

  # `EhSurveys.Web.Router` reads the **raw** body with `Plug.Conn.read_body/2`,
  # and a body can only be read once. A stock Phoenix endpoint runs
  # `Plug.Parsers` in front of everything, so the forwarded router would be
  # handed a conn whose body is gone and would answer "slug is required" to a
  # request that carried one.
  #
  # `examples/headless` never meets this because its endpoint is a bare
  # `Plug.Router` with no parsers. ADR 0019 says a Phoenix host "writes the
  # same `forward` in its own router and nothing else changes" — this line is
  # the thing that does change, and `docs/traps.md` records it so the next host
  # finds it in a document rather than in a 422.
  @parsers Plug.Parsers.init(
             parsers: [:urlencoded, :multipart, :json],
             json_decoder: Jason
           )

  plug(:parse_unless_forwarded)
  plug(Plug.Session, @session_options)
  plug(StudioWeb.Router)

  defp parse_unless_forwarded(%Plug.Conn{path_info: ["api", "surveys" | _rest]} = conn, _opts) do
    conn
  end

  defp parse_unless_forwarded(conn, _opts), do: Plug.Parsers.call(conn, @parsers)
end
