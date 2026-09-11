import Config

# The endpoint is started but accepts no connections in the test environment:
# `Phoenix.LiveViewTest` drives the LiveView through the endpoint's own module
# without a socket, which is what "headless" means here — no browser, no
# bundler, nothing downloaded.
config :kiosk, KioskWeb.Endpoint, server: false

# The endpoint and the Repo both narrate at :debug, and this example's tests
# are read when something is wrong rather than when it is right.
config :logger, level: :warning
