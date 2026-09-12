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
  themselves — `EhSurveys.Timestamp.Client` for the timestamp client, the
  qualified signer as a documented seam. Nothing here calls them: this module
  asks whether a value is present (`configured?/2`) and whether it satisfies
  the contract this library names for that key (`usable?/2`), and calling one
  is `EhSurveys.Tsa`'s.
  """

  alias EhSurveys.Timestamp.Client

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

  @doc """
  Whether a key has a value **and** that value satisfies the contract this
  library names for it.

  The two questions are separate because the two answers are: a key with no
  value is a level this host has not bought, and a key holding something that
  is not what the key is for is a misconfiguration.
  `EhSurveys.Definition.publish/2` refuses on either and says which, because
  "configure it" and "that is not a client" send a reader to different files.

  Only `:timestamp_client` has a contract to check — `EhSurveys.Timestamp.Client`,
  which `M30` named. `:access` is checked where it is used, because
  `EhSurveys.Access` has to fail closed on an adapter that misbehaves at
  runtime rather than only on one that was the wrong shape at publication; and
  `:qualified_signer` names no behaviour yet, so there is nothing to check and
  this says so by answering the same as `configured?/2` rather than by
  pretending.

  **That honesty was not enough on its own, and `M45` is why.** Answering
  truthfully here meant any module at all satisfied the key, so a definition
  published at `:qualified` and every completed fill sealed a record claiming a
  level nothing had delivered — inside the signed payload, where `canon-v1`
  §6.2 freezes it. `EhSurveys.Definition.publish/2` now refuses `:qualified`
  outright and never reaches this key for it. The key is kept because it still
  describes what the level would need if somebody built one; it is a seam
  publication declines to cross, not a switch. `docs/adr/0039`.

  ## Examples

      iex> EhSurveys.Config.usable?(EhSurveys.Config.resolve([]), :timestamp_client)
      false

      iex> config = EhSurveys.Config.resolve(timestamp_client: 42)
      iex> {EhSurveys.Config.configured?(config, :timestamp_client),
      ...>  EhSurveys.Config.usable?(config, :timestamp_client)}
      {true, false}

      iex> config = EhSurveys.Config.resolve(qualified_signer: MyApp.Signer)
      iex> EhSurveys.Config.usable?(config, :qualified_signer)
      true

  """
  @spec usable?(t(), atom()) :: boolean()
  def usable?(%__MODULE__{} = config, key) when key in @keys do
    configured?(config, key) and satisfies_contract?(key, Map.fetch!(config, key))
  end

  @doc """
  The behaviour this library requires of a key's value, or `:none`.

  Named rather than inlined so that a reader asking "what must my
  `:timestamp_client` be?" gets an answer from the module that owns the key.

  ## Examples

      iex> EhSurveys.Config.contract(:timestamp_client)
      {:ok, EhSurveys.Timestamp.Client}

      iex> EhSurveys.Config.contract(:qualified_signer)
      :none

  """
  @spec contract(atom()) :: {:ok, module()} | :none
  def contract(:timestamp_client), do: {:ok, Client}
  def contract(key) when key in @keys, do: :none

  # A static call rather than a dispatch through `contract/1`'s answer. The
  # module named there is a `module()` to Dialyzer, so calling a function on it
  # would be a call it cannot range-check — and a check that cannot be
  # type-checked is the wrong shape for the one gate standing between a
  # misconfigured client and a record that is owed a token.
  defp satisfies_contract?(:timestamp_client, value), do: Client.implemented_by?(value)
  defp satisfies_contract?(_key, _value), do: true

  defp from_env(key), do: Application.get_env(:eh_surveys, key)
end
