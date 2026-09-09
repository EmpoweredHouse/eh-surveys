defmodule EhSurveys.Web.TestAccess do
  @moduledoc false
  # Three adapters, and the first of them is the one that matters: it reads its
  # context, which is the `Plug.Conn` the router handed over, and takes the
  # actor out of a header the way a host's own authentication would.
  #
  # `EhSurveys.Access` never inspects a context and this package never builds
  # one. Between them that means a header, a session, a signed token or an
  # actor struct are all the same to everything in this repository — which is
  # the claim ADR 0019 makes and this is where it is tested.

  defmodule Header do
    @moduledoc false
    @behaviour EhSurveys.Access

    alias EhSurveys.Grant

    @impl EhSurveys.Access
    def authorize({action, _reference}, %Plug.Conn{} = conn) do
      case Plug.Conn.get_req_header(conn, "x-actor") do
        ["author"] -> Grant.new(identity_method: "staff_sso", operator_ref: "staff_7")
        ["subject"] -> subject(action)
        _nobody -> {:error, :no_actor}
      end
    end

    def authorize({_action, _reference}, other), do: {:error, {:not_a_conn, other}}

    defp subject(action) when action in [:open_draft, :continue_draft, :complete, :correct] do
      Grant.new(identity_method: "portal_login", subject_ref: "u_3")
    end

    defp subject(action), do: {:error, {:not_an_author, action}}
  end

  defmodule Everything do
    @moduledoc false
    @behaviour EhSurveys.Access

    alias EhSurveys.Grant

    @impl EhSurveys.Access
    def authorize({_action, _reference}, _context) do
      Grant.new(identity_method: "staff_sso", operator_ref: "staff_7")
    end
  end

  defmodule Assigns do
    @moduledoc false
    @behaviour EhSurveys.Access

    alias EhSurveys.Grant

    # For the host that supplies its own `:context` function: what arrives is
    # whatever that function returned, and no conn ever reaches here.
    @impl EhSurveys.Access
    def authorize({_action, _reference}, %{actor: actor}) do
      Grant.new(identity_method: "staff_sso", operator_ref: actor)
    end

    def authorize({_action, _reference}, _context), do: {:error, :no_actor}
  end
end
