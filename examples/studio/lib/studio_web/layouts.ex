defmodule StudioWeb.Layouts do
  @moduledoc """
  The page around the screens, and the three scripts that make them live.

  None of this comes from the library, and that is the arrangement rather than
  an omission: `docs/design.md` §4 promises a frontend contract of **data** —
  "no markup, no CSS classes, no framework assumptions" — so the markup, the
  classes and the framework are all here, in an example, where they carry no
  compatibility promise and can be deleted.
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
        <title>Studio</title>
        <style>
          :root {
            --ink: #1b1d21; --muted: #6a6f78; --line: #dcdfe4;
            --bg: #fbfbfc; --card: #ffffff; --accent: #2a5bd7; --on-accent: #ffffff;
            --warn: #8a5a00; --bad: #b3261e; --radius: 10px;
          }
          @media (prefers-color-scheme: dark) {
            :root {
              --ink: #e7e9ec; --muted: #9aa1ab; --line: #343840;
              --bg: #14161a; --card: #1b1e23; --accent: #7aa2f7;
              /* The dark theme's accent is a **light** blue, so white on it is
                 2.52:1 — below the 4.5:1 a reader needs. The page's own dark
                 ground gives 7.19:1 on the same fill. Measured rather than
                 eyeballed; the light theme keeps white, which is 5.87:1.
                 Computed rather than remembered since M50: every text pair in
                 this block goes through scripts/contrast-check.py, which
                 scripts/examples.sh runs. */
              --on-accent: #14161a;
              --warn: #d9a441; --bad: #f2857c;
            }
          }
          * { box-sizing: border-box; }
          body {
            font: 16px/1.6 system-ui, -apple-system, "Segoe UI", sans-serif;
            color: var(--ink); background: var(--bg);
            margin: 0 auto; max-width: 44rem; padding: 2.5rem 1.25rem 6rem;
          }
          h1 { font-size: 1.5rem; letter-spacing: -0.01em; margin: 0 0 0.25rem; }
          h2 { font-size: 1.05rem; margin: 0 0 0.25rem; }
          main > .hint { margin-top: 0; }
          .hint { color: var(--muted); font-size: 0.9rem; }
          .error { color: var(--bad); font-size: 0.9rem; margin: 0.4rem 0 0; }
          .warn { color: var(--warn); font-size: 0.9rem; }

          section { margin: 1.75rem 0 1rem; padding-top: 1.25rem; border-top: 1px solid var(--line); }

          fieldset {
            background: var(--card); border: 1px solid var(--line);
            border-radius: var(--radius); margin: 0 0 0.9rem; padding: 1.1rem 1.2rem;
          }
          legend { font-weight: 600; padding: 0 0.4rem; }
          fieldset > p:first-of-type { margin-top: 0; }

          label { display: flex; align-items: center; gap: 0.5rem; margin: 0.35rem 0; cursor: pointer; }
          input[type="radio"], input[type="checkbox"] { width: 1rem; height: 1rem; accent-color: var(--accent); }

          input[type="text"], input[type="number"], input[type="date"],
          input[type="time"], select, textarea {
            font: inherit; color: inherit; background: var(--bg);
            border: 1px solid var(--line); border-radius: 8px;
            padding: 0.5rem 0.6rem; width: 100%; max-width: 22rem; margin: 0.2rem 0 0.6rem;
          }
          textarea { max-width: 100%; resize: vertical; }
          :focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }

          button {
            font: inherit; font-weight: 500; cursor: pointer;
            color: var(--ink); background: var(--card);
            border: 1px solid var(--line); border-radius: 8px;
            padding: 0.45rem 0.9rem; margin: 0.15rem 0.35rem 0.15rem 0;
          }
          button:hover { border-color: var(--accent); color: var(--accent); }
          /* A decline the page is holding, not yet submitted. It reads as
             chosen rather than as disabled, because it is still a live control:
             pressing it again releases it. */
          button[aria-pressed="true"] {
            background: var(--accent);
            border-color: var(--accent);
            color: var(--on-accent);
          }
          button[aria-pressed="true"]:hover { color: var(--on-accent); filter: brightness(1.08); }
          button[type="submit"] {
            background: var(--accent); border-color: var(--accent); color: var(--on-accent);
          }
          button[type="submit"]:hover { filter: brightness(1.08); color: var(--on-accent); }

          table { border-collapse: collapse; width: 100%; margin: 0.4rem 0 0.8rem; }
          th, td { border: 1px solid var(--line); padding: 0.45rem 0.6rem; text-align: left; }
          thead th { background: var(--bg); font-weight: 600; font-size: 0.9rem; }
          tbody th { font-weight: 500; }
          td { text-align: center; }
          td input[type="radio"] { margin: 0; }

          ol.ranking { margin: 0.3rem 0 0.8rem; padding-left: 1.4rem; }
          ol.ranking li { margin: 0.3rem 0; }
          ol.ranking select { max-width: 18rem; }

          canvas {
            border: 1px dashed var(--line); border-radius: var(--radius);
            background: var(--card); touch-action: none; width: 100%; height: 11rem;
            display: block; margin: 0.4rem 0;
          }
          svg { background: var(--card); border: 1px solid var(--line); border-radius: 8px; margin: 0.4rem 0.6rem 0.4rem 0; }
          code { font-size: 0.85rem; word-break: break-all; color: var(--muted); }
          a { color: var(--accent); }
          p.actions { margin: 1.4rem 0 0; }
          p.actions button { padding: 0.55rem 1.4rem; font-size: 1rem; }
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
