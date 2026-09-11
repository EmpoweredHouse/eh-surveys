defmodule StudioWeb.Role do
  @moduledoc """
  Puts this example's role on the conn, which is the whole of its identity.

  `EhSurveys.Web.Router` passes the `Plug.Conn` to
  `EhSurveys.Access.authorize/2` as `context` and never looks inside it, so
  where a host keeps its role is the host's business. This one keeps it in
  `private`, because that is the part of a conn nothing else writes to.

  It is a plug rather than a function on the router so that a second pipeline —
  a respondent-facing API, say — is a second `plug` line and not a second
  router.
  """

  @behaviour Plug

  @doc false
  @impl Plug
  def init(role) when role in [:author, :respondent, :verifier], do: role

  @doc false
  @impl Plug
  def call(conn, :author), do: Plug.Conn.put_private(conn, :studio_role, Studio.Access.author())

  def call(conn, :verifier),
    do: Plug.Conn.put_private(conn, :studio_role, Studio.Access.verifier())

  def call(conn, :respondent) do
    Plug.Conn.put_private(conn, :studio_role, Studio.Access.respondent("anonymous"))
  end
end
