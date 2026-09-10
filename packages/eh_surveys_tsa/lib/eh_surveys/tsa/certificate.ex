defmodule EhSurveys.Tsa.Certificate do
  @moduledoc """
  The three things verification needs to know about a certificate, using the
  documented `public_key` API and its published include file and nothing else.

  Written out rather than inlined because ADR 0030's criterion 7 is about what
  this package carries forever, and "what we ask of OTP" is most of that
  answer. All of it is `public_key`'s reference API — `pkix_decode_cert/2`,
  `pkix_is_issuer/2`, `pkix_path_validation/3`, `verify/4` — plus the records
  in `public_key/include/OTP-PUB-KEY.hrl`.
  """

  require Record

  Record.defrecordp(
    :otp_certificate,
    :OTPCertificate,
    Record.extract(:OTPCertificate, from_lib: "public_key/include/OTP-PUB-KEY.hrl")
  )

  Record.defrecordp(
    :otp_tbs_certificate,
    :OTPTBSCertificate,
    Record.extract(:OTPTBSCertificate, from_lib: "public_key/include/OTP-PUB-KEY.hrl")
  )

  Record.defrecordp(
    :validity,
    :Validity,
    Record.extract(:Validity, from_lib: "public_key/include/OTP-PUB-KEY.hrl")
  )

  Record.defrecordp(
    :spki,
    :OTPSubjectPublicKeyInfo,
    Record.extract(:OTPSubjectPublicKeyInfo, from_lib: "public_key/include/OTP-PUB-KEY.hrl")
  )

  Record.defrecordp(
    :public_key_algorithm,
    :PublicKeyAlgorithm,
    Record.extract(:PublicKeyAlgorithm, from_lib: "public_key/include/OTP-PUB-KEY.hrl")
  )

  Record.defrecordp(
    :extension,
    :Extension,
    Record.extract(:Extension, from_lib: "public_key/include/OTP-PUB-KEY.hrl")
  )

  @doc "The subject's common name, for messages and for withholding by name."
  @spec common_name(binary()) :: String.t() | nil
  def common_name(der) do
    der
    |> tbs()
    |> otp_tbs_certificate(:subject)
    |> then(fn {:rdnSequence, rdns} -> List.flatten(rdns) end)
    |> Enum.find_value(fn
      {:AttributeTypeAndValue, {2, 5, 4, 3}, value} -> readable(value)
      _ -> nil
    end)
  end

  @doc """
  The public key, in the shape `:public_key.verify/4` wants.

  Two shapes, and the difference is not cosmetic. An RSA key is complete on its
  own. An EC key is a point on a curve, and the point without the curve is not
  a key: `verify/4` raises `ArgumentError` rather than returning `false`, so
  the mistake looks like a crash in OTP and not like a verification failure.

  Every certificate OpenSSL issues for the local fixtures is RSA, so this was
  wrong and passing until the first token from a real authority arrived signed
  with ECDSA on P-521. That is what `M29`'s single interoperability request
  bought, and the reason the committed fixture set includes a token this
  repository did not produce.
  """
  @spec public_key(binary()) :: term()
  def public_key(der) do
    info = der |> tbs() |> otp_tbs_certificate(:subjectPublicKeyInfo)

    case spki(info, :subjectPublicKey) do
      {:ECPoint, _} = point ->
        {point, info |> spki(:algorithm) |> public_key_algorithm(:parameters)}

      key ->
        key
    end
  end

  @doc """
  Whether the certificate's own validity contains `moment`.

  This exists because `:public_key.pkix_path_validation/3` has no option for
  the moment to judge validity at — its options are `max_path_length`,
  `verify_fun` and the policy set — and it judges against
  `calendar:universal_time()` inside `pubkey_cert:validate_time/3`. Which is
  correct for a TLS handshake and wrong for a record: a token is evidence about
  `genTime`, so the question is whether the signer was trusted **then**, not
  whether it is trusted now. `EhSurveys.Tsa.ExpiredTest` is that sentence made
  executable, in both directions.
  """
  @spec valid_at?(binary(), DateTime.t()) :: boolean()
  def valid_at?(der, %DateTime{} = moment) do
    case validity_period(der) do
      {:ok, {from, until}} ->
        DateTime.compare(moment, from) != :lt and DateTime.compare(moment, until) != :gt

      :error ->
        false
    end
  end

  @doc """
  The certificate's validity period, as two moments, or `:error`.

  `:error` rather than a raise, because the only caller is the message a
  refusal carries and a certificate whose dates cannot be read is exactly the
  certificate that refusal is about. A function that raised there would replace
  "this certificate was not valid then" with a stack trace.
  """
  @spec validity_period(binary()) :: {:ok, {DateTime.t(), DateTime.t()}} | :error
  def validity_period(der) do
    period = der |> tbs() |> otp_tbs_certificate(:validity)

    with {:ok, from} <- moment_of(validity(period, :notBefore)),
         {:ok, until} <- moment_of(validity(period, :notAfter)) do
      {:ok, {from, until}}
    else
      :error -> :error
    end
  end

  @doc """
  The extended key usages the certificate declares, and whether the extension
  is critical.

  `:absent` when there is no such extension, which is a different answer from
  an extension declaring nothing: RFC 3161 §2.3 requires the extension to be
  present, to carry `id-kp-timeStamping` and to carry nothing else.
  """
  @spec extended_key_usage(binary()) :: {:ok, [String.t()], boolean()} | :absent
  def extended_key_usage(der) do
    extensions = der |> tbs() |> otp_tbs_certificate(:extensions)

    case extensions do
      list when is_list(list) ->
        Enum.find_value(list, :absent, fn ext ->
          case extension(ext, :extnID) do
            {2, 5, 29, 37} ->
              {:ok, Enum.map(extension(ext, :extnValue), &dotted/1), extension(ext, :critical)}

            _ ->
              nil
          end
        end)

      _ ->
        :absent
    end
  end

  @doc """
  The identifier of an `Extension` record, as `:public_key` hands one to a
  `verify_fun`.

  Needed because `:public_key.pkix_path_validation/3` does not understand
  `extKeyUsage`: it treats it as an extension it cannot process and, since a
  TSA certificate must mark it **critical** (RFC 3161 §2.3), the default
  handling fails the path with `:unknown_critical_extension`. Every certificate
  a timestamp authority issues therefore fails OTP's path validation unless the
  caller recognises that one extension itself. Which is a fair division of
  labour — OTP validates paths, not purposes — but it is not discoverable from
  the documentation, and a package that missed it would fail against every
  authority rather than some.
  """
  @spec extension_id(tuple()) :: String.t()
  def extension_id(ext), do: ext |> extension(:extnID) |> dotted()

  @doc "Whether `issuer` issued `cert`, by `:public_key`'s own rule."
  @spec issued_by?(binary(), binary()) :: boolean()
  def issued_by?(cert, issuer), do: :public_key.pkix_is_issuer(cert, issuer)

  @doc "Whether the certificate is its own issuer, which a trust anchor is."
  @spec self_issued?(binary()) :: boolean()
  def self_issued?(der), do: :public_key.pkix_is_issuer(der, der)

  @doc """
  The certificate's `issuer` and `serialNumber` in the encoding a CMS
  `IssuerAndSerialNumber` carries them, so that a signer can be matched by the
  bytes the token names rather than by a re-rendered string.
  """
  @spec issuer_and_serial(binary()) :: {binary(), integer()}
  def issuer_and_serial(der) do
    tbs = tbs(der)
    issuer = :public_key.pkix_encode(:Name, otp_tbs_certificate(tbs, :issuer), :otp)
    {issuer, otp_tbs_certificate(tbs, :serialNumber)}
  end

  @doc "The certificate's `subjectKeyIdentifier`, or `nil` when it has none."
  @spec subject_key_identifier(binary()) :: binary() | nil
  def subject_key_identifier(der) do
    extensions = der |> tbs() |> otp_tbs_certificate(:extensions)

    case extensions do
      list when is_list(list) ->
        Enum.find_value(list, fn ext ->
          case extension(ext, :extnID) do
            {2, 5, 29, 14} -> extension(ext, :extnValue)
            _ -> nil
          end
        end)

      _ ->
        nil
    end
  end

  defp tbs(der), do: der |> :public_key.pkix_decode_cert(:otp) |> otp_certificate(:tbsCertificate)

  defp dotted(oid) when is_tuple(oid),
    do: oid |> Tuple.to_list() |> Enum.map_join(".", &Integer.to_string/1)

  defp readable({:printableString, value}), do: to_string(value)
  defp readable({:utf8String, value}), do: to_string(value)
  defp readable({:teletexString, value}), do: to_string(value)
  defp readable(value) when is_list(value) or is_binary(value), do: to_string(value)
  defp readable(_), do: nil

  # RFC 5280 §4.1.2.5.1: a two-digit year of 50 or more is 19xx and anything
  # below is 20xx. The two digits are checked *before* they are turned into a
  # number, and that is not belt and braces: `parse/1` below already refuses a
  # `notAfter` that is not digits, and this function used to raise
  # `ArgumentError` from the century computation one line before reaching it —
  # so the certificate that could not be read crashed `valid_at?/2` instead of
  # being invalid. A fix that stops at the first failing case leaves the
  # second.
  defp moment_of({:utcTime, value}) do
    case to_string(value) do
      <<yy::binary-2, rest::binary>> = text ->
        if digits?(yy) do
          century = if String.to_integer(yy) >= 50, do: "19", else: "20"
          parse("#{century}#{yy}#{rest}")
        else
          _unreadable = text
          :error
        end

      _shorter ->
        :error
    end
  end

  defp moment_of({:generalTime, value}), do: parse(to_string(value))
  defp moment_of(_), do: :error

  # `UTCTime` and `GeneralizedTime` are ASN.1 *string* types, so a certificate
  # can decode cleanly and still carry `notAfter` = "ABCDEFGHIJKLZ". Digits are
  # checked before conversion and an out-of-range date is `:error` rather than
  # an exception: `valid_at?/2` ends in a question mark and has to answer with a
  # boolean — `false`, because a certificate whose dates cannot be read is not
  # valid at any moment — and `verify/4` has to answer with a tuple.
  defp parse(
         <<y::binary-4, mo::binary-2, d::binary-2, h::binary-2, mi::binary-2, s::binary-2, "Z">> =
           text
       ) do
    with true <- digits?(binary_part(text, 0, 14)),
         {:ok, naive} <-
           NaiveDateTime.new(
             String.to_integer(y),
             String.to_integer(mo),
             String.to_integer(d),
             String.to_integer(h),
             String.to_integer(mi),
             String.to_integer(s)
           ) do
      {:ok, DateTime.from_naive!(naive, "Etc/UTC")}
    else
      _ -> :error
    end
  end

  defp parse(_), do: :error

  defp digits?(text), do: for(<<byte <- text>>, do: byte) |> Enum.all?(&(&1 in ?0..?9))
end
