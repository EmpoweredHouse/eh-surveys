defmodule EhSurveys.Store.Chain do
  @moduledoc """
  The codec for the two certificate columns beside a stored timestamp: a
  version-tagged, length-prefixed concatenation of DER.

  `EhSurveys.Timestamp` carries the archived chain as two lists of
  DER-encoded certificates, and `docs/design.md` §2.4's five `jsonb` locations
  are exhaustive — so a chain is a `bytea`, and this is what goes into it. It
  is the same shape of problem `EhSurveys.Store.Scope` solves for `scope`, and
  it is here for the same reason: the rule for reading a column back belongs in
  one place both adapters share, because the first thing to drift between two
  readings of an append-only column is the one nobody notices (ADR 0014).

  ## Why not Erlang's term format, which `scope` uses

  Because the content is narrower, and a narrower encoding can refuse more.
  `scope` is whatever data a host attached, so it needs a general term format
  and all the care that comes with one — `:safe` decoding, an allow-list of
  data kinds, an atom table that must not grow. A chain is a list of
  certificates and nothing else, and a format that **can only produce a list of
  binaries** cannot be talked into producing anything else. There is no term to
  deserialise here, so there is nothing to be unsafe about.

  ## Why not DER's own self-delimiting structure

  DER values carry their own lengths, so a plain concatenation could be split
  by reading one value at a time. That would put an ASN.1 reader in whichever
  package split it — and the optional PostgreSQL package must not carry one,
  while the core must not carry one at all (ADR 0030's criterion 7 and
  `CLAUDE.md`'s zero-dependency invariant). A length prefix this library wrote
  is read by counting bytes, which is a thing a store can do.

  ## The format

  The tag `ehc1`, then for each certificate a 32-bit big-endian length and that
  many bytes. Nothing else: no count, no checksum, no padding.

  **Version-tagged**, because a record stamped in 2026 must still be readable
  in 2056 and a future encoding is a new tag beside this one rather than a
  reinterpretation of this one. A tag this version does not know is refused
  rather than guessed at.

  **Strict**, for the reason `EhSurveys.Tsa.Der` is strict: a truncated frame,
  a zero-length certificate and a trailing byte are all refused. A decoder that
  tolerated a trailing byte would be a decoder that could read one archive two
  ways.

  **Nothing raises.** Every failure is an error tuple in the shape the rest of
  the library uses, because a row that cannot be decoded must not take down the
  page that was only trying to read the record beside it.

  ## Examples

      iex> {:ok, bytes} = EhSurveys.Store.Chain.encode([<<0x30, 0x01, 0x00>>])
      iex> EhSurveys.Store.Chain.decode(bytes)
      {:ok, [<<0x30, 0x01, 0x00>>]}

      iex> EhSurveys.Store.Chain.decode("nope")
      {:error,
       {"a stored chain must begin with a known tag; %{tag} is not one", [tag: "nope"]}}

  """

  @tag "ehc1"

  @typedoc "A message and the values it interpolates, as the rest of the library uses."
  @type error :: {String.t(), keyword()}

  @doc """
  The tag every value this version writes begins with.

  ## Examples

      iex> EhSurveys.Store.Chain.tag()
      "ehc1"

  """
  @spec tag() :: String.t()
  def tag, do: @tag

  @doc """
  Encodes a list of DER certificates.

  An empty list encodes to the tag alone. Whether an *archive* may be empty is
  `EhSurveys.Timestamp`'s rule and not this module's — one rule, one place —
  and the answer there is no.

  ## Examples

      iex> EhSurveys.Store.Chain.encode([])
      {:ok, "ehc1"}

      iex> EhSurveys.Store.Chain.encode([""])
      {:error, {"a chain holds DER certificates, and %{position} is empty", [position: 0]}}

  """
  @spec encode([binary()]) :: {:ok, binary()} | {:error, error()}
  def encode(certificates) when is_list(certificates) do
    certificates
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, [@tag]}, fn {certificate, position}, {:ok, acc} ->
      case frame(certificate, position) do
        {:ok, framed} -> {:cont, {:ok, [framed | acc]}}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
    |> case do
      {:ok, framed} -> {:ok, framed |> Enum.reverse() |> IO.iodata_to_binary()}
      {:error, error} -> {:error, error}
    end
  end

  def encode(_certificates), do: {:error, {"a chain must be a list of DER certificates", []}}

  @doc """
  Decodes a stored chain.

  ## Examples

      iex> EhSurveys.Store.Chain.decode("ehc1")
      {:ok, []}

      iex> EhSurveys.Store.Chain.decode("ehc1" <> <<9::32, "short">>)
      {:error,
       {"a stored chain is truncated: %{claimed} bytes claimed, %{present} present",
        [claimed: 9, present: 5]}}

  """
  @spec decode(binary()) :: {:ok, [binary()]} | {:error, error()}
  def decode(@tag <> framed) when is_binary(framed), do: unframe(framed, [])

  def decode(bytes) when is_binary(bytes) do
    {:error,
     {"a stored chain must begin with a known tag; %{tag} is not one", [tag: prefix(bytes)]}}
  end

  def decode(_bytes), do: {:error, {"a stored chain is binary", []}}

  defp frame(certificate, _position)
       when is_binary(certificate) and byte_size(certificate) > 0 and
              byte_size(certificate) <= 0xFFFFFFFF,
       do: {:ok, [<<byte_size(certificate)::32>>, certificate]}

  defp frame(certificate, position) when is_binary(certificate) and certificate == "" do
    {:error, {"a chain holds DER certificates, and %{position} is empty", [position: position]}}
  end

  defp frame(_certificate, position) do
    {:error, {"a chain holds DER certificates, and %{position} is not one", [position: position]}}
  end

  defp unframe(<<>>, acc), do: {:ok, Enum.reverse(acc)}

  defp unframe(<<0::32, _rest::binary>>, _acc) do
    {:error, {"a stored chain holds a certificate of no length", []}}
  end

  defp unframe(<<length::32, rest::binary>>, acc) when byte_size(rest) >= length do
    unframe(binary_part(rest, length, byte_size(rest) - length), [
      binary_part(rest, 0, length) | acc
    ])
  end

  defp unframe(<<length::32, rest::binary>>, _acc) do
    {:error,
     {"a stored chain is truncated: %{claimed} bytes claimed, %{present} present",
      [claimed: length, present: byte_size(rest)]}}
  end

  defp unframe(trailing, _acc) do
    {:error,
     {"a stored chain has %{count} trailing bytes, which is not a length",
      [count: byte_size(trailing)]}}
  end

  defp prefix(bytes), do: binary_part(bytes, 0, min(byte_size(bytes), byte_size(@tag)))
end
