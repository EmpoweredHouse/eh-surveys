defmodule EhSurveys.FieldType.Time do
  @moduledoc """
  A time of day, to the minute. The answer is the string `HH:MM`
  (`spec/canon-v1.md` §6.4).

  A string is what a respondent typed, so `12:30:45` is **refused** rather than
  quietly truncated — recording 12:30 for an answer that said 12:30:45 would
  put words in the respondent's mouth. A `Time` struct comes from a host's own
  picker or clock, where seconds are an artefact of the type rather than an
  answer, so it is truncated to the minute.

  There is no time zone here either, for the reason in
  `EhSurveys.FieldType.Date`.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> FieldType.cast(%FieldType.Time{}, "09:05")
      {:ok, ~T[09:05:00]}

      iex> alias EhSurveys.FieldType
      iex> FieldType.cast(%FieldType.Time{}, "09:05:30")
      {:error, {"is not a time of day, %{format}", [format: "HH:MM"]}}

  """

  defstruct []

  @type t :: %__MODULE__{}

  @doc "Builds the type from `questions.config`, which this type does not use."
  @spec from_config(map()) :: {:ok, t()}
  def from_config(_config), do: {:ok, %__MODULE__{}}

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

    def config(_field), do: %{}

    def name(_field), do: "time"
    def solicits_answer?(_field), do: true
    def options(_field), do: nil

    def cast(_field, %Time{} = value), do: {:ok, minute(value)}

    def cast(_field, <<_hh::binary-2, ":", _mm::binary-2>> = value) do
      case Time.from_iso8601(value <> ":00") do
        {:ok, time} -> {:ok, time}
        {:error, _reason} -> {:error, {"is not a time of day, %{format}", [format: "HH:MM"]}}
      end
    end

    def cast(_field, _raw), do: {:error, {"is not a time of day, %{format}", [format: "HH:MM"]}}

    def canonical_value(_field, %Time{} = value) do
      value |> minute() |> Time.to_iso8601() |> binary_part(0, 5)
    end

    defp minute(%Time{} = time), do: %{time | second: 0, microsecond: {0, 0}}
  end
end
