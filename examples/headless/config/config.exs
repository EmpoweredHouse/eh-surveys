import Config

# `EhSurveys.Config` resolves once from here, and `:access` is the key whose
# absence is not "a level this host has not bought" but "no": with nothing
# configured, every action is refused. Deny by default, and this line is where
# a reader can see that somebody turned it off on purpose.
config :eh_surveys, access: Headless.Access

config :headless, ecto_repos: [Headless.Repo]
