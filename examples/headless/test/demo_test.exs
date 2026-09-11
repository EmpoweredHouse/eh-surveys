defmodule HeadlessDemoTest do
  @moduledoc """
  The demo, run as a test.

  Its own module, and `async: false`, because `Headless.run/0` reinstalls the
  schema: ExUnit runs synchronous modules one at a time and never interleaves
  two, so this one cannot pull the store out from under `HeadlessTest`.
  """
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  test "runs against the endpoint and makes every check it claims" do
    parent = self()
    _output = capture_io(fn -> send(parent, {:checks, Headless.run()}) end)
    checks = receive do: ({:checks, checks} -> checks)

    assert length(checks) >= 26
    assert Enum.all?(checks, &is_binary/1)
  end

  test "prints only ASCII, because the gate greps its output" do
    output = capture_io(fn -> Headless.run() end)

    assert Enum.all?(String.to_charlist(output), &(&1 < 128))
  end
end
