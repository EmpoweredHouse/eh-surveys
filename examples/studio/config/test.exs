import Config

# The endpoint is started but accepts no connections in the test environment:
# `Phoenix.LiveViewTest` drives the LiveViews through the endpoint's own module
# without a socket. The authoring half's tests call the router as a plug for
# the same reason — `examples/headless` is where a real socket is proved.
config :studio, StudioWeb.Endpoint, server: false

config :logger, level: :warning
