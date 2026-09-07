defmodule EhSurveys.Key do
  @moduledoc """
  Identifiers, per `spec/canon-v1.md` §5.1: `^[a-z][a-z0-9_]{0,63}$`.

  Question keys, definition slugs and grid row keys are all keys. The
  restriction is deliberate and normative: keys are the most structurally
  important strings in a payload, and constraining them removes normalisation,
  ordering and escaping as sources of divergence for exactly the strings that
  must never diverge (§5.2). Human-readable text is unconstrained and lives in
  labels.

  The check is written as function clauses rather than a regular expression.
  The pattern is frozen, the check runs on every cast, and it keeps the library
  independent of the compiled-regex lifecycle of any one Elixir release.
  """

  @pattern "^[a-z][a-z0-9_]{0,63}$"

  @doc """
  The frozen pattern, as text. For error messages and documentation; the
  library never compiles it.

  ## Examples

      iex> EhSurveys.Key.pattern()
      "^[a-z][a-z0-9_]{0,63}$"

  """
  @spec pattern() :: String.t()
  def pattern, do: @pattern

  @doc """
  Whether a term is a valid key.

  ## Examples

      iex> EhSurveys.Key.valid?("consent_given")
      true

      iex> EhSurveys.Key.valid?("Consent")
      false

      iex> EhSurveys.Key.valid?(:consent)
      false

  """
  @spec valid?(term()) :: boolean()
  def valid?(<<first, rest::binary>>) when first in ?a..?z do
    byte_size(rest) <= 63 and tail?(rest)
  end

  def valid?(_term), do: false

  defp tail?(<<>>), do: true

  defp tail?(<<char, rest::binary>>) when char in ?a..?z or char in ?0..?9 or char == ?_,
    do: tail?(rest)

  defp tail?(_rest), do: false
end
