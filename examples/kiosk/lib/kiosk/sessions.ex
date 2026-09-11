defmodule Kiosk.Sessions do
  @moduledoc """
  The `DynamicSupervisor` sessions live under, and the two ways one starts.

  `attach/2` opens a fresh fill on a device. `reattach/3` starts a session over
  a draft that already exists, which is what a device does after it has been
  restarted — and what `Kiosk.demo/0` does after killing one on purpose, to
  show that the answers were never in the process to begin with.
  """

  alias Kiosk.Registry
  alias Kiosk.Session

  @doc "Opens a fill on a device, and refuses a second session for the same one."
  @spec attach(String.t(), map()) :: {:ok, pid()} | {:error, term()}
  def attach(device_ref, context) do
    start(device_ref: device_ref, context: context)
  end

  @doc "Starts a session over a draft that already exists."
  @spec reattach(String.t(), String.t(), map()) :: {:ok, pid()} | {:error, term()}
  def reattach(device_ref, draft_id, context) do
    start(device_ref: device_ref, draft_id: draft_id, context: context)
  end

  @doc """
  Stops a device's session without completing its fill, leaving the draft.

  Waits for the registry to let go of the device, because `terminate_child/2`
  returns before it has: an immediate `attach/2` after a `detach/1` would
  otherwise be told the device is still busy.
  """
  @spec detach(String.t()) :: :ok | {:error, :still_there}
  def detach(device_ref) do
    case Registry.whereis(device_ref) do
      nil ->
        :ok

      pid ->
        _terminated = DynamicSupervisor.terminate_child(__MODULE__, pid)
        Registry.await_gone(device_ref)
    end
  end

  defp start(opts) do
    DynamicSupervisor.start_child(__MODULE__, {Session, opts})
  end
end
