defmodule EhSurveys.Web.MountTest do
  @moduledoc """
  The mount this package's own documentation shows, compiled.

  Every other test here mounts with `Router.call(conn, Router.init(opts))`,
  which is the right shape for a test and is **not** the shape a host writes.
  `Plug.Router`'s `forward/2` calls the target's `init/1` at compile time and
  stores the result in a module attribute, so an option that `init/1` returns
  and that cannot be escaped into one — an anonymous function, for instance —
  makes the host's module fail to compile with a message about the attribute
  rather than about the option.

  That is exactly what happened: `EhSurveys.Web.Options.validate!/1` defaulted
  `:context` to `& &1`, and the four-line `forward` in this package's
  `@moduledoc` raised at compile time in any plain `Plug.Router`. The default
  is a named capture now, and this file is the thing that would have noticed.
  It is a compile-time assertion first and a test second: if the mount breaks
  again, this file does not compile.
  """
  use ExUnit.Case, async: true

  import Plug.Test

  defmodule Ids do
    @moduledoc false
    def mint, do: "id_#{System.unique_integer([:positive])}"
  end

  defmodule Host do
    @moduledoc false
    use Plug.Router

    plug(:match)
    plug(:dispatch)

    forward("/surveys",
      to: EhSurveys.Web.Router,
      init_opts: [
        store: EhSurveys.MemoryStore,
        draft_store: EhSurveys.MemoryStore,
        channel: "web",
        ttl: {:hours, 2},
        mint_id: {EhSurveys.Web.MountTest.Ids, :mint, []}
      ]
    )

    match _ do
      send_resp(conn, 404, "not the host's route")
    end
  end

  test "a host mounts the router with Plug.Router's compile-time forward" do
    assert function_exported?(Host, :call, 2)
  end

  test "and a request reaches it, refused because nothing configured :access" do
    conn = Host.call(conn(:get, "/surveys/fills/anything"), Host.init([]))

    assert conn.status == 403
  end

  test "a path the host did not forward is the host's own 404" do
    conn = Host.call(conn(:get, "/elsewhere"), Host.init([]))

    assert {conn.status, conn.resp_body} == {404, "not the host's route"}
  end
end
