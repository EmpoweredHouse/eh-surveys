defmodule EhSurveys.CommandTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Command

  doctest Command

  defmodule Deployment do
    @moduledoc false
    @behaviour EhSurveys.Deployment

    @impl EhSurveys.Deployment
    def options, do: [store: EhSurveys.MemoryStore, prefix: "public"]
  end

  defmodule NotAKeywordList do
    @moduledoc false
    def options, do: %{store: EhSurveys.MemoryStore}
  end

  defmodule NoOptions do
    @moduledoc false
    def nothing, do: :nothing
  end

  defmodule NotAList do
    @moduledoc false
    def options, do: :whatever_the_host_had
  end

  defmodule NotAKeyword do
    @moduledoc false
    def options, do: [:store, :prefix]
  end

  describe "options/1" do
    test "reads the host module's option list" do
      assert Command.options(inspect(Deployment)) ==
               {:ok, [store: EhSurveys.MemoryStore, prefix: "public"]}
    end

    test "a module that is not compiled, or does not export options/0" do
      assert {:error, message} = Command.options("NoSuchDeploymentModule")
      assert message =~ "no compiled project module"

      assert {:error, message} = Command.options(inspect(NoOptions))
      assert message =~ "must export options/0"
      assert message =~ "EhSurveys.Deployment"
    end

    test "an options/0 that does not return a keyword list" do
      for module <- [NotAKeywordList, NotAList, NotAKeyword] do
        assert {:error, message} = Command.options(inspect(module))
        assert message =~ "must return a keyword list"
      end
    end

    test "a name that is an existing atom but not a compiled module" do
      # `Module.safe_concat/1` refuses a name no atom exists for, and this is
      # the other half: an atom that exists because something mentioned it, and
      # a module that was never compiled.
      _existing = String.to_atom("Elixir.EhSurveys.CommandTest.Phantom")

      assert {:error, message} = Command.options("EhSurveys.CommandTest.Phantom")
      assert message =~ "no compiled project module"
    end
  end

  describe "describe/1" do
    test "renders a validation error's template with its values" do
      # A message is a template everywhere else so a host translates it in its
      # own domain. A command is the end of the line, and this is where it is
      # rendered — nowhere earlier.
      error = {:validation, [store: {"must be a %{thing}", [thing: "module"]}]}

      assert Command.describe(error) == "the request was refused: store must be a module"
    end

    test "renders a moment as a date rather than as a struct" do
      error =
        {:validation, [retention: {"applies until %{until}", [until: ~U[2031-02-28 09:00:00Z]]}]}

      assert Command.describe(error) =~ "applies until 2031-02-28T09:00:00Z"
    end

    test "the other outcomes" do
      assert Command.describe(:not_found) == "not found"
      assert Command.describe({:conflict, :sealed_record}) == "the store refused: sealed_record"

      assert Command.describe({:unauthorized, {:denied, :nope}}) =~ "authorisation refused"
    end

    test "and anything else is inspected rather than swallowed" do
      # A command is the end of the line: printing a term nobody anticipated is
      # worse than a sentence and better than silence.
      assert Command.describe(:something_new) == ":something_new"
      assert Command.render(:not_an_error) == ":not_an_error"
      assert Command.render({:field, {"is %{n}", [n: 3]}}) == "field is 3"
    end
  end
end
