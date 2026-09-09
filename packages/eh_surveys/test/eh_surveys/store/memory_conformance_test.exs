defmodule EhSurveys.MemoryStoreConformanceTest do
  @moduledoc """
  The shared contract suite, run against the in-memory adapter.

  This is the half of `EhSurveys.Store.Conformance` that needs no database, and
  it is what keeps the core's own suite free of the optional package:
  `scripts/core-only.sh` runs it with nothing installed.
  """

  use EhSurveys.Store.Conformance,
    store: EhSurveys.MemoryStore,
    draft_store: EhSurveys.MemoryStore

  setup do
    {:ok, table} = EhSurveys.MemoryStore.start_link()
    %{store_opts: [table: table]}
  end
end
