defmodule Headless.Repo do
  @moduledoc """
  The host's Repo. `eh_surveys_postgres` has none and starts none.

  ADR 0025: Ecto is a driver, not a schema layer. The optional package holds
  the SQL and the transactions and takes the Repo as an option on every call,
  so this example owns the connection, the pool and the URL — and a host with
  two databases can point two calls at two Repos without telling the library.
  """

  use Ecto.Repo, otp_app: :headless, adapter: Ecto.Adapters.Postgres
end
