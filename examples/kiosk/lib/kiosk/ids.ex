defmodule Kiosk.Ids do
  @moduledoc """
  Identifiers, which the library mints none of.

  A draft on a kiosk is reachable by whoever walks up to the kiosk, so the id
  is not the security boundary it is on a public link — but it is still the
  host's to choose, and there is no reason for it to be guessable.
  """

  @doc "A fresh, unguessable identifier."
  @spec mint() :: String.t()
  def mint, do: Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
end
