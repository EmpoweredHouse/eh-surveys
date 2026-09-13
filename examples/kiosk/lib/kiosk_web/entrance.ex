defmodule KioskWeb.Entrance do
  @moduledoc """
  What `/` says, because a kiosk's screen belongs to a **device** and `/` names
  none.

  `KioskWeb.FillLive` is mounted at `/devices/:device_ref` and that is not an
  accident of routing: a session is attached to a device, survives the process
  being killed, and is re-attached by the same device afterwards
  (`Kiosk.Sessions`). A bare `/` has no device to be, so it cannot open a fill
  without inventing one — and inventing a device reference is exactly the sort
  of thing a host must never let an example teach it.

  So this refuses to guess and says what to type instead. It exists because the
  alternative was a bare `Not found`: `examples/kiosk/README.md` gives the right
  address, and the natural thing to type is the host and the port. That is the
  same shape as trap 111, where the instruction was right and the reflex was
  wrong, and `M48` decided a reflex that costs somebody an afternoon is worth a
  line of code rather than a third paragraph.
  """
  use Phoenix.Controller, formats: [:html]

  @example "counter_1"

  @doc false
  def index(conn, _params) do
    html(conn, """
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>kiosk</title>
        <style>
          body {
            font: 16px/1.6 system-ui, sans-serif; margin: 0; padding: 3rem 1.5rem;
            color: #1a1d21; background: #fbfbfc;
          }
          main { max-width: 34rem; margin: 0 auto; }
          code { font-family: ui-monospace, monospace; }
          a { color: #2a5bd7; }
          @media (prefers-color-scheme: dark) {
            body { color: #e6e8eb; background: #14161a; }
            a { color: #7aa2f7; }
          }
        </style>
      </head>
      <body>
        <main>
          <h1>kiosk</h1>
          <p>
            This screen belongs to a <strong>device</strong>, so its address has to name
            one. There is nothing at <code>/</code> to show you.
          </p>
          <p>
            Open <a href="/devices/#{@example}"><code>/devices/#{@example}</code></a>, or
            any other name — the name <em>is</em> the device, and the same one comes back
            to the same fill after the tablet is unplugged.
          </p>
        </main>
      </body>
    </html>
    """)
  end
end
