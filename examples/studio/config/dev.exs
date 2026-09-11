import Config

# `mix demo` narrates itself, and the router logs every request body at
# :debug — which for this example is a fifteen-question definition, twice.
# `:info` keeps the request line, which is what you want when a page misbehaves.
config :logger, level: :info
