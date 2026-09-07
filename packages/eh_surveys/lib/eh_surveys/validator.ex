defmodule EhSurveys.Validator do
  @moduledoc """
  The three shipped validators: length, numeric range, and pattern.

  Each returns `:ok` or `{:error, {message, opts}}` — the same shape the rest of
  the library uses, so a message is a template a host translates in the host's
  own domain rather than a sentence this library chose on its behalf.

  They are ordinary functions, not a behaviour. A field type calls the ones its
  configuration asks for, and a host that needs a fourth rule writes a function
  and calls it from its own `EhSurveys.FieldType` implementation — the same way
  a host adds a type at all. A behaviour here would buy indirection and no
  capability.
  """

  @doc """
  Length in **graphemes**, between `:min` and `:max` inclusive. Either bound
  may be `nil`.

  Graphemes rather than bytes or code points, because a limit a respondent can
  see is a limit in characters as they are displayed: "é" is one character
  whether it arrived composed or decomposed, and a family emoji is one too.

  ## Examples

      iex> EhSurveys.Validator.length("hello", min: 1, max: 10)
      :ok

      iex> EhSurveys.Validator.length("hello", min: 1, max: 4)
      {:error, {"is longer than %{max} characters", [max: 4]}}

      iex> EhSurveys.Validator.length("", min: 1, max: nil)
      {:error, {"is shorter than %{min} characters", [min: 1]}}

  """
  @spec length(String.t(), keyword()) :: :ok | {:error, {String.t(), keyword()}}
  def length(value, opts) when is_binary(value) do
    min = Keyword.get(opts, :min)
    max = Keyword.get(opts, :max)
    measured = String.length(value)

    cond do
      is_integer(min) and measured < min ->
        {:error, {"is shorter than %{min} characters", [min: min]}}

      is_integer(max) and measured > max ->
        {:error, {"is longer than %{max} characters", [max: max]}}

      true ->
        :ok
    end
  end

  @doc """
  A number between `:min` and `:max` inclusive. Either bound may be `nil`.

  ## Examples

      iex> EhSurveys.Validator.range(5, min: 1, max: 5)
      :ok

      iex> EhSurveys.Validator.range(0, min: 1, max: 5)
      {:error, {"is below %{min}", [min: 1]}}

      iex> EhSurveys.Validator.range(6.5, min: nil, max: 5)
      {:error, {"is above %{max}", [max: 5]}}

  """
  @spec range(number(), keyword()) :: :ok | {:error, {String.t(), keyword()}}
  def range(value, opts) when is_number(value) do
    min = Keyword.get(opts, :min)
    max = Keyword.get(opts, :max)

    cond do
      is_number(min) and value < min -> {:error, {"is below %{min}", [min: min]}}
      is_number(max) and value > max -> {:error, {"is above %{max}", [max: max]}}
      true -> :ok
    end
  end

  @doc """
  A full match against a regular expression, or `:ok` when there is none.

  The pattern is anchored on both ends here rather than in each configuration,
  so a pattern written without anchors cannot silently accept a value that
  merely contains a match.

  ## Examples

      iex> EhSurveys.Validator.pattern("AB-1234", ~r/[A-Z]{2}-\\d{4}/)
      :ok

      iex> EhSurveys.Validator.pattern("nope AB-1234", ~r/[A-Z]{2}-\\d{4}/)
      {:error, {"does not match %{pattern}", [pattern: "[A-Z]{2}-\\\\d{4}"]}}

      iex> EhSurveys.Validator.pattern("anything", nil)
      :ok

  """
  @spec pattern(String.t(), Regex.t() | nil) :: :ok | {:error, {String.t(), keyword()}}
  def pattern(value, nil) when is_binary(value), do: :ok

  def pattern(value, regex) when is_binary(value) do
    case Regex.run(regex, value) do
      [^value | _rest] -> :ok
      _other -> {:error, {"does not match %{pattern}", [pattern: Regex.source(regex)]}}
    end
  end
end
