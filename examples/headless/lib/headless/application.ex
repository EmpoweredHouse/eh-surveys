defmodule Headless.Application do
  @moduledoc """
  Everything this example starts, which is everything the library does not.

  `docs/design.md` §5: the library starts nothing, owns no pool and adds
  `EhSurveys.Supervisor` to nobody's tree. A Repo, a connection pool, an HTTP
  acceptor and the TLS, logging and rate limiting in front of it are the host's,
  and they are configured in one place — this file — rather than in two.

  `EhSurveys.Web.Router` is mounted inside `Headless.Endpoint`, which is an
  ordinary `Plug.Router` this example owns. That is the whole of ADR 0019: the
  package is a router and not a server, so it goes inside your endpoint instead
  of replacing it.
  """

  use Application

  @doc false
  @impl Application
  def start(_type, _args) do
    # `Headless.Form.kinds/0` names this host's classifications, and a module
    # attribute only creates its atoms when the module loads. Naming it here
    # means they exist from boot rather than from whenever something happens to
    # call that module first — a read that rebuilds a stored definition needs
    # them as much as the write that stored it did.
    _kinds = Headless.Form.kinds()

    Supervisor.start_link(
      [
        Headless.Repo,
        {Bandit, plug: Headless.Endpoint, scheme: :http, port: port(), startup_log: false}
      ],
      strategy: :one_for_one,
      name: Headless.Supervisor
    )
  end

  @doc """
  The port the endpoint listens on: `HEADLESS_PORT`, or 4040.
  """
  @spec port() :: pos_integer()
  def port do
    case System.get_env("HEADLESS_PORT") do
      nil -> 4040
      value -> String.to_integer(value)
    end
  end

  @doc "Where the endpoint answers, which is what the client talks to."
  @spec base_url() :: String.t()
  def base_url, do: "http://127.0.0.1:#{port()}/surveys"
end
