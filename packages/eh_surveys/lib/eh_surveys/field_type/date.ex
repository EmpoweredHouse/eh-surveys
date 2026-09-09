defmodule EhSurveys.FieldType.Date do
  @moduledoc """
  A calendar date. The answer is the string `YYYY-MM-DD` (`spec/canon-v1.md`
  §6.4), and configuration is `min` and `max`, written the same way.

  It casts a `Date` struct or an ISO 8601 date string, and nothing else. No
  locale parsing: `03/04/2026` is the third of April in one country and the
  fourth of March in another, and a library that guessed would be wrong
  silently, in a record nobody can correct afterwards.

  There is no time zone. A date of birth and a date of consent are calendar
  facts, not instants; the instant of completion is `submitted_at`, which is
  UTC and belongs to the record rather than to an answer.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> {:ok, date} = FieldType.Date.from_config(%{"max" => "2026-12-31"})
      iex> FieldType.cast(date, "2026-09-07")
      {:ok, ~D[2026-09-07]}

      iex> alias EhSurveys.FieldType
      iex> {:ok, date} = FieldType.Date.from_config(%{"max" => "2026-12-31"})
      iex> FieldType.cast(date, "07/09/2026")
      {:error, {"is not a date, %{format}", [format: "YYYY-MM-DD"]}}

  """

  defstruct min: nil, max: nil

  @type t :: %__MODULE__{min: Date.t() | nil, max: Date.t() | nil}

  @doc "Builds the type from `questions.config`: `min`, `max`, as `YYYY-MM-DD`."
  @spec from_config(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def from_config(config) do
    with {:ok, min} <- bound(config, "min"),
         {:ok, max} <- bound(config, "max") do
      if is_nil(min) or is_nil(max) or Date.compare(min, max) != :gt do
        {:ok, %__MODULE__{min: min, max: max}}
      else
        {:error, {"%{min_key} is above %{max_key}", [min_key: "min", max_key: "max"]}}
      end
    end
  end

  defp bound(config, key) do
    case Map.get(config, key) do
      nil -> {:ok, nil}
      %Date{} = date -> {:ok, date}
      value when is_binary(value) -> parse_bound(value, key)
      _other -> {:error, {"%{key} must be a date, %{format}", [key: key, format: "YYYY-MM-DD"]}}
    end
  end

  defp parse_bound(value, key) do
    case Date.from_iso8601(value) do
      {:ok, date} ->
        {:ok, date}

      {:error, _reason} ->
        {:error, {"%{key} must be a date, %{format}", [key: key, format: "YYYY-MM-DD"]}}
    end
  end

  defimpl EhSurveys.FieldType do
    def guard_operators(_field),
      do: %{
        eq: [:string],
        ne: [:string],
        lt: [:string],
        lte: [:string],
        gt: [:string],
        gte: [:string],
        in: [:string],
        not_in: [:string]
      }

    alias EhSurveys.FieldType.Config

    def config(field) do
      Config.pack([
        {"min", field.min && Date.to_iso8601(field.min)},
        {"max", field.max && Date.to_iso8601(field.max)}
      ])
    end

    def name(_field), do: "date"
    def solicits_answer?(_field), do: true
    def options(_field), do: nil

    def cast(field, %Date{} = value), do: within(field, value)

    def cast(field, value) when is_binary(value) do
      case Date.from_iso8601(value) do
        {:ok, date} -> within(field, date)
        {:error, _reason} -> {:error, {"is not a date, %{format}", [format: "YYYY-MM-DD"]}}
      end
    end

    def cast(_field, _raw), do: {:error, {"is not a date, %{format}", [format: "YYYY-MM-DD"]}}

    def canonical_value(_field, %Date{} = value), do: Date.to_iso8601(value)

    defp within(field, date) do
      cond do
        field.min && Date.compare(date, field.min) == :lt ->
          {:error, {"is before %{min}", [min: Date.to_iso8601(field.min)]}}

        field.max && Date.compare(date, field.max) == :gt ->
          {:error, {"is after %{max}", [max: Date.to_iso8601(field.max)]}}

        true ->
          {:ok, date}
      end
    end
  end
end
