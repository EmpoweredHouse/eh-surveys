# The schema is installed once, here, because every test in this example talks
# to the same endpoint on the same port and therefore to the same store. That
# is also why the suite is not `async`.
Headless.Schema.install()

ExUnit.start()
