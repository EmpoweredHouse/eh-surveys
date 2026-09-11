defmodule Studio.Options do
  @moduledoc """
  The options every call into the library carries, in one place.

  `:store` and `:draft_store` are the implementations; `:repo` and `:prefix`
  are not the library's vocabulary at all and travel through to the store
  untouched; `:channel` is written into every record this example produces
  (`canon-v1` §6.2.1) and is never defaulted. `:context` is whatever
  `Studio.Access` will be handed, and the library never reads it.

  It is a module rather than a keyword list in three files because the seam is
  worth seeing once: a host changes its store by changing two lines here.
  """

  @doc "Options for a call made on somebody's behalf."
  @spec for(term()) :: keyword()
  def for(context) do
    [
      store: EhSurveys.Postgres.Store,
      draft_store: EhSurveys.Postgres.Store,
      channel: Studio.Channel,
      repo: Studio.Repo,
      prefix: Studio.Schema.prefix(),
      context: context
    ]
  end

  @doc "Options for a read that names no medium, which a store call does not need."
  @spec store(term()) :: keyword()
  def store(context) do
    __MODULE__.for(context) |> Keyword.delete(:channel)
  end
end
