# The conformance corpus is excluded from the default run because it is red on
# purpose until the implementation milestones land. `mix test --only conformance`
# runs it; CI asserts it is red, and for the right reason.
#
# M11 removes this exclusion: once the Elixir canonicaliser passes the corpus,
# the corpus belongs in every run.
ExUnit.configure(exclude: [:conformance])
ExUnit.start()
