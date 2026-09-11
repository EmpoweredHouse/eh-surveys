defmodule Kiosk.Application do
  @moduledoc """
  Everything this example starts, which is everything the library does not.

  A Repo and its pool, a `Registry`, a `DynamicSupervisor` for the sessions, a
  `Phoenix.PubSub` and an endpoint. `docs/design.md` §5: the library starts
  nothing, owns no pool and adds `EhSurveys.Supervisor` to nobody's tree — so
  the whole of this example's supervision is in one file a host can read and
  change.

  The order matters and is ordinary: the Repo before anything that writes, the
  `Registry` before the supervisor whose children register in it.
  """

  use Application

  @doc false
  @impl Application
  def start(_type, _args) do
    # `Kiosk.Form.kinds/0` names this host's classifications, and a module
    # attribute only creates its atoms when the module loads. Naming them here
    # means they exist from boot, whatever gets called first.
    _kinds = Kiosk.Form.kinds()

    Supervisor.start_link(
      [
        Kiosk.Repo,
        {Registry, keys: :unique, name: Kiosk.Registry},
        {DynamicSupervisor, strategy: :one_for_one, name: Kiosk.Sessions},
        {Phoenix.PubSub, name: Kiosk.PubSub},
        KioskWeb.Endpoint
      ],
      strategy: :one_for_one,
      name: Kiosk.Supervisor
    )
  end

  @doc false
  @impl Application
  def config_change(changed, _new, removed) do
    KioskWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
