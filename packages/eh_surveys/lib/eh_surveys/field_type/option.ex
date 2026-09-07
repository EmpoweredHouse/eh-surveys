defmodule EhSurveys.FieldType.Option do
  @moduledoc """
  One choice: an opaque `value` that goes into the record, and the `label` the
  respondent read.

  Both travel into the payload (`spec/canon-v1.md` §6.5.2), because a question
  whose option text changed between versions would otherwise be unprovable —
  "Agree" renamed to "Agree, having read the terms" is a different thing to
  have chosen.

  Order is presentation order and is part of the record (§6.5.3). Values are
  compared and sorted as **bytes**, never through a locale-aware comparison.

  ## Examples

      iex> EhSurveys.FieldType.Option.new(%{"value" => "yes", "label" => "Yes, I agree"})
      {:ok, %EhSurveys.FieldType.Option{value: "yes", label: "Yes, I agree"}}

      iex> EhSurveys.FieldType.Option.new(%{"value" => "", "label" => "Empty"})
      {:error, {"option value must be a non-empty string", []}}

  """

  @enforce_keys [:value, :label]

  defstruct [:value, :label]

  @type t :: %__MODULE__{value: String.t(), label: String.t()}

  @doc """
  Builds one option from a stored map, with string keys as they arrive from
  `questions.config`.
  """
  @spec new(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def new(%{"value" => value, "label" => label})
      when is_binary(value) and is_binary(label) and value != "" and label != "" do
    {:ok, %__MODULE__{value: value, label: label}}
  end

  def new(%{"value" => value}) when not is_binary(value) or value == "" do
    {:error, {"option value must be a non-empty string", []}}
  end

  def new(%{"value" => _value}) do
    {:error, {"option label must be a non-empty string", []}}
  end

  def new(_other) do
    {:error, {"an option is %{shape}", [shape: ~s({"value": string, "label": string})]}}
  end

  @doc """
  Builds a list of options, refusing an empty list and duplicate values.

  Duplicates are refused rather than deduplicated: two options sharing a value
  cannot be told apart in the record, so one of the two labels the respondent
  saw would be unrecoverable.
  """
  @spec list(term()) :: {:ok, [t()]} | {:error, {String.t(), keyword()}}
  def list(raw) when is_list(raw) and raw != [] do
    Enum.reduce_while(raw, {:ok, []}, fn item, {:ok, acc} ->
      case new(item) do
        {:ok, option} -> {:cont, {:ok, [option | acc]}}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
    |> case do
      {:ok, reversed} -> reject_duplicates(Enum.reverse(reversed))
      {:error, error} -> {:error, error}
    end
  end

  def list(_raw), do: {:error, {"options must be a non-empty list", []}}

  @doc """
  The values of a list of options, in presentation order.

  ## Examples

      iex> {:ok, options} = EhSurveys.FieldType.Option.list([
      ...>   %{"value" => "a", "label" => "A"},
      ...>   %{"value" => "b", "label" => "B"}
      ...> ])
      iex> EhSurveys.FieldType.Option.values(options)
      ["a", "b"]

  """
  @spec values([t()]) :: [String.t()]
  def values(options), do: Enum.map(options, & &1.value)

  defp reject_duplicates(options) do
    values = values(options)

    case values -- Enum.uniq(values) do
      [] -> {:ok, options}
      [duplicate | _rest] -> {:error, {"duplicate option value %{value}", [value: duplicate]}}
    end
  end
end
