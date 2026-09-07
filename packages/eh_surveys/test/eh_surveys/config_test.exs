defmodule EhSurveys.ConfigTest do
  # Not async: one test writes the application environment, which is global.
  # That is precisely the state `%Config{}` exists to keep out of the call graph.
  use ExUnit.Case, async: false

  alias EhSurveys.Config

  doctest Config

  defmodule FakeTimestampClient do
    @moduledoc false
  end

  describe "resolve/1" do
    test "defaults every key to nil, because the free levels need nothing" do
      config = Config.resolve()

      for key <- Config.keys() do
        refute Config.configured?(config, key)
      end
    end

    test "an override takes precedence over the application environment" do
      config = Config.resolve(timestamp_client: FakeTimestampClient)

      assert config.timestamp_client == FakeTimestampClient
      assert Config.configured?(config, :timestamp_client)
      refute Config.configured?(config, :qualified_signer)
    end

    test "reads the application environment when there is no override" do
      Application.put_env(:eh_surveys, :qualified_signer, FakeTimestampClient)
      on_exit(fn -> Application.delete_env(:eh_surveys, :qualified_signer) end)

      assert Config.resolve().qualified_signer == FakeTimestampClient
      assert Config.resolve(qualified_signer: nil).qualified_signer == nil
    end

    test "an unknown key raises rather than being ignored" do
      assert_raise ArgumentError, ~r/unknown configuration key/, fn ->
        Config.resolve(timestamp_clientt: FakeTimestampClient)
      end
    end
  end

  describe "configured?/2" do
    test "refuses a key the library does not read" do
      assert_raise FunctionClauseError, fn ->
        Config.configured?(Config.resolve(), :timestamp_clientt)
      end
    end
  end
end
