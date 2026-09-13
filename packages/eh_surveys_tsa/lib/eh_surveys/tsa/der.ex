defmodule EhSurveys.Tsa.Der do
  @moduledoc """
  A hand-written DER reader and writer.

  It exists rather than either of the two alternatives because of what each of
  those would cost over the retention period the records it serves are kept
  for. ADR 0030's criterion 7 is that argument, `M29` measured it, and this is
  the shipped answer.

  **What was not used, and why.** OTP's `public_key` application ships a
  compiled ASN.1 module for the Cryptographic Message Syntax —
  `CryptographicMessageSyntax-2009` — and it decodes a timestamp token
  correctly today. It is not documented API. Nothing in `public_key`'s
  reference names it, no function exposes it, and `public_key:der_decode/2`
  rejects `SignedData`, `ContentInfo` and `TSTInfo` alike. A promise to verify
  a record for thirty years cannot rest on a module name in somebody else's
  release that no document obliges them to keep — that is `canon-v1` §7.4's
  argument about untagged digests, one layer up. This package uses it in
  exactly one place, `EhSurveys.Tsa.OracleTest`, as an independent oracle to
  check this reader against, which is the honest use of it — and a test asserts
  over the compiled call graph that nothing shipped reaches it.

  Generating our own module from the ASN.1 sources with `asn1ct` was the other
  option, and it would work: the sources ship with OTP and `asn1ct` is an OTP
  application, so it costs no hex dependency. It costs a build-time code
  generator, a generated module in the tree or a custom Mix compiler, and the
  `asn1` application at runtime. It also decodes into records and re-encodes
  when you need bytes back, and CMS verification is a signature over
  *particular bytes* (`canon-v1` §8.2 is the same rule about our own records):
  a reader that hands back the raw slice it parsed cannot disagree with the
  signer about what was signed, and one that re-encodes can.

  So: a few hundred lines we own, read-only except for the request, keeping
  `raw` for every value it parses.

  **It is strict.** Non-minimal lengths, indefinite lengths and truncated
  values are refused rather than tolerated, because a parser that accepts two
  encodings of one value is a parser two parties can disagree through.

  **It raises.** Every reader here is a `!` function over bytes a caller has
  already committed to parsing; the boundary that meets untrusted bytes is
  `EhSurveys.Tsa.Token.parse/1`, and converting an exception into
  `{:error, reason}` is its job. A parser that raised at the boundary would
  turn "this token cannot be read" into an outage, which is the reasoning
  `EhSurveys.Integrity.verify/2` already carries.
  """

  defmodule Error do
    @moduledoc "Raised by every reader in `EhSurveys.Tsa.Der` for malformed input."
    defexception [:message]
  end

  defstruct [:tag, :contents, :raw]

  @typedoc """
  One tag-length-value. `contents` is the value; `raw` is the whole triple,
  which is what a signature is taken over and what a digest covers.
  """
  @type t :: %__MODULE__{tag: non_neg_integer(), contents: binary(), raw: binary()}

  @sequence 0x30
  @set 0x31
  @integer 0x02
  @bit_string 0x03
  @octet_string 0x04
  @oid 0x06
  @boolean 0x01
  @generalized_time 0x18

  @doc "The tag byte of a constructed SEQUENCE."
  @spec sequence_tag() :: non_neg_integer()
  def sequence_tag, do: @sequence

  @doc "The tag byte of a constructed SET, which is also SET OF."
  @spec set_tag() :: non_neg_integer()
  def set_tag, do: @set

  @doc "The tag byte of a context-specific constructed element, `[n]`."
  @spec context_tag(0..30) :: non_neg_integer()
  def context_tag(n) when n in 0..30, do: 0xA0 + n

  @doc """
  Runs a reader over bytes nobody vouched for, and answers instead of raising.

  The counterpart to every `!` in this module. Readers here raise, because a
  caller several levels into a structure has already committed to parsing it
  and threading an error tuple through would obscure what is being read. The
  boundary is where that has to stop, and there is exactly one definition of
  where it stops so that two boundaries cannot drift apart — the reason
  `EhSurveys.Question.snapshot/1` is one function rather than three.

  It exists at all because of the rule `EhSurveys.Integrity.verify/2` states
  for itself: a verification function that raised would turn "this token
  cannot be read" into an outage on a page that was only trying to display a
  record.
  """
  @spec reading((-> result)) :: result | {:error, {:malformed, String.t()}} when result: term()
  def reading(fun) when is_function(fun, 0) do
    fun.()
  rescue
    error in Error ->
      {:error, {:malformed, error.message}}

    error in [MatchError, CaseClauseError, ArgumentError, FunctionClauseError, KeyError] ->
      # A structure that is well-formed DER but the wrong shape for what is
      # being read: the wrong number of members, an unexpected alternative. It
      # is the same class of answer as a malformed length and gets the same one.
      {:error, {:malformed, Exception.message(error)}}
  end

  @doc """
  Reads one value from the front of `bytes`, returning it and what follows.

  Raises `EhSurveys.Tsa.Der.Error` on anything DER does not permit.
  """
  @spec read!(binary()) :: {t(), binary()}
  def read!(<<tag, after_tag::binary>> = all) do
    # The high-tag-number form — low five bits all set — continues the tag into
    # the following octets, so reading that octet as a length would produce a
    # value with the wrong `contents` and the wrong `raw` rather than an error.
    # Nothing in CMS or RFC 3161 uses a tag above 30, so this refuses the form
    # outright instead of implementing it: an encoding we will never need is
    # better refused than half-read.
    if Bitwise.band(tag, 0x1F) == 0x1F do
      raise Error, message: "high-tag-number form, which nothing here uses"
    end

    {length, after_length} = read_length!(after_tag)

    if byte_size(after_length) < length do
      raise Error,
        message: "value truncated: #{length} bytes claimed, #{byte_size(after_length)} present"
    end

    header = byte_size(all) - byte_size(after_length)

    tlv = %__MODULE__{
      tag: tag,
      contents: binary_part(after_length, 0, length),
      raw: binary_part(all, 0, header + length)
    }

    {tlv, binary_part(after_length, length, byte_size(after_length) - length)}
  end

  def read!(<<>>), do: raise(Error, message: "no value: input is empty")

  @doc "Reads one value and refuses to leave anything after it."
  @spec read_only!(binary()) :: t()
  def read_only!(bytes) do
    case read!(bytes) do
      {tlv, <<>>} -> tlv
      {_tlv, rest} -> raise Error, message: "#{byte_size(rest)} trailing bytes after the value"
    end
  end

  @doc "Every value inside a constructed one, in order."
  @spec children!(t()) :: [t()]
  def children!(%__MODULE__{contents: contents}), do: read_all!(contents, [])

  defp read_all!(<<>>, acc), do: Enum.reverse(acc)

  defp read_all!(bytes, acc) do
    {tlv, rest} = read!(bytes)
    read_all!(rest, [tlv | acc])
  end

  @spec wrong_tag!(t(), non_neg_integer(), String.t()) :: no_return()
  defp wrong_tag!(%__MODULE__{tag: tag}, expected, what) do
    raise Error,
      message:
        "#{what}: expected tag 0x#{Integer.to_string(expected, 16)}, " <>
          "found 0x#{Integer.to_string(tag, 16)}"
  end

  @doc """
  Asserts a value's tag.

  Answers `:ok` rather than the value, because every caller is asserting and
  none of them wants it back: a reader that returned the value would leave
  fifteen call sites discarding one, and a discarded return is the shape a
  mistake hides in.

  The name says which of the two it is. It was `expect!` and read as a reader,
  so a caller could write `value = expect!(tlv, tag, what)` and bind `:ok`
  without anything complaining — `docs/traps.md` 85 is what that cost.
  """
  @spec assert_tag!(t(), non_neg_integer(), String.t()) :: :ok
  def assert_tag!(%__MODULE__{tag: tag}, tag, _what), do: :ok
  def assert_tag!(%__MODULE__{} = tlv, expected, what), do: wrong_tag!(tlv, expected, what)

  @doc "An INTEGER as an Elixir integer, of any width."
  @spec integer!(t()) :: integer()
  def integer!(%__MODULE__{tag: @integer, contents: <<>>}),
    do: raise(Error, message: "INTEGER with no content octets")

  def integer!(%__MODULE__{tag: @integer, contents: contents}) do
    size = bit_size(contents)
    <<value::size(size)-signed>> = contents
    value
  end

  def integer!(tlv), do: wrong_tag!(tlv, @integer, "INTEGER")

  @doc "A BOOLEAN. DER admits only `0x00` and `0xFF`."
  @spec boolean!(t()) :: boolean()
  def boolean!(%__MODULE__{tag: @boolean, contents: <<0x00>>}), do: false
  def boolean!(%__MODULE__{tag: @boolean, contents: <<0xFF>>}), do: true

  def boolean!(%__MODULE__{tag: @boolean, contents: other}),
    do: raise(Error, message: "BOOLEAN is not a DER boolean: #{inspect(other)}")

  def boolean!(tlv), do: wrong_tag!(tlv, @boolean, "BOOLEAN")

  @doc "An OCTET STRING's content octets."
  @spec octet_string!(t()) :: binary()
  def octet_string!(%__MODULE__{tag: @octet_string, contents: contents}), do: contents
  def octet_string!(tlv), do: wrong_tag!(tlv, @octet_string, "OCTET STRING")

  @doc "A BIT STRING's content octets, refusing an unused-bit count we cannot use."
  @spec bit_string!(t()) :: binary()
  def bit_string!(%__MODULE__{tag: @bit_string, contents: <<0, bits::binary>>}), do: bits

  def bit_string!(%__MODULE__{tag: @bit_string, contents: <<unused, _::binary>>}),
    do: raise(Error, message: "BIT STRING with #{unused} unused bits")

  def bit_string!(tlv), do: wrong_tag!(tlv, @bit_string, "BIT STRING")

  @doc """
  An OBJECT IDENTIFIER in dotted-decimal form.

  Dotted decimal rather than OTP's tuple form, because every constant in this
  package is quoted from a document that writes them this way, and a reader
  comparing the code to RFC 3161 should not have to translate.
  """
  @spec oid!(t()) :: String.t()
  def oid!(%__MODULE__{tag: @oid, contents: contents}) when contents != <<>> do
    # The first subidentifier is `arc1 * 40 + arc2` and is itself a base-128
    # varint, not one octet: `2.999` encodes as 1079, over two octets. Reading
    # it as a single octet parses every OID this package needs and misreads a
    # legitimate one, which is the worst of the three possible behaviours.
    [first | rest] = varints!(contents, 0, [])

    {a, b} =
      cond do
        first < 40 -> {0, first}
        first < 80 -> {1, first - 40}
        true -> {2, first - 80}
      end

    [a, b | rest] |> Enum.map_join(".", &Integer.to_string/1)
  end

  def oid!(%__MODULE__{tag: @oid}), do: raise(Error, message: "OBJECT IDENTIFIER with no content")
  def oid!(tlv), do: wrong_tag!(tlv, @oid, "OBJECT IDENTIFIER")

  defp varints!(<<>>, 0, acc), do: Enum.reverse(acc)

  defp varints!(<<>>, _partial, _acc),
    do: raise(Error, message: "OBJECT IDENTIFIER ends mid-subidentifier")

  defp varints!(<<1::1, chunk::7, rest::binary>>, partial, acc) do
    if partial == 0 and chunk == 0 do
      raise Error, message: "OBJECT IDENTIFIER subidentifier is not minimally encoded"
    end

    varints!(rest, Bitwise.bsl(partial, 7) + chunk, acc)
  end

  defp varints!(<<0::1, chunk::7, rest::binary>>, partial, acc),
    do: varints!(rest, 0, [Bitwise.bsl(partial, 7) + chunk | acc])

  @doc """
  A GeneralizedTime as a `DateTime` together with the text it was written as.

  Both, because they are different facts. RFC 3161 puts no fixed width on the
  fractional part, so a token may state `18:36:18.79Z` — and `canon-v1` §6.8
  requires `submitted_at` to carry exactly three fractional digits. Formatting
  a `genTime` the way this library formats its own moments would reformat
  somebody else's evidence, so the text is kept.
  """
  @spec generalized_time!(t()) :: {DateTime.t(), String.t()}
  def generalized_time!(%__MODULE__{tag: @generalized_time, contents: contents}) do
    text = contents

    case Regex.run(~r/^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})(?:\.(\d+))?Z$/, text) do
      [_, y, mo, d, h, mi, s | frac] ->
        micro = fraction!(frac)

        # `2026-13-02` is fourteen digits and a `Z` and is not a moment. The
        # pattern above cannot tell, so the calendar does — and the answer is
        # `Der.Error` rather than a `MatchError`, because this module documents
        # one exception for everything DER does not permit and a caller several
        # levels up should not have to know two.
        case NaiveDateTime.new(
               String.to_integer(y),
               String.to_integer(mo),
               String.to_integer(d),
               String.to_integer(h),
               String.to_integer(mi),
               String.to_integer(s),
               micro
             ) do
          {:ok, moment} ->
            {DateTime.from_naive!(moment, "Etc/UTC"), text}

          {:error, reason} ->
            raise Error,
              message: "GeneralizedTime is not a moment: #{inspect(text)} (#{inspect(reason)})"
        end

      nil ->
        raise Error, message: "GeneralizedTime is not DER: #{inspect(text)}"
    end
  end

  def generalized_time!(tlv), do: wrong_tag!(tlv, @generalized_time, "GeneralizedTime")

  # A fraction with no digits never reaches here: the pattern above requires
  # `\d+` after the point, so `20260102030405.Z` is refused as not being DER at
  # all. Which is the same answer, from one line earlier.
  defp fraction!([]), do: {0, 0}

  defp fraction!([digits]) do
    if String.ends_with?(digits, "0") do
      raise Error, message: "GeneralizedTime fraction has a trailing zero, which DER forbids"
    end

    precision = min(byte_size(digits), 6)
    padded = String.pad_trailing(String.slice(digits, 0, 6), 6, "0")
    {String.to_integer(padded), precision}
  end

  @doc """
  Re-tags a value, keeping its contents.

  One caller and one reason: CMS carries `signedAttrs` as `[0] IMPLICIT SET OF
  Attribute`, and the signature was taken over the same attributes tagged as a
  plain `SET OF` (RFC 5652 §5.4). The bytes are identical apart from the tag,
  so the fix is to re-tag rather than to re-encode — which is the whole reason
  this reader keeps `raw`.
  """
  @spec retag(t(), non_neg_integer()) :: binary()
  def retag(%__MODULE__{contents: contents}, tag), do: encode(tag, contents)

  @doc "Encodes one value with a minimal-length header."
  @spec encode(non_neg_integer(), iodata()) :: binary()
  def encode(tag, contents) do
    contents = IO.iodata_to_binary(contents)
    IO.iodata_to_binary([tag, encode_length(byte_size(contents)), contents])
  end

  @doc "Encodes a SEQUENCE around already-encoded values."
  @spec encode_sequence([binary()]) :: binary()
  def encode_sequence(values), do: encode(@sequence, values)

  @doc "Encodes a non-negative INTEGER."
  @spec encode_integer(non_neg_integer()) :: binary()
  def encode_integer(value) when value >= 0 do
    bytes = :binary.encode_unsigned(value)
    <<lead, _::binary>> = bytes
    encode(@integer, if(lead >= 0x80, do: <<0, bytes::binary>>, else: bytes))
  end

  @doc "Encodes a BOOLEAN."
  @spec encode_boolean(boolean()) :: binary()
  def encode_boolean(true), do: encode(@boolean, <<0xFF>>)
  def encode_boolean(false), do: encode(@boolean, <<0x00>>)

  @doc "Encodes an OCTET STRING."
  @spec encode_octet_string(binary()) :: binary()
  def encode_octet_string(bytes), do: encode(@octet_string, bytes)

  @doc "Encodes an OBJECT IDENTIFIER given in dotted-decimal form."
  @spec encode_oid(String.t()) :: binary()
  def encode_oid(dotted) do
    [a, b | rest] = dotted |> String.split(".") |> Enum.map(&String.to_integer/1)
    encode(@oid, Enum.map([a * 40 + b | rest], &encode_varint/1))
  end

  # Base-128, most significant group first, continuation bit set on every group
  # but the last. The accumulator is prepended to, so the group carrying the
  # low seven bits is the one that never gets the bit — an earlier version of
  # this function reversed the groups and then flagged the wrong end, which
  # encoded 840 as `C8 06` instead of `86 48`. It parsed nothing wrongly, since
  # parsing is exercised by real tokens; only the request was wrong, which is
  # why `EhSurveys.Tsa.RequestTest` checks the request against an authority's
  # own, byte for byte.
  defp encode_varint(value) when value < 128, do: <<value>>
  defp encode_varint(value), do: varint(value, [])

  defp varint(0, acc), do: IO.iodata_to_binary(acc)
  defp varint(value, []), do: varint(Bitwise.bsr(value, 7), [<<Bitwise.band(value, 0x7F)>>])

  defp varint(value, acc),
    do: varint(Bitwise.bsr(value, 7), [<<Bitwise.bor(Bitwise.band(value, 0x7F), 0x80)>> | acc])

  defp encode_length(length) when length < 128, do: <<length>>

  defp encode_length(length) do
    bytes = :binary.encode_unsigned(length)
    <<Bitwise.bor(0x80, byte_size(bytes))::8, bytes::binary>>
  end

  defp read_length!(<<0::1, length::7, rest::binary>>), do: {length, rest}

  defp read_length!(<<1::1, 0::7, _::binary>>),
    do: raise(Error, message: "indefinite length, which DER forbids")

  defp read_length!(<<1::1, 127::7, _::binary>>),
    do: raise(Error, message: "reserved length form 0xFF")

  defp read_length!(<<1::1, count::7, rest::binary>>) when count <= 8 do
    case rest do
      <<0, _::binary>> ->
        raise Error, message: "length with a leading zero octet is not minimal"

      <<octets::binary-size(^count), tail::binary>> ->
        length = :binary.decode_unsigned(octets)

        if length < 128 do
          raise Error, message: "length #{length} encoded in long form is not minimal"
        end

        {length, tail}

      _ ->
        raise Error, message: "length field truncated"
    end
  end

  defp read_length!(<<1::1, count::7, _::binary>>),
    do: raise(Error, message: "length spanning #{count} octets is beyond anything we will parse")

  defp read_length!(<<>>), do: raise(Error, message: "length field truncated")
end
