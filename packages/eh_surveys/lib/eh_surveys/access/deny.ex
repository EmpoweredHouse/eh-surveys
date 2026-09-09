defmodule EhSurveys.Access.Deny do
  @moduledoc """
  Refuses everything. The default, and the only safe one.

  This is what `EhSurveys.Access` falls back to when a host has configured
  nothing, and it is worth shipping as a module rather than leaving as an
  implicit behaviour for two reasons: a host can name it deliberately to say
  "this application authorises nothing yet", and "which adapter is in force"
  has an answer that is a module rather than `nil`.

  There is no way to configure it into permitting something. An adapter that
  could be talked round is not a deny adapter.

  ## Examples

      iex> EhSurveys.Access.Deny.authorize({:open_draft, "intake"}, :anything)
      {:error, :denied}

  """

  @behaviour EhSurveys.Access

  @impl EhSurveys.Access
  def authorize(_action, _context), do: {:error, :denied}
end
