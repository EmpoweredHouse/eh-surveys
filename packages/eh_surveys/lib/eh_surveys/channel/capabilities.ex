defmodule EhSurveys.Channel.Capabilities do
  @moduledoc """
  What a medium can physically do, as static data.

  Three checks compose in this library without knowing about each other
  (ADR 0005): what the document's governing rule **requires**
  (`EhSurveys.Assurance.satisfies?/2`), what the medium **can do** — this — and
  whether this actor **may act now** (`EhSurveys.Access`). A messaging channel
  fails the second for a handwriting field and passes it for click-to-sign.

  It is data rather than a predicate because it is asked at publish time, at
  fill time and in a form builder, and a function would have to be called with
  a question that does not exist yet in the third case.

  ## What is deliberately not here

  Nothing about layout, markup, page size or how many questions fit on a
  screen. `flow-v1` §10.1 leaves presentation grouping to the renderer, and a
  ceiling on how many options a medium can list is a physical limit — a
  numbered list in a text message — rather than a layout preference.
  """

  alias EhSurveys.FieldType.Loader

  @enforce_keys [:name]

  defstruct [:name, field_types: :all, handwriting: true, option_limit: nil]

  @typedoc """
  Which field types the medium can present: `:all`, or the stable type names it
  can. A name it does not list is one a definition may not be filled through
  it.
  """
  @type field_types :: :all | [String.t()]

  @type t :: %__MODULE__{
          name: String.t(),
          field_types: field_types(),
          handwriting: boolean(),
          option_limit: pos_integer() | nil
        }

  @typedoc "An error in the shape a changeset uses."
  @type error :: {atom(), {String.t(), keyword()}}

  @doc """
  Builds a capability declaration, refusing one that is not readable as data.

  ## Attributes

    * `:name` — the medium's opaque identifier, written into the record as
      `channel` (`canon-v1` §6.2.1). Required, and validated as an identifier
      so that a record's medium is a name rather than a sentence.
    * `:field_types` — `:all`, or the stable type names this medium can
      present. Defaults to `:all`.
    * `:handwriting` — whether the medium can capture drawn geometry. Defaults
      to `true`. It is separate from `field_types` because a medium may
      legitimately present a `signature` question and be unable to capture one,
      and saying so with a missing type would also hide the question.
    * `:option_limit` — the most options the medium can present for one
      question, or `nil` for no ceiling.

  ## Examples

      iex> {:ok, capabilities} = EhSurveys.Channel.Capabilities.new(
      ...>   name: "sms", field_types: ["boolean", "select_one"], handwriting: false,
      ...>   option_limit: 9)
      iex> {capabilities.name, capabilities.handwriting}
      {"sms", false}

      iex> EhSurveys.Channel.Capabilities.new(name: "a text message")
      {:error, [name: {"must match %{pattern}", [pattern: "^[a-z][a-z0-9_]{0,63}$"]}]}

  """
  @spec new(map() | keyword()) :: {:ok, t()} | {:error, [error()]}
  def new(attrs) do
    capabilities = struct!(__MODULE__, Map.new(attrs))

    case validate(capabilities) do
      [] -> {:ok, capabilities}
      errors -> {:error, errors}
    end
  end

  @doc """
  Whether a question can be presented through a medium with these
  capabilities, or every reason it cannot.

  Returns `:ok` or a list of changeset-shaped errors keyed by the question's
  key, so a definition checked question by question reports all of its
  problems at once rather than the first.

  ## Examples

      iex> alias EhSurveys.{Channel.Capabilities, FieldType, Question}
      iex> {:ok, capabilities} = Capabilities.new(name: "sms", handwriting: false)
      iex> {:ok, question} = Question.new(%{
      ...>   key: "sign", label: "Sign here", gate: :optional, type: %FieldType.Signature{}})
      iex> Capabilities.presentable(capabilities, question)
      {:error,
       [{"sign", {"is a %{type}, and %{channel} cannot capture handwriting",
         [type: "signature", channel: "sms"]}}]}

  """
  @spec presentable(t(), EhSurveys.Question.t()) :: :ok | {:error, [error()]}
  def presentable(%__MODULE__{} = capabilities, question) do
    type = EhSurveys.Question.type_name(question)
    options = EhSurveys.Question.options(question)

    errors =
      presentable_type(capabilities, question.key, type) ++
        presentable_handwriting(capabilities, question.key, type) ++
        presentable_options(capabilities, question.key, options)

    if errors == [], do: :ok, else: {:error, errors}
  end

  defp presentable_type(%__MODULE__{field_types: :all}, _key, _type), do: []

  defp presentable_type(%__MODULE__{} = capabilities, key, type) do
    if type in capabilities.field_types do
      []
    else
      [
        {key,
         {"is a %{type}, which %{channel} cannot present", [type: type, channel: capabilities.name]}}
      ]
    end
  end

  defp presentable_handwriting(%__MODULE__{handwriting: true}, _key, _type), do: []

  defp presentable_handwriting(%__MODULE__{} = capabilities, key, "signature") do
    [
      {key,
       {"is a %{type}, and %{channel} cannot capture handwriting",
        [type: "signature", channel: capabilities.name]}}
    ]
  end

  defp presentable_handwriting(%__MODULE__{}, _key, _type), do: []

  defp presentable_options(%__MODULE__{option_limit: nil}, _key, _options), do: []
  defp presentable_options(%__MODULE__{}, _key, nil), do: []

  defp presentable_options(%__MODULE__{} = capabilities, key, options) do
    given = length(options)

    if given > capabilities.option_limit do
      [
        {key,
         {"offers %{given} options and %{channel} presents at most %{limit}",
          [given: given, channel: capabilities.name, limit: capabilities.option_limit]}}
      ]
    else
      []
    end
  end

  defp validate(%__MODULE__{} = capabilities) do
    name(capabilities) ++
      field_types(capabilities) ++
      handwriting(capabilities) ++
      option_limit(capabilities)
  end

  defp name(%__MODULE__{name: name}) do
    if EhSurveys.Key.valid?(name) do
      []
    else
      [name: {"must match %{pattern}", [pattern: EhSurveys.Key.pattern()]}]
    end
  end

  defp field_types(%__MODULE__{field_types: :all}), do: []

  defp field_types(%__MODULE__{field_types: types}) when is_list(types) and types != [] do
    if Enum.all?(types, &(is_binary(&1) and EhSurveys.Key.valid?(&1))) do
      []
    else
      [field_types: {"must be %{shape}", [shape: "a list of field type names"]}]
    end
  end

  defp field_types(%__MODULE__{}) do
    [
      field_types:
        {"must be %{options}", [options: ":all, or a non-empty list of field type names"]}
    ]
  end

  defp handwriting(%__MODULE__{handwriting: value}) when is_boolean(value), do: []
  defp handwriting(%__MODULE__{}), do: [handwriting: {"must be a boolean", []}]

  defp option_limit(%__MODULE__{option_limit: nil}), do: []

  defp option_limit(%__MODULE__{option_limit: limit}) when is_integer(limit) and limit > 0,
    do: []

  defp option_limit(%__MODULE__{}),
    do: [option_limit: {"must be a positive integer, or absent", []}]

  @doc """
  The capabilities of a medium that can present everything, named.

  A host whose delivery loop hands the library values it has already typed —
  a JSON API, a form post — needs no normalisation and has no physical limit,
  and this saves it declaring a module to say so.

  ## Examples

      iex> {:ok, capabilities} = EhSurveys.Channel.Capabilities.unrestricted("kiosk")
      iex> {capabilities.field_types, capabilities.option_limit}
      {:all, nil}

  """
  @spec unrestricted(String.t()) :: {:ok, t()} | {:error, [error()]}
  def unrestricted(name), do: new(name: name)

  @doc """
  Every built-in type name, for a medium declaring a subset of them.

  ## Examples

      iex> "grid" in EhSurveys.Channel.Capabilities.built_in_types()
      true

  """
  @spec built_in_types() :: [String.t()]
  def built_in_types, do: Loader.built_in()
end
