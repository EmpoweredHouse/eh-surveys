# The canon half of the conformance corpus runs in every `mix test`: M11
# implemented the encoder and all 53 canon vectors pass, so excluding them
# would mean the corpus stopped defending the encoding the day it started
# working.
#
# The flow half stays excluded until `M13` implements traversal, and
# `scripts/conformance.sh` asserts that it is red for that reason rather than
# for any other. `mix test --only conformance` runs both halves.
ExUnit.configure(exclude: [:conformance], include: [:canon])
ExUnit.start()
