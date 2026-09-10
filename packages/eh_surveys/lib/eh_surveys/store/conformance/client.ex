defmodule EhSurveys.Store.Conformance.Client do
  @moduledoc """
  The `EhSurveys.Timestamp.Client` the conformance suite configures so that a
  `:timestamped` definition can be published.

  It answers `{:error, :not_requested}` and is never called, which is the
  honest shape for it: what `EhSurveys.Store.Conformance` checks is that a
  store **stores** a timestamp and answers for one, and obtaining a token is
  `EhSurveys.Tsa`'s in the optional package. A suite that reached an authority
  would be a store contract that needed a network.

  It ships beside `EhSurveys.Store.Conformance.HostType` for the same reason
  that does: a host running the suite against its own store needs it, and a
  double that only existed in this library's own tests would not be there.
  """

  @behaviour EhSurveys.Timestamp.Client

  @doc """
  Refuses, always.

  `EhSurveys.Definition.publish/2` checks that the configured client
  *implements* this behaviour and never calls it, which is the whole reason a
  publication-time gate can exist at all.
  """
  @impl EhSurveys.Timestamp.Client
  def request(_der, _opts), do: {:error, :not_requested}
end
