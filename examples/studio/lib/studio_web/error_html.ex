defmodule StudioWeb.ErrorHTML do
  @moduledoc """
  What a browser gets when nothing routed, and why this file has to exist.

  `config/config.exs` names this module in `render_errors:`, which every
  generated Phoenix application does. Without it a `404` **raises** — Phoenix
  catches the `NoRouteError`, tries to render the error page, finds no module,
  and logs `no "404" html template defined`. So the one request a browser makes
  without being asked, `/favicon.ico`, turns every page load into a stack
  trace.

  `examples/kiosk` has the same configuration and no such module. It never
  shows, because nothing there is loaded in a browser by any gate — which is
  the whole argument for an example being **run** rather than read, applied to
  the one file a gate cannot run.
  """

  use Phoenix.Component

  @doc "A status, as plain text, because an error page is not a design problem."
  def render(template, _assigns) do
    Phoenix.Controller.status_message_from_template(template)
  end
end
