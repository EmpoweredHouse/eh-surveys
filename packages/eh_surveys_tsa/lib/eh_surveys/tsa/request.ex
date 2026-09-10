defmodule EhSurveys.Tsa.Request do
  @moduledoc """
  Builds a `TimeStampReq` over a digest this library already computed.

  This is the easy half, and it is short because that is all the easy half is.
  Which is itself the finding that decided where the seam falls: RFC 3161
  §2.4.1's request is a five-member `SEQUENCE`, and everything expensive about
  the protocol is on the way back (ADR 0030).

  It builds **bytes**, and posts nothing. `docs/design.md` §4 keeps transport
  out of the library, and the boundary is visible here: what an authority wants
  is a `POST` of `application/timestamp-query`, and a host that has an HTTP
  client has already solved that. `EhSurveys.Timestamp.Client` is the seam and
  `EhSurveys.Tsa.Client.Httpc` is one implementation of it, for a host that
  would rather not write one — but a library that *only* shipped one would be
  choosing the host's client, its retry policy, its proxy configuration and its
  observability, for a request made once per record.
  """

  alias EhSurveys.Tsa.Der
  alias EhSurveys.Tsa.Rfc3161

  @doc """
  The DER of a request over `tagged`, a digest in `EhSurveys.Integrity`'s form.

  Returns the request bytes and the nonce it carries, because a caller has to
  keep the nonce to check the answer echoes it.

  Options:

    * `:nonce` — a large integer the authority must echo, or `nil` for none.
      Defaults to 64 random bits. It defends the round trip and nothing after
      it: once a token is at rest the nonce proves nothing, which is why the
      archival list does not carry one.
    * `:cert_req` — whether the authority must return its certificate.
      Defaults to `true`, and `false` is the shape the archive exists for: a
      token with no certificates is verifiable only from one.
    * `:policy` — a requested policy identifier, omitted by default.
  """
  @spec build(String.t(), keyword()) ::
          {:ok, binary(), non_neg_integer() | nil} | {:error, term()}
  def build(tagged, opts \\ []) do
    with {:ok, name, digest} <- split(tagged),
         {:ok, oid} <- algorithm_oid(name) do
      nonce = Keyword.get_lazy(opts, :nonce, &random_nonce/0)
      cert_req = Keyword.get(opts, :cert_req, true)
      policy = Keyword.get(opts, :policy)

      imprint =
        Der.encode_sequence([
          Der.encode_sequence([Der.encode_oid(oid), Der.encode(0x05, <<>>)]),
          Der.encode_octet_string(digest)
        ])

      members =
        [Der.encode_integer(1), imprint] ++
          if(policy, do: [Der.encode_oid(policy)], else: []) ++
          if(nonce, do: [Der.encode_integer(nonce)], else: []) ++
          if(cert_req, do: [Der.encode_boolean(true)], else: [])

      {:ok, Der.encode_sequence(members), nonce}
    end
  end

  @doc "The media type an authority accepts a request as, per RFC 3161 §3.4."
  @spec content_type() :: String.t()
  def content_type, do: "application/timestamp-query"

  @doc "The media type an authority answers with, per RFC 3161 §3.4."
  @spec response_content_type() :: String.t()
  def response_content_type, do: "application/timestamp-reply"

  defp random_nonce, do: :crypto.bytes_to_integer(:crypto.strong_rand_bytes(8))

  defp split(tagged) when is_binary(tagged) do
    case String.split(tagged, ":", parts: 2) do
      [name, hex] ->
        case Base.decode16(hex, case: :lower) do
          {:ok, digest} -> {:ok, name, digest}
          :error -> {:error, {:digest, :not_lowercase_hex}}
        end

      _ ->
        {:error, {:digest, :untagged}}
    end
  end

  defp algorithm_oid(name) do
    case Rfc3161.hash_oid(name) do
      {:ok, oid} -> {:ok, oid}
      :error -> {:error, {:digest, {:unknown_algorithm, name}}}
    end
  end
end
