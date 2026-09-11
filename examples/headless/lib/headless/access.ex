defmodule Headless.Access do
  @moduledoc """
  The host's authorisation, which is a module, a `@behaviour` and a `case`.

  `EhSurveys.Access.authorize/2` asks and the host answers. What it is handed
  as `context` is `term()` and the library never looks inside it — here it is
  the `Plug.Conn`, because `EhSurveys.Web.Router` passes the conn through
  untouched (ADR 0019). So the library carries no notion of identity, no
  session and no token, and this file is the only place in the example that
  knows a bearer token exists.

  ## Three parties, and the narrowest yes each of them needs

  | token | may | may not |
  |---|---|---|
  | `respondent` | open, continue and complete a fill, in the north branch | read anything back |
  | `clerk_north` | read and export the north branch's records | author, correct or erase |
  | `clerk_south` | the same, for the south branch | see a north record at all |
  | *anything else* | nothing | everything |

  The third row is the one worth running. A clerk reading a record from the
  other branch gets `404` and not `403`, because "it exists, but not for you"
  discloses that it exists. That is `EhSurveys.Store.Filters`' rule, applied to
  a scope this file put on the grant.

  ## It fails closed, and the last clause is how

  The catch-all refuses. An action added to `EhSurveys.Access` in a later
  release is therefore refused here on the day it is added, rather than on the
  day somebody remembers this file — which is the same allow-list discipline
  `EhSurveys.Access.Public` keeps and for the same reason.

  ## Authoring is deliberately not a token

  The demo creates and publishes a definition through the API, so something has
  to be allowed to. `author` is that token and it exists in the example only:
  a real host puts a form builder behind its own staff authentication, and a
  bearer string in a source file is not authentication.
  """

  @behaviour EhSurveys.Access

  alias EhSurveys.Grant

  @north %{"branch" => "north"}
  @south %{"branch" => "south"}

  @doc """
  Answers one question about one action, for whoever the conn says is asking.

  `{:ok, grant}` carries the attribution and the scope the action runs under.
  `{:error, reason}` is the host's own term, and the library never reads it —
  `EhSurveys.Web.Router` turns any refusal into a bare `403`, because a reason
  a host wrote for itself is not a reason it meant a client to see.
  """
  @impl EhSurveys.Access
  def authorize(action, conn) do
    case {action, bearer(conn)} do
      {{fill, _reference}, "respondent"}
      when fill in [:open_draft, :continue_draft, :complete] ->
        grant("respondent_link", @north)

      {{read, _reference}, "clerk_north"} when read in [:read, :export_evidence] ->
        grant("staff_badge", @north)

      {{read, _reference}, "clerk_south"} when read in [:read, :export_evidence] ->
        grant("staff_badge", @south)

      {{authoring, _reference}, "author"}
      when authoring in [:create_definition, :edit_definition, :publish_definition] ->
        grant("staff_badge", nil)

      {_action, _token} ->
        {:error, :no}
    end
  end

  @doc "The demo's three tokens, so that the client and this file agree."
  @spec tokens() :: [String.t()]
  def tokens, do: ["author", "respondent", "clerk_north", "clerk_south"]

  defp grant(identity_method, scope) do
    Grant.new(identity_method: identity_method, scope: scope)
  end

  # `Plug.Conn.get_req_header/2` rather than a map lookup: a header may appear
  # more than once, and taking the first of a list is a decision rather than an
  # accident.
  defp bearer(%Plug.Conn{} = conn) do
    case Plug.Conn.get_req_header(conn, "authorization") do
      ["Bearer " <> token | _rest] -> token
      _absent -> nil
    end
  end

  defp bearer(_context), do: nil
end
