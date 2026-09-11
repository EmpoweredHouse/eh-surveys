defmodule StudioWeb.Router do
  @moduledoc """
  Three screens and one mount.

  The mount is the part worth reading. `examples/headless` forwards
  `EhSurveys.Web.Router` from a `Plug.Router`; this forwards it from a
  **Phoenix** router, and ADR 0019 claims those are the same act — *"A Phoenix
  host writes the same `forward` in its own router and nothing else changes."*
  Until this example there was nowhere in the tree that claim was executed.

  ## The options are the seam, and `:context` is not among them

  `EhSurveys.Web.Router` reads the `Plug.Conn` as an opaque `context` and hands
  it to `EhSurveys.Access.authorize/2` unread. `StudioWeb.Role` is the plug
  that puts this example's role on it, and `Studio.Access` is the only file
  here that knows what that shape is.
  """

  use Phoenix.Router

  import Phoenix.LiveView.Router

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)

    # `Plug.CSRFProtection`, and LiveView does not work without it — which is
    # not obvious, because nothing here posts a form to a controller.
    #
    # `Phoenix.Controller.get_csrf_token/0` in the root layout hands the page a
    # token, and **this plug is what puts the matching one in the session**.
    # Without it no session is written at all — no `Set-Cookie` on the
    # response — so the socket's join cannot be verified, LiveView answers the
    # client `stale`, and the client falls back to a full page request. Which
    # renders, connects, is told `stale` again, and reloads: a page that
    # flickers a few hundred times a second and responds to no click.
    #
    # `docs/traps.md` 108. The symptom names nothing and the server logs no
    # error, so the way to find it is `curl -D -` and noticing the absent
    # cookie.
    plug(:protect_from_forgery)
    plug(:put_root_layout, html: {StudioWeb.Layouts, :root})
  end

  pipeline :authoring do
    plug(:accepts, ["json"])
    plug(StudioWeb.Role, :author)
  end

  scope "/", StudioWeb do
    pipe_through(:browser)

    # The three screens share a `live_session`, and that is not decoration.
    # `<.link navigate={...}>` is a **live** redirect: it keeps the socket and
    # swaps the view, and LiveView permits it only between views in the same
    # session. Without this block the fill screen's link to the record is an
    # `unauthorized live_redirect` — the client is told `stale`, falls back to
    # a full page request, and a reader watching sees the page flicker.
    #
    # Nothing in the library asks for this. It is Phoenix's rule about its own
    # navigation, and it is here because three screens that link to each other
    # is the first time this repository has had more than one.
    live_session :studio do
      live("/", BuildLive, :build)
      live("/fill/:id", FillLive, :fill)
      live("/records/:id", VerifyLive, :verify)
    end
  end

  scope "/api" do
    pipe_through(:authoring)

    forward("/surveys", EhSurveys.Web.Router,
      store: EhSurveys.Postgres.Store,
      draft_store: EhSurveys.Postgres.Store,
      channel: "studio",
      mint_id: {Studio.Ids, :mint, []},
      ttl: {:hours, 4},
      repo: Studio.Repo,
      prefix: Studio.Schema.prefix()
    )
  end
end
