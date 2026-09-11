defmodule Studio.Application do
  @moduledoc """
  Everything this example starts, which is everything the library does not.

  A Repo and its pool, a `Phoenix.PubSub` and an endpoint. `docs/design.md` §5:
  the library starts nothing, owns no pool and adds `EhSurveys.Supervisor` to
  nobody's tree.

  The endpoint is a Phoenix one **and** it mounts `EhSurveys.Web.Router`, which
  `examples/headless` mounts inside a `Plug.Router`. ADR 0019 says that is the
  same `forward` and nothing else changes; this example is where the second
  half of that sentence is executed rather than asserted.
  """

  use Application

  @doc false
  @impl Application
  def start(_type, _args) do
    # `Studio.Catalogue.kinds/0` names this host's classifications, and a
    # module attribute only creates its atoms when the module loads. Naming
    # them here means they exist from boot, whatever gets called first.
    _kinds = Studio.Catalogue.kinds()

    Supervisor.start_link(
      [
        Studio.Repo,
        {Phoenix.PubSub, name: Studio.PubSub},
        StudioWeb.Endpoint
      ],
      strategy: :one_for_one,
      name: Studio.Supervisor
    )
  end

  @doc false
  @impl Application
  def config_change(changed, _new, removed) do
    StudioWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  @doc "The port the endpoint listens on: `STUDIO_PORT`, or 4042."
  @spec port() :: pos_integer()
  def port do
    case System.get_env("STUDIO_PORT") do
      nil -> 4042
      value -> String.to_integer(value)
    end
  end

  @doc "Where the library's router answers, which is what `Studio.Client` talks to."
  @spec base_url() :: String.t()
  def base_url, do: "http://127.0.0.1:#{port()}/api/surveys"
end
