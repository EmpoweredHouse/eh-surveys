defmodule Studio.Ids do
  @moduledoc """
  Identifiers, which the library mints none of.

  A studio hands out fill links, so an identifier here is closer to a
  capability than the kiosk's is: whoever has the string reaches the draft.
  Unguessable, therefore, and the host's to choose — `EhSurveys.Web.Options`
  requires `:mint_id` for exactly this reason rather than defaulting to
  something convenient.
  """

  @doc "A fresh, unguessable identifier."
  @spec mint() :: String.t()
  def mint, do: Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
end
