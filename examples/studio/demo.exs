# The one command: `mix demo`, from this directory.
#
# `Studio.run/0` narrates and checks as it goes; a check that does not hold
# raises, so this script exits non-zero rather than printing a story with a
# hole in it. The last line reports how many checks were made, because
# `scripts/examples.sh` requires a floor: an assertion that quietly stopped
# comparing anything looks exactly like a passing one unless something counts.
#
# Everything printed is ASCII. A gate that greps for a line must not depend on
# the runner's IO encoding.
checks = Studio.run()

IO.puts("")
Enum.each(Enum.reverse(checks), &IO.puts("  ok  #{&1}"))
IO.puts("")
IO.puts("ok - #{length(checks)} checks")
