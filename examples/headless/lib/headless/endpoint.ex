defmodule Headless.Endpoint do
  @moduledoc """
  The host's endpoint, with the library's router forwarded into it.

  ADR 0019: `eh_surveys_web` is one `Plug` a host mounts, not a server. Nothing
  in it starts an acceptor, a socket or a pool, which is why this file exists
  and why the TLS, the logging and the rate limiting a real host would put
  above `forward/2` stay in one place rather than two.

  A Phoenix host writes the same `forward` in its own router and nothing else
  changes. There is no framework in the package's name because there is no
  framework in the package.

  ## The options are the seam

  `:store` and `:draft_store` are the implementations; `:repo` and `:prefix`
  are not the library's vocabulary at all and travel through to the store
  untouched; `:channel` is written into every record this router produces
  (`canon-v1` §6.2.1) and is never defaulted, because `"http"` would be the
  package guessing what a host calls its own front end.

  `:mint_id` is required because **the library mints no identifiers** —
  `Headless.Ids` says what that is protecting. Authorisation is not here at
  all: `EhSurveys.Config` resolves `:access` from the application environment,
  which `config/config.exs` sets, and the conn reaches
  `EhSurveys.Access.authorize/2` as an opaque `context` the library never
  inspects.
  """

  use Plug.Router

  plug(:match)
  plug(:dispatch)

  forward("/surveys",
    to: EhSurveys.Web.Router,
    init_opts: [
      store: EhSurveys.Postgres.Store,
      draft_store: EhSurveys.Postgres.Store,
      channel: "http",
      mint_id: {Headless.Ids, :mint, []},
      ttl: {:hours, 4},
      repo: Headless.Repo,
      prefix: Headless.Schema.prefix()
    ]
  )

  match _ do
    send_resp(conn, 404, ~s({"error":"no_route_in_this_example"}))
  end
end
