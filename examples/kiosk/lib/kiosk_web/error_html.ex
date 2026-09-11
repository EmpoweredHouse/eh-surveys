defmodule KioskWeb.ErrorHTML do
  @moduledoc """
  What a browser gets when nothing routed.

  `config/config.exs` names this module in `render_errors:`, as every generated
  Phoenix application does, and without it a `404` **raises**: Phoenix catches
  the `NoRouteError`, tries to render the error page, finds no module, and logs
  `no "404" html template defined`. The one request a browser makes without
  being asked — `/favicon.ico` — is enough to turn every page load into a stack
  trace.
  """

  use Phoenix.Component

  @doc "A status, as plain text, because an error page is not a design problem."
  def render(template, _assigns) do
    Phoenix.Controller.status_message_from_template(template)
  end
end
