defmodule EhSurveys.Config do
  @moduledoc """
  Configuration, resolved once into a struct and passed explicitly.

  Two reasons it is a struct rather than `Application.get_env/2` calls spread
  across the call graph: it is testable without touching global state, and two
  configurations can coexist in one virtual machine — which a multi-tenant host
  and this test suite both need.

  Every key is optional and every default is `nil`, because the library's free
  levels need nothing configured. A `nil` key is not a broken configuration; it
  is a level this host has not bought. What it must never do is fail late, so
  `EhSurveys.Definition.publish/2` checks the keys a declared level needs at
  publication and refuses there.

      config :eh_surveys,
        access: MyApp.SurveyAccess,
        timestamp_client: MyApp.Timestamps

  `:access` is the one key whose absence is not merely a level this host has
  not bought: with nothing configured, `EhSurveys.Access` refuses every action.
  That is the deny-by-default of `docs/design.md` §3, and it is why `nil` here
  means "no", never "yes".

  The other values are modules implementing behaviours that land with the levels
  themselves — the timestamp client in `M30`, the qualified signer as a
  documented seam. Nothing here calls them; this module only asks whether they
  are present.
  """

  @keys [:access, :timestamp_client, :qualified_signer]

  defstruct access: nil, timestamp_client: nil, qualified_signer: nil

  @type t :: %__MODULE__{
          access: module() | nil,
          timestamp_client: module() | nil,
          qualified_signer: module() | nil
        }

  @doc """
  Every configuration key this library reads.

  ## Examples

      iex> EhSurveys.Config.keys()
      [:access, :timestamp_client, :qualified_signer]

  """
  @spec keys() :: [atom()]
  def keys, do: @keys

  @doc """
  Resolves configuration once, from the application environment, with explicit
  overrides taking precedence.

  Overrides are how a test — or a host running two configurations — supplies
  values without writing to global state. An unknown key raises rather than
  being ignored, because a silently misspelled key would read as "not
  configured" and produce a refusal nobody can explain.

  ## Examples

      iex> EhSurveys.Config.resolve(timestamp_client: MyApp.Timestamps)
      %EhSurveys.Config{
        access: nil,
        timestamp_client: MyApp.Timestamps,
        qualified_signer: nil
      }

  """
  @spec resolve(keyword()) :: t()
  def resolve(overrides \\ []) do
    case Keyword.keys(overrides) -- @keys do
      [] -> :ok
      unknown -> raise ArgumentError, "unknown configuration key(s): #{inspect(unknown)}"
    end

    Enum.reduce(@keys, %__MODULE__{}, fn key, config ->
      Map.put(config, key, Keyword.get_lazy(overrides, key, fn -> from_env(key) end))
    end)
  end

  @doc """
  Whether a key has a value.

  ## Examples

      iex> EhSurveys.Config.configured?(EhSurveys.Config.resolve([]), :timestamp_client)
      false

      iex> config = EhSurveys.Config.resolve(qualified_signer: MyApp.Signer)
      iex> EhSurveys.Config.configured?(config, :qualified_signer)
      true

  """
  @spec configured?(t(), atom()) :: boolean()
  def configured?(%__MODULE__{} = config, key) when key in @keys do
    not is_nil(Map.fetch!(config, key))
  end

  defp from_env(key), do: Application.get_env(:eh_surveys, key)
end
