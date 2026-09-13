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

  ## What is shared with `examples/studio`, and how

  The colour tokens and the dark-mode block are **the studio's, pasted**. Not
  imported, not extracted into a common file: an example is copied rather than
  depended on and may be deleted without ceremony (`docs/adr/0032`), and a
  shared stylesheet would make neither of the two deletable on its own. `M43`
  settled that before any of this was written.

  ## What is deliberately not the studio's, and stays that way

  A kiosk is a tablet at a counter, so the differences below are the medium
  rather than a backlog — which is worth saying because until `M43` nothing
  said it, and an unstated choice reads exactly like an unfinished job:

    * **18px base**, against the studio's 16. Read at arm's length, standing.
    * **Buttons are the primary control.** `Yes`/`No` and each option of a
      `select_one` are buttons here, where the studio draws radios — so they
      carry a 44px minimum touch target and the studio's do not need one.
    * **One question per screen — because `Kiosk.Form` declares no sections**,
      so every page is a single node. The screen itself draws whatever the
      page holds: `asking/1` is the descriptor's questions minus the ones
      already recorded, so a form with a section of three would draw three.
      That is why there is no section card stack and no `Back` here, and why
      `EhSurveys.Fill.page_at/3` exists without this example having a use for
      it.
    * **Eleven field types, not fifteen**, and the rest fall through to a text
      box. `Kiosk.Channel` says which and why. So the studio's rules for
      tables, rankings, selects, textareas, `svg` and links are absent here:
      nothing renders them, and dead CSS in the one file that exists to show a
      host writing its own look would invert the point.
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
          /* The studio's tokens, pasted rather than shared. See the moduledoc. */
          :root {
            --ink: #1b1d21; --muted: #6a6f78; --line: #dcdfe4;
            --bg: #fbfbfc; --card: #ffffff; --accent: #2a5bd7; --on-accent: #ffffff;
            --bad: #b3261e; --radius: 10px;
          }
          @media (prefers-color-scheme: dark) {
            :root {
              --ink: #e7e9ec; --muted: #9aa1ab; --line: #343840;
              --bg: #14161a; --card: #1b1e23; --accent: #7aa2f7;
              /* The dark theme's accent is a **light** blue, so white on it is
                 2.52:1 — below the 4.5:1 a reader needs, and this screen is
                 read at arm's length on a tablet. The page's own dark ground on
                 that fill is 7.19:1; the light theme keeps white, at 5.87:1.
                 M50 stopped these three numbers being a memory: every text pair
                 in this block is computed by scripts/contrast-check.py, which
                 scripts/examples.sh runs. Restoring #ffffff here turns it red
                 on four rules. */
              --on-accent: #14161a;
              --bad: #f2857c;
            }
          }
          * { box-sizing: border-box; }

          /* 18px and 40rem are the medium: a tablet, read standing. */
          body {
            font: 18px/1.5 system-ui, -apple-system, "Segoe UI", sans-serif;
            color: var(--ink); background: var(--bg);
            margin: 0 auto; max-width: 40rem; padding: 2rem;
          }
          h1 { font-size: 1.6rem; letter-spacing: -0.01em; margin: 0 0 0.25rem; }
          h2 { font-size: 1.1rem; margin: 0 0 0.25rem; }
          .hint { color: var(--muted); font-size: 0.9em; }
          .error { color: var(--bad); font-size: 0.9em; margin: 0.4rem 0 0; }
          code { color: var(--muted); word-break: break-all; }

          section { margin: 1.5rem 0 1rem; padding-top: 1.25rem; border-top: 1px solid var(--line); }

          fieldset {
            background: var(--card); border: 1px solid var(--line);
            border-radius: var(--radius); margin: 0 0 1rem; padding: 1.1rem 1.2rem;
          }
          legend { font-weight: 600; padding: 0 0.4rem; }
          fieldset > p:first-of-type { margin-top: 0; }

          input[type="text"] {
            font: inherit; color: inherit; background: var(--bg);
            border: 1px solid var(--line); border-radius: 8px;
            padding: 0.6rem 0.7rem; width: 100%; min-height: 2.75rem;
            margin: 0.2rem 0 0.7rem;
          }
          :focus-visible { outline: 3px solid var(--accent); outline-offset: 2px; }

          /* The primary control on this medium, so the target is a finger's
             rather than a pointer's. `min-height` is a floor of 44px — `rem`
             resolves against the root, which is the browser's 16px, and not
             against the 18px set on `body`. The buttons measure 48px because
             the content and padding already exceed the floor; the floor is
             what keeps a short label from dropping under it. */
          button {
            font: inherit; font-weight: 500; cursor: pointer;
            color: var(--ink); background: var(--card);
            border: 1px solid var(--line); border-radius: 8px;
            padding: 0.6rem 1.2rem; min-height: 2.75rem;
            margin: 0.2rem 0.4rem 0.2rem 0;
          }
          button:hover { border-color: var(--accent); color: var(--accent); }
          /* The way back and the way onward, side by side. */
          p.actions { display: flex; flex-wrap: wrap; gap: 0.6rem; margin-top: 1.4rem; }
          p.actions button { margin: 0; }
          /* A choice the screen is holding and has not recorded — `M49` made
             Yes, No, an option and a decline all say so, and without this rule
             they said it only to a screen reader: `aria-pressed` flipped and
             nothing moved, which reads as a button that does not work. Found by
             somebody pressing Yes and watching nothing happen. */
          button[aria-pressed="true"] {
            background: var(--accent); border-color: var(--accent); color: var(--on-accent);
          }
          button[aria-pressed="true"]:hover { color: var(--on-accent); filter: brightness(1.08); }
          button[type="submit"] {
            background: var(--accent); border-color: var(--accent); color: var(--on-accent);
          }
          button[type="submit"]:hover { filter: brightness(1.08); color: var(--on-accent); }

          canvas {
            border: 1px dashed var(--line); border-radius: var(--radius);
            background: var(--card); touch-action: none; width: 100%; height: 11rem;
            display: block; margin: 0.4rem 0;
          }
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
