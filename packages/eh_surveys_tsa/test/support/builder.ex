defmodule EhSurveys.Tsa.Builder do
  @moduledoc """
  Builds a `ContentInfo` out of parts, so that every structural refusal in
  `EhSurveys.Tsa.Token` can be reached.

  No authority produces a token with two signers, a detached signature or a
  `SignerIdentifier` in a form nobody uses — which is exactly why those
  branches need building rather than downloading. A parser's refusals are the
  half a real corpus cannot exercise, and an unexercised refusal in the module
  that meets bytes nobody vouched for is a branch nobody has ever run.

  Nothing here signs anything. A token assembled by this module is malformed
  on purpose and is never expected to verify; what is under test is that the
  reader says *which* thing is wrong.
  """

  alias EhSurveys.Tsa.Der
  alias EhSurveys.Tsa.Rfc3161

  @doc """
  A `ContentInfo` wrapping `signed_data`, with the content type given.

  Options:

    * `:content_type` — the OID, defaulting to `id-signedData`.
  """
  @spec content_info(binary(), keyword()) :: binary()
  def content_info(signed_data, opts \\ []) do
    type = Keyword.get(opts, :content_type, Rfc3161.signed_data())

    Der.encode_sequence([
      Der.encode_oid(type),
      Der.encode(Der.context_tag(0), signed_data)
    ])
  end

  @doc """
  A `SignedData`, from whichever parts a test wants to be wrong.

  Options, each defaulting to something well formed:

    * `:encapsulated` — the `TSTInfo` octets, or `:detached` for a
      `SignedData` with no `eContent` at all.
    * `:encapsulated_type` — the encapsulated content type OID.
    * `:certificates` — DER certificates for the `[0] IMPLICIT` set.
    * `:signers` — already-encoded `SignerInfo` values. `[]` produces the
      empty `SET OF` a token may not have, and two produce the two RFC 3161
      §2.4.2 forbids.
    * `:omit_signers` — leaves the `SET OF` out entirely.
  """
  @spec signed_data(keyword()) :: binary()
  def signed_data(opts \\ []) do
    encapsulated = Keyword.get(opts, :encapsulated, tst_info())
    type = Keyword.get(opts, :encapsulated_type, Rfc3161.tst_info())

    encap =
      case encapsulated do
        :detached ->
          Der.encode_sequence([Der.encode_oid(type)])

        octets ->
          Der.encode_sequence([
            Der.encode_oid(type),
            Der.encode(Der.context_tag(0), Der.encode_octet_string(octets))
          ])
      end

    certificates =
      case Keyword.get(opts, :certificates, []) do
        [] -> []
        list -> [Der.encode(Der.context_tag(0), list)]
      end

    signers =
      if Keyword.get(opts, :omit_signers, false) do
        []
      else
        [Der.encode(Der.set_tag(), Keyword.get_lazy(opts, :signers, fn -> [signer_info()] end))]
      end

    Der.encode_sequence(
      [
        Der.encode_integer(3),
        Der.encode(Der.set_tag(), [])
      ] ++ [encap] ++ certificates ++ signers
    )
  end

  @doc """
  A `TSTInfo`, with the optional members a test asks for and none it does not.

  The defaults are the *smallest* legal `TSTInfo`: no accuracy, no ordering, no
  nonce and no `tsa` name. Which is a shape a real authority produces — one
  does, and the absence of each is a different fact from a zero.

  Options: `:policy`, `:algorithm`, `:hashed_message`, `:serial`, `:gen_time`,
  `:accuracy` (`{seconds, millis, micros}`, any of them `nil`), `:ordering`,
  `:nonce`, `:tsa_name`, `:accuracy_extra` (a member of `Accuracy` this reader
  should ignore).
  """
  @spec tst_info(keyword()) :: binary()
  def tst_info(opts \\ []) do
    algorithm = Keyword.get(opts, :algorithm, "2.16.840.1.101.3.4.2.1")
    hashed = Keyword.get_lazy(opts, :hashed_message, fn -> :crypto.hash(:sha256, "bytes") end)

    imprint =
      Der.encode_sequence([
        Der.encode_sequence([Der.encode_oid(algorithm), Der.encode(0x05, <<>>)]),
        Der.encode_octet_string(hashed)
      ])

    optional =
      accuracy(opts) ++
        ordering(opts) ++
        nonce(opts) ++ tsa_name(opts)

    Der.encode_sequence(
      [
        Der.encode_integer(1),
        Der.encode_oid(Keyword.get(opts, :policy, "1.3.6.1.4.1.99999.30.1")),
        imprint,
        Der.encode_integer(Keyword.get(opts, :serial, 1)),
        Der.encode(0x18, Keyword.get(opts, :gen_time, "20260910185617Z"))
      ] ++ optional
    )
  end

  @doc """
  A `SignerInfo`, with the members a test wants and the shapes it wants them in.

  Options: `:identifier` (`:issuer_and_serial`, `:subject_key_identifier` or
  `{:tag, byte}` for neither form), `:signed_attrs` (a list of already-encoded
  attributes, or `:omit`), `:signature`.
  """
  @spec signer_info(keyword()) :: binary()
  def signer_info(opts \\ []) do
    sid =
      case Keyword.get(opts, :identifier, :issuer_and_serial) do
        :issuer_and_serial ->
          Der.encode_sequence([Der.encode_sequence([]), Der.encode_integer(7)])

        :subject_key_identifier ->
          Der.encode(0x80, "a key identifier")

        {:tag, tag} ->
          Der.encode(tag, <<>>)
      end

    algorithm =
      Der.encode_sequence([
        Der.encode_oid("2.16.840.1.101.3.4.2.1"),
        Der.encode(0x05, <<>>)
      ])

    signed =
      case Keyword.get(opts, :signed_attrs, :default) do
        :omit -> []
        :default -> [Der.encode(Der.context_tag(0), [attribute(Rfc3161.attr_content_type(), [])])]
        attributes -> [Der.encode(Der.context_tag(0), attributes)]
      end

    Der.encode_sequence(
      [Der.encode_integer(1), sid, algorithm] ++
        signed ++
        [
          Der.encode_sequence([
            Der.encode_oid("1.2.840.113549.1.1.11"),
            Der.encode(0x05, <<>>)
          ]),
          Der.encode_octet_string(Keyword.get(opts, :signature, "not a signature"))
        ]
    )
  end

  @doc "One `Attribute`: an identifier and a `SET OF` values."
  @spec attribute(String.t(), [binary()]) :: binary()
  def attribute(oid, values) do
    Der.encode_sequence([Der.encode_oid(oid), Der.encode(Der.set_tag(), values)])
  end

  @doc "A `PKIStatusInfo`-carrying `TimeStampResp`, for whatever status a test wants."
  @spec response(keyword()) :: binary()
  def response(opts \\ []) do
    status =
      case Keyword.get(opts, :status, :omit) do
        :omit -> Der.encode_sequence([])
        {value, text} -> Der.encode_sequence([Der.encode_integer(value), free_text(text)])
        value -> Der.encode_sequence([Der.encode_integer(value)])
      end

    tokens =
      case Keyword.get(opts, :tokens, :one) do
        :none -> []
        :one -> [content_info(signed_data())]
        list -> list
      end

    Der.encode_sequence([status] ++ tokens)
  end

  defp free_text(:not_a_sequence), do: Der.encode_octet_string("not free text")
  defp free_text(words), do: Der.encode_sequence([Der.encode(0x0C, words)])

  defp accuracy(opts) do
    case Keyword.get(opts, :accuracy) do
      nil ->
        []

      {seconds, millis, micros} ->
        members =
          maybe(seconds, &encode_seconds/1) ++
            maybe(millis, &Der.encode(0x80, :binary.encode_unsigned(&1))) ++
            maybe(micros, &Der.encode(0x81, :binary.encode_unsigned(&1))) ++
            Keyword.get(opts, :accuracy_extra, [])

        [Der.encode_sequence(members)]
    end
  end

  # `Der.encode_integer/1` writes non-negative integers only, which is right for
  # everything this package emits. A negative `Accuracy` is not something a
  # library should be able to write and is something a reader has to refuse, so
  # it is encoded here by hand.
  defp encode_seconds(value) when value >= 0, do: Der.encode_integer(value)
  defp encode_seconds(value), do: Der.encode(0x02, <<value::signed-8>>)

  defp maybe(nil, _encode), do: []
  defp maybe(value, encode), do: [encode.(value)]

  defp ordering(opts) do
    case Keyword.get(opts, :ordering) do
      nil -> []
      value -> [Der.encode_boolean(value)]
    end
  end

  defp nonce(opts) do
    case Keyword.get(opts, :nonce) do
      nil -> []
      value -> [Der.encode_integer(value)]
    end
  end

  defp tsa_name(opts) do
    case Keyword.get(opts, :tsa_name) do
      nil -> []
      value -> [Der.encode(Der.context_tag(0), value)]
    end
  end
end
