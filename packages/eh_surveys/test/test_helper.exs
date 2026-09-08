# Both halves of the conformance corpus run in every `mix test`. The canon half
# has been green since `M11` and the flow half since `M13`, so there is nothing
# left to exclude: a corpus that only runs when somebody asks for it stops
# defending the thing it was written to defend.
#
# `mix test --only conformance` still selects just the corpus, and
# `scripts/conformance.sh` uses `--only canon` and `--only flow` to assert each
# half separately.
ExUnit.start()
