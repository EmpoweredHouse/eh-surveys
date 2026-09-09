defmodule EhSurveys.Postgres.StoreConformanceTest do
  @moduledoc """
  The shared contract suite, run against the PostgreSQL adapter.

  The same module runs against the core's in-memory adapter, which shares no
  code with this one. A property both satisfy is the behaviour's; a property
  only this one satisfies would be PostgreSQL's.
  """

  use EhSurveys.Store.Conformance,
    store: EhSurveys.Postgres.Store,
    draft_store: EhSurveys.Postgres.Store,
    invitation_store: EhSurveys.Postgres.Store

  setup do
    prefix = EhSurveys.Postgres.TestSchema.setup(&on_exit/1)

    %{store_opts: [repo: EhSurveys.Postgres.TestRepo, prefix: prefix]}
  end
end
