defmodule KioskWeb.Layouts do
  @moduledoc """
  The page around the form, and the three scripts that make it live.

  None of this comes from the library, and that is the arrangement rather than
  an omission: `docs/design.md` §4 promises a frontend contract of **data** —
  "no markup, no CSS classes, no framework assumptions" — so the markup, the
  classes and the framework are all here, in an example, where they carry no
  compatibility promise and can be deleted.

  The scripts are served from the dependencies' own `priv/static` by
  `KioskWeb.Endpoint`. `phoenix.js` and `phoenix_live_view.js` are prebuilt
  browser globals, so there is no bundler in this example and nothing is
  downloaded at build time.
  """

  use Phoenix.Component

  @doc "The page shell."
  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="csrf-token" content={Phoenix.Controller.get_csrf_token()} />
        <title>Consent</title>
        <style>
          body { font: 18px/1.5 system-ui, sans-serif; margin: 0 auto; max-width: 40rem; padding: 2rem; }
          fieldset { border: 1px solid #ccc; margin: 0 0 1rem; padding: 1rem; }
          legend { font-weight: 600; }
          .hint { color: #555; font-size: 0.9em; }
          .error { color: #a00; }
          button { font: inherit; padding: 0.6rem 1.2rem; }
          canvas { border: 1px solid #333; touch-action: none; width: 100%; }
        </style>
        <script defer src="/js/phoenix/phoenix.js"></script>
        <script defer src="/js/live_view/phoenix_live_view.js"></script>
        <script defer src="/js/pad.js"></script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end
end
