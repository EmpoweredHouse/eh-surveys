defmodule Kiosk.Repo do
  @moduledoc """
  The host's Repo. `eh_surveys_postgres` has none and starts none (ADR 0025).
  """

  use Ecto.Repo, otp_app: :kiosk, adapter: Ecto.Adapters.Postgres
end
