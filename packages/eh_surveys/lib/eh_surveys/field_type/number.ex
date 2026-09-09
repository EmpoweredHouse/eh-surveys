defmodule EhSurveys.FieldType.Number do
  @moduledoc """
  A number. The answer is an integer (`spec/canon-v1.md` §3.2) or a decimal
  (§3.3), and configuration is `min` and `max`.

  Two bounds are the specification's, not a preference, and both are refused at
  cast time rather than at completion:

    * an integer magnitude above 9007199254740991 — 2⁵³−1 — is rejected
      (§3.2.5), because a value that is not exactly representable in every
      implementation's numeric type has no canonical encoding
    * a decimal is carried at **scale 4** (§3.3.1), so a magnitude beyond
      900719925474.0991 is rejected for the same reason, and a magnitude below
      5×10⁻⁵ encodes as zero (§3.3.12) — a deliberate loss below the declared
      scale rather than a defect

  Rounding to the scale happens at encoding, by integer arithmetic on the
  numerator, and never through a locale-aware formatter (§3.3.5).

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> {:ok, number} = FieldType.Number.from_config(%{"min" => 0, "max" => 120})
      iex> FieldType.cast(number, 37.5)
      {:ok, 37.5}

      iex> alias EhSurveys.FieldType
      iex> {:ok, number} = FieldType.Number.from_config(%{"min" => 0, "max" => 120})
      iex> FieldType.cast(number, 200)
      {:error, {"is above %{max}", [max: 120]}}

  """

  alias EhSurveys.FieldType.Config

  @max_magnitude 9_007_199_254_740_991

  @scale 10_000

  defstruct min: nil, max: nil

  @type t :: %__MODULE__{min: number() | nil, max: number() | nil}

  @doc "The largest magnitude any number in a payload may have: 2⁵³−1."
  @spec max_magnitude() :: pos_integer()
  def max_magnitude, do: @max_magnitude

  @doc "The scale every decimal is carried at, per `canon-v1` §3.3.1."
  @spec scale() :: pos_integer()
  def scale, do: @scale

  @doc "Builds the type from `questions.config`: `min`, `max`."
  @spec from_config(map()) :: {:ok, t()} | {:error, {String.t(), keyword()}}
  def from_config(config) do
    with {:ok, min} <- Config.number(config, "min"),
         {:ok, max} <- Config.number(config, "max"),
         :ok <- Config.ordered(min, max, "min", "max") do
      {:ok, %__MODULE__{min: min, max: max}}
    end
  end

  defimpl EhSurveys.FieldType do
    def guard_operators(_field),
      do: %{
        eq: [:integer, :decimal],
        ne: [:integer, :decimal],
        lt: [:integer, :decimal],
        lte: [:integer, :decimal],
        gt: [:integer, :decimal],
        gte: [:integer, :decimal],
        in: [:integer, :decimal],
        not_in: [:integer, :decimal]
      }

    alias EhSurveys.FieldType.Number
    alias EhSurveys.Validator

    def config(field), do: Config.pack([{"min", field.min}, {"max", field.max}])

    def name(_field), do: "number"
    def solicits_answer?(_field), do: true
    def options(_field), do: nil

    def cast(field, value) when is_number(value) do
      with :ok <- encodable(value),
           :ok <- Validator.range(value, min: field.min, max: field.max) do
        {:ok, value}
      end
    end

    def cast(_field, _raw), do: {:error, {"is not a number", []}}

    def canonical_value(_field, value) when is_number(value), do: value

    defp encodable(value) when is_integer(value) do
      if abs(value) <= Number.max_magnitude() do
        :ok
      else
        {:error,
         {"exceeds the largest exactly representable number, %{max}", [max: Number.max_magnitude()]}}
      end
    end

    # Divide rather than multiply. `abs(value) * 10_000` overflows the float
    # range for a large input, and Erlang raises `badarith` on float overflow
    # instead of producing an infinity — so the multiplication turned a value
    # this clause exists to *refuse* into an exception out of a function
    # documented to return an error tuple.
    defp encodable(value) do
      if abs(value) <= Number.max_magnitude() / Number.scale() do
        :ok
      else
        {:error, {"exceeds what scale %{scale} can carry exactly", [scale: 4]}}
      end
    end
  end
end
