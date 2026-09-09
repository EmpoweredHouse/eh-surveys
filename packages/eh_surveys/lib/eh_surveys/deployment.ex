defmodule EhSurveys.Deployment do
  @moduledoc """
  Where a `mix` command gets the options this library cannot invent.

  `mix eh_surveys.verify` and `mix eh_surveys.orphans` need a store, and the
  store needs a repo, a schema and possibly host field-type loaders. None of
  those is knowable from a command line: `:loaders` is a list of modules,
  `:references` is a behaviour implementation, and a host with its own store
  has options this library has never heard of.

  So a command takes the name of a **host module** exporting `options/0`,
  exactly as `mix eh_surveys.graph` takes one exporting `definition/0`:

      defmodule MyApp.Surveys do
        @behaviour EhSurveys.Deployment

        @impl true
        def options do
          [
            store: EhSurveys.Postgres.Store,
            references: MyApp.SurveyReferences,
            repo: MyApp.Repo,
            prefix: "public",
            loaders: [MyApp.SurveyTypes]
          ]
        end
      end

      mix eh_surveys.verify MyApp.Surveys

  A host usually has this module already — it is where the option list it
  passes to `EhSurveys.Fill` lives — and if it does not, the module is four
  lines it can read.

  ## It is a seam, not configuration

  Nothing here is read from the application environment and nothing is cached.
  The command calls `options/0` once and passes the result on untouched, which
  keeps the rule design §5 sets for everything else: configuration is resolved
  once and passed explicitly, so two configurations can coexist in one virtual
  machine.

  Flags were the alternative and were rejected: `--repo MyApp.Repo` covers the
  shipped adapter and nothing beyond it, and a command that works for one store
  and not for another is a command that has quietly stopped being about the
  behaviour.
  """

  @doc """
  The option list every call in a command is made with.

  Whatever `EhSurveys.Verification.sweep/1` and `EhSurveys.Orphans.report/1`
  take, plus the implementation's own. It is called once per command run, in
  the host's own application, after `mix compile`.
  """
  @callback options() :: keyword()
end
