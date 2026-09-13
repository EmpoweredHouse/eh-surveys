defmodule EhSurveys.MemoryStore.Delegating do
  @moduledoc false
  # Every `EhSurveys.Store` callback, answered by `EhSurveys.MemoryStore` and
  # overridable. A mock exists to bend one answer, and before this it paid for
  # that by writing out the other eighteen: three mocks, fifty-odd delegations,
  # and a callback added to the behaviour broke all three at once
  # (`docs/traps.md` 40).
  #
  # The list is read from the behaviour rather than written here, which is the
  # whole point. A twentieth callback reaches every mock without this file
  # being edited either, and a mock that wants to bend it still says so.
  #
  # `Code.ensure_loaded!/1` because `behaviour_info/1` needs the module loaded
  # and a macro runs while its caller is compiling — `docs/traps.md` 24 is the
  # same fact about `function_exported?/3`.

  defmacro __using__(_opts) do
    Code.ensure_loaded!(EhSurveys.Store)

    delegations =
      for {name, arity} <- EhSurveys.Store.behaviour_info(:callbacks) do
        arguments = Macro.generate_arguments(arity, __MODULE__)

        quote do
          @impl EhSurveys.Store
          def unquote(name)(unquote_splicing(arguments)) do
            EhSurveys.MemoryStore.unquote(name)(unquote_splicing(arguments))
          end
        end
      end

    quote do
      unquote_splicing(delegations)
      defoverridable EhSurveys.Store
    end
  end
end
