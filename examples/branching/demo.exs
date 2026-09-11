# The one command: `mix demo`, from this directory.
#
# `Branching.run/0` narrates and checks as it goes; a check that does not hold
# raises, so this script exits non-zero rather than printing a story with a
# hole in it. The last line reports how many checks were made, because
# `scripts/examples.sh` requires a floor: an assertion that quietly stopped
# comparing anything looks exactly like a passing one unless something counts.
#
# Everything printed is ASCII. A gate that greps for a line must not depend on
# the runner's IO encoding, and `LANG` unset makes `IO.puts` escape anything
# outside latin1 — so a marker with an em-dash in it says something different
# on a developer's machine than it does on the runner.
checks = Branching.run()

IO.puts("")
Enum.each(Enum.reverse(checks), &IO.puts("  ok  #{&1}"))
IO.puts("")
IO.puts("ok - #{length(checks)} checks")
