defmodule EhSurveys.Tsa.Rfc3161 do
  @moduledoc """
  The object identifiers RFC 3161 and its neighbours name, and the mapping
  between a hash algorithm's identifier and this library's own tag.

  Dotted decimal throughout, because that is how the documents write them: a
  reader comparing this module to RFC 3161 should not have to translate.
  """

  @content_type_signed_data "1.2.840.113549.1.7.2"
  @content_type_tst_info "1.2.840.113549.1.9.16.1.4"
  @attr_content_type "1.2.840.113549.1.9.3"
  @attr_message_digest "1.2.840.113549.1.9.4"
  @attr_signing_certificate_v2 "1.2.840.113549.1.9.16.2.47"
  @attr_signing_certificate "1.2.840.113549.1.9.16.2.12"
  @kp_time_stamping "1.3.6.1.5.5.7.3.8"
  @extended_key_usage "2.5.29.37"

  @hashes %{
    "1.3.14.3.2.26" => {:sha, "sha1"},
    "2.16.840.1.101.3.4.2.1" => {:sha256, "sha256"},
    "2.16.840.1.101.3.4.2.2" => {:sha384, "sha384"},
    "2.16.840.1.101.3.4.2.3" => {:sha512, "sha512"}
  }

  @signatures %{
    "1.2.840.113549.1.1.1" => {:rsa, nil},
    "1.2.840.113549.1.1.11" => {:rsa, :sha256},
    "1.2.840.113549.1.1.12" => {:rsa, :sha384},
    "1.2.840.113549.1.1.13" => {:rsa, :sha512},
    "1.2.840.10045.4.3.2" => {:ecdsa, :sha256},
    "1.2.840.10045.4.3.3" => {:ecdsa, :sha384},
    "1.2.840.10045.4.3.4" => {:ecdsa, :sha512}
  }

  @doc "`id-signedData`, the only CMS content type a token may carry."
  @spec signed_data() :: String.t()
  def signed_data, do: @content_type_signed_data

  @doc "`id-ct-TSTInfo`, the encapsulated content of a timestamp token."
  @spec tst_info() :: String.t()
  def tst_info, do: @content_type_tst_info

  @doc "The `content-type` signed attribute (RFC 5652 §11.1)."
  @spec attr_content_type() :: String.t()
  def attr_content_type, do: @attr_content_type

  @doc "The `message-digest` signed attribute (RFC 5652 §11.2)."
  @spec attr_message_digest() :: String.t()
  def attr_message_digest, do: @attr_message_digest

  @doc "The ESS `signingCertificateV2` attribute (RFC 5035)."
  @spec attr_signing_certificate_v2() :: String.t()
  def attr_signing_certificate_v2, do: @attr_signing_certificate_v2

  @doc "The older ESS `signingCertificate` attribute, SHA-1 only (RFC 2634)."
  @spec attr_signing_certificate() :: String.t()
  def attr_signing_certificate, do: @attr_signing_certificate

  @doc "`id-kp-timeStamping`, which RFC 3161 §2.3 requires of a TSA certificate."
  @spec kp_time_stamping() :: String.t()
  def kp_time_stamping, do: @kp_time_stamping

  @doc "The `extKeyUsage` extension."
  @spec extended_key_usage() :: String.t()
  def extended_key_usage, do: @extended_key_usage

  @doc """
  The digest algorithm an identifier names: the atom `:crypto` wants, and the
  name `EhSurveys.Integrity` tags a digest with.

  The second half is the whole reason this map is here rather than inlined. A
  token states its imprint's algorithm as an OID; a record states its digest's
  algorithm as `sha256:` in text (`canon-v1` §7.3). "This token is over this
  record" is the equality between those two, and an equality between an OID and
  a text tag has to go through a table somebody wrote down.
  """
  @spec hash(String.t()) :: {:ok, atom(), String.t()} | :error
  def hash(oid) do
    case Map.fetch(@hashes, oid) do
      {:ok, {atom, name}} -> {:ok, atom, name}
      :error -> :error
    end
  end

  @doc "The identifier for a hash algorithm, by the name a digest is tagged with."
  @spec hash_oid(String.t()) :: {:ok, String.t()} | :error
  def hash_oid(name) do
    case Enum.find(@hashes, fn {_oid, {_atom, tag}} -> tag == name end) do
      {oid, _} -> {:ok, oid}
      nil -> :error
    end
  end

  @doc """
  The signature scheme and, where the identifier fixes it, the digest.

  `rsaEncryption` fixes no digest, which is why the answer is a pair and why
  `EhSurveys.Tsa.Verify` falls back to the signer's own `digestAlgorithm`.
  """
  @spec signature(String.t()) :: {:ok, atom(), atom() | nil} | :error
  def signature(oid) do
    case Map.fetch(@signatures, oid) do
      {:ok, {scheme, digest}} -> {:ok, scheme, digest}
      :error -> :error
    end
  end
end
