defmodule EhSurveys.ConfigTest do
  # Not async: one test writes the application environment, which is global.
  # That is precisely the state `%Config{}` exists to keep out of the call graph.
  use ExUnit.Case, async: false

  alias EhSurveys.Config

  doctest Config

  # A client that satisfies the behaviour and is never called: `publish/2`
  # checks that the configured module *is* a client (`EhSurveys.Config.usable?/2`),
  # so an empty module no longer passes the gate — which is the point of it.
  defmodule FakeTimestampClient do
    @moduledoc false
    @behaviour EhSurveys.Timestamp.Client

    @impl EhSurveys.Timestamp.Client
    def request(_der, _opts), do: {:error, :not_this_test}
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

  describe "usable?/2 and contract/1" do
    test "a key with a contract needs its value to satisfy it, not merely to exist" do
      config = Config.resolve(timestamp_client: 42)

      assert Config.configured?(config, :timestamp_client)
      refute Config.usable?(config, :timestamp_client)
    end

    test "a client that implements the behaviour is usable" do
      config = Config.resolve(timestamp_client: FakeTimestampClient)

      assert Config.usable?(config, :timestamp_client)
    end

    test "an unconfigured key is not usable either, so one check can front both" do
      refute Config.usable?(Config.resolve(), :timestamp_client)
      refute Config.usable?(Config.resolve(), :access)
    end

    test "a key this library names no contract for is usable once it has a value" do
      # `:qualified_signer` is a documented seam and `:access` is checked where
      # it is used, so neither has a shape to check at publication.
      assert Config.usable?(Config.resolve(qualified_signer: 42), :qualified_signer)
      assert Config.usable?(Config.resolve(access: 42), :access)
    end

    test "the contract is answerable without reading a private function" do
      assert Config.contract(:timestamp_client) == {:ok, EhSurveys.Timestamp.Client}
      assert Config.contract(:access) == :none
      assert Config.contract(:qualified_signer) == :none
    end

    test "both refuse a key the library does not read" do
      assert_raise FunctionClauseError, fn ->
        Config.usable?(Config.resolve(), :timestamp_clientt)
      end

      assert_raise FunctionClauseError, fn -> Config.contract(:timestamp_clientt) end
    end
  end
end
