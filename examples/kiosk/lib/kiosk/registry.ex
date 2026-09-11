defmodule Kiosk.Registry do
  @moduledoc """
  One session per device, addressed by `device_ref`.

  A `Registry` and four functions. It is here rather than in the library
  because a registry keyed on `device_ref` is a decision about one medium:
  `canon-v1` §6.1 records *which device a form was presented on* and §6.2.3
  gives that field no semantics at all — recording the medium is not operating
  it, and ADR 0016 says the drift was never the field but the library driving
  the device.
  """

  @doc "The `:via` tuple a session registers itself with."
  @spec via(String.t()) :: {:via, Registry, {__MODULE__, String.t()}}
  def via(device_ref), do: {:via, Registry, {__MODULE__, device_ref}}

  @doc "The session for a device, or `nil`."
  @spec whereis(String.t()) :: pid() | nil
  def whereis(device_ref) do
    case Registry.lookup(__MODULE__, device_ref) do
      [{pid, _value}] -> pid
      [] -> nil
    end
  end

  @doc """
  Waits until a device has no session, and answers `:ok` when it has none.

  A device stops having a session slightly **after** its process dies. A
  `Registry` unregisters on the monitor message it receives once the process is
  gone, so `whereis/1` can answer with a dead pid for a moment, and a loop that
  re-attaches the instant it sees a crash is told the device is already busy.

  This is the sort of thing a host has to know and a library cannot decide for
  it, which is why it is four lines here rather than a callback somewhere.
  """
  @spec await_gone(String.t(), timeout()) :: :ok | {:error, :still_there}
  def await_gone(device_ref, timeout \\ 1_000) do
    await_gone(device_ref, timeout, System.monotonic_time(:millisecond))
  end

  defp await_gone(device_ref, timeout, started) do
    cond do
      whereis(device_ref) == nil -> :ok
      System.monotonic_time(:millisecond) - started > timeout -> {:error, :still_there}
      true -> Process.sleep(5) && await_gone(device_ref, timeout, started)
    end
  end

  @doc "Every device with a session open, which is what an estate dashboard reads."
  @spec devices() :: [String.t()]
  def devices do
    Registry.select(__MODULE__, [{{:"$1", :_, :_}, [], [:"$1"]}])
  end
end
