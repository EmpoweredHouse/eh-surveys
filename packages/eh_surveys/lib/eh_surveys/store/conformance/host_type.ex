defmodule EhSurveys.Store.Conformance.HostType do
  @moduledoc """
  A field type this library does not know, defined the way a host defines one:
  a struct, a `defimpl`, and a loader.

  It exists because `EhSurveys.Store.Conformance` has to prove that a store
  carries a type the library has never heard of — the whole extensibility claim
  of `docs/design.md` §4 is worth nothing if a definition using a host type
  cannot be stored and read back. Proving that needs a host type, and a suite a
  host runs against its own store has to bring its own.

  It is deliberately the awkward case rather than the easy one: it carries both
  a configuration tail **and** an option group, and its loader declares where
  that group lives, so the option rows, the selection projection and the
  configuration round trip are all exercised by one type. A host type with
  neither — the common case — is strictly easier.

  The name is `conformance_choice`, which no real form would use. A type name
  is stored forever, so a fixture must not be mistakable for something a host
  might want.
  """

  alias EhSurveys.FieldType.Option

  @enforce_keys [:options]

  defstruct options: nil, allow_other: false

  @type t :: %__MODULE__{options: [Option.t()], allow_other: boolean()}

  @doc "The name this type is stored and recorded under."
  @spec name() :: String.t()
  def name, do: "conformance_choice"

  @doc """
  Builds the type from `questions.config`: `options`, and `allow_other`.

  The same shape and the same failure modes a built-in type has, because a host
  type is not a lesser citizen — `EhSurveys.FieldType.Loader` consults the
  built-in names first and then this, and nothing else differs.
  """
  @spec from_config(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def from_config(config) do
    with {:ok, options} <- Option.list(Map.get(config, "options")),
         {:ok, allow_other} <- allow_other(Map.get(config, "allow_other")) do
      {:ok, %__MODULE__{options: options, allow_other: allow_other}}
    end
  end

  defp allow_other(nil), do: {:ok, false}
  defp allow_other(value) when is_boolean(value), do: {:ok, value}

  defp allow_other(_other) do
    {:error, {"%{key} must be true or false", [key: "allow_other"]}}
  end

  defimpl EhSurveys.FieldType do
    alias EhSurveys.FieldType.Config
    alias EhSurveys.FieldType.Option
    alias EhSurveys.Store.Conformance.HostType

    def name(_field), do: HostType.name()
    def solicits_answer?(_field), do: true
    def options(field), do: field.options

    def guard_operators(_field),
      do: %{eq: [:string], ne: [:string], in: [:string], not_in: [:string]}

    def config(field) do
      %{"options" => Config.options(field.options), "allow_other" => field.allow_other}
    end

    def cast(field, value) when is_binary(value) and value != "" do
      if field.allow_other or value in Option.values(field.options) do
        {:ok, value}
      else
        {:error, {"is not one of the options", []}}
      end
    end

    def cast(_field, _raw), do: {:error, {"is not one of the options", []}}

    def canonical_value(_field, value) when is_binary(value), do: value
  end
end

defmodule EhSurveys.Store.Conformance.HostLoader do
  @moduledoc """
  The loader for `EhSurveys.Store.Conformance.HostType`, passed to a store as
  `loaders: [EhSurveys.Store.Conformance.HostLoader]`.

  It implements the optional `option_keys/1` callback, which is what puts the
  type's options into `question_options` rows rather than leaving them inside
  `questions.config`. Both are supported; declaring the group is what buys the
  foreign key from a recorded selection to an option the definition actually
  offered.
  """
  @behaviour EhSurveys.FieldType.Loader

  alias EhSurveys.Store.Conformance.HostType

  @impl true
  def from_row(%{"type" => type, "config" => config}) do
    if type == HostType.name(), do: HostType.from_config(config), else: :unknown
  end

  def from_row(%{"type" => type}) do
    if type == HostType.name(), do: HostType.from_config(%{}), else: :unknown
  end

  def from_row(_row), do: :unknown

  @impl true
  def option_keys(name) do
    if name == HostType.name(), do: %{choice: "options"}, else: :unknown
  end
end
