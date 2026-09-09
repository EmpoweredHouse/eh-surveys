defmodule EhSurveys.Postgres.Json do
  @moduledoc """
  The `jsonb` codec this adapter uses, in both directions and on purpose.

  Two things are wrong with letting the driver do it, and the second one
  corrupts a record.

  **A number must survive the column.** PostgreSQL parses a `jsonb` number into
  `numeric` and prints it back with `numeric`'s own formatting, which drops the
  exponent — `1.0e10` is stored and returned as `10000000000`. The shortest
  representation of an Elixir float uses an exponent above a hundred thousand,
  so a decimal answer of `1.0e10` would come back as an **integer**, and
  `canon-v1` §3.2 and §3.3 encode those differently: the record would no longer
  encode to the bytes it was sealed with. So a float is written in plain
  decimal notation, which `numeric` preserves exactly — the scale it prints
  back is the scale it was given.

  **The values must not depend on how the host built its Repo.** Whether a
  `jsonb` column arrives as a decoded map or as a binary depends on which
  extensions the host's Postgrex type module carries. Reading `::text` and
  decoding here makes this adapter's behaviour its own.

  Only what `canon-v1` puts in a payload is encodable: null, booleans,
  integers, floats, strings, arrays, and objects with string keys. Anything
  else is an error rather than a guess — an atom would be written as a string
  and read back as one, so a value would change on the way through.

  ## Examples

      iex> EhSurveys.Postgres.Json.encode(%{"a" => [1, true, nil]})
      {:ok, ~s({"a":[1,true,null]})}

      iex> EhSurveys.Postgres.Json.encode(1.0e10)
      {:ok, "10000000000.0"}

      iex> EhSurveys.Postgres.Json.encode(%{key: "atom"})
      {:error, {"%{given} is not a value jsonb carries", [given: ":key"]}}

  """

  @typedoc "A message and the values it interpolates, as the rest of the library uses."
  @type error :: {String.t(), keyword()}

  @doc """
  Encodes a term as the `jsonb` text this adapter writes.

  Object members are written in sorted key order. Not because `jsonb` needs it
  — it normalises key order itself — but because a deterministic encoder is one
  a test can compare, and because the canonical byte encoder sorts too.
  """
  @spec encode(term()) :: {:ok, String.t()} | {:error, error()}
  def encode(term) do
    {:ok, IO.iodata_to_binary(write(term))}
  catch
    {:unencodable, given} -> {:error, {"%{given} is not a value jsonb carries", [given: given]}}
  end

  @doc """
  Decodes the text of a `jsonb` column, or `nil` for a null one.

  A column this adapter wrote always decodes. One written by hand may not, and
  that is a stored row a reader has to be told about rather than an exception
  out of a page that was displaying it.
  """
  @spec decode(String.t() | nil) :: {:ok, term()} | {:error, error()}
  def decode(nil), do: {:ok, nil}

  def decode(text) when is_binary(text) do
    case Jason.decode(text) do
      {:ok, term} -> {:ok, term}
      {:error, _reason} -> {:error, {"a stored jsonb column does not decode", []}}
    end
  end

  def decode(other) do
    {:error, {"a stored jsonb column is text, and %{given} is not", [given: inspect(other)]}}
  end

  defp write(nil), do: "null"
  defp write(true), do: "true"
  defp write(false), do: "false"
  defp write(term) when is_integer(term), do: Integer.to_string(term)
  defp write(term) when is_float(term), do: float(term)
  defp write(term) when is_binary(term), do: Jason.encode_to_iodata!(term)

  defp write(term) when is_list(term) do
    ["[", term |> Enum.map(&write/1) |> Enum.intersperse(","), "]"]
  end

  defp write(term) when is_map(term) and not is_struct(term) do
    members =
      term
      |> Enum.sort_by(&member_key/1)
      |> Enum.map(fn {key, value} -> [Jason.encode_to_iodata!(key), ":", write(value)] end)
      |> Enum.intersperse(",")

    ["{", members, "}"]
  end

  defp write(term), do: throw({:unencodable, inspect(term)})

  defp member_key({key, _value}) when is_binary(key), do: key
  defp member_key({key, _value}), do: throw({:unencodable, inspect(key)})

  # The shortest representation, unless it carries a positive exponent — which
  # `numeric` would print back without the decimal point, turning a decimal
  # into an integer. `decimals: 1` is exact for such a value, because a float
  # whose shortest form uses a positive exponent has no fractional part, and
  # the result is checked rather than assumed.
  defp float(value) do
    shortest = :erlang.float_to_binary(value, [:short])

    if exponent?(shortest), do: plain(value, shortest), else: shortest
  end

  defp exponent?(text) do
    case String.split(text, "e") do
      [_mantissa, exponent] -> not String.starts_with?(exponent, "-")
      _none -> false
    end
  end

  defp plain(value, shortest) do
    plain = :erlang.float_to_binary(value, decimals: 1)

    if :erlang.binary_to_float(plain) == value do
      plain
    else
      throw({:unencodable, shortest})
    end
  end
end
