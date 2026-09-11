defmodule Headless.Ids do
  @moduledoc """
  Identifiers, which the library mints none of.

  `EhSurveys.Web.Options` requires `:mint_id` and refuses to default it, for a
  reason worth repeating where somebody copying this file will read it: with no
  authentication in front of a fill, **the draft's identifier is the only thing
  between one respondent and another's half-finished answers**. A sequential id
  and a curious respondent are enough.

  So: 128 bits from `:crypto.strong_rand_bytes/1`, url-safe, unpadded. A host
  with UUIDv7 or a Snowflake of its own uses that instead — what matters is
  that it is the host's decision and that it is unguessable.
  """

  @doc "A fresh, unguessable identifier."
  @spec mint() :: String.t()
  def mint, do: Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
end
