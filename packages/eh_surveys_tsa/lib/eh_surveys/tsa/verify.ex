defmodule EhSurveys.Tsa.Verify do
  @moduledoc """
  Verifies a timestamp token against a digest and an archive, at a stated
  moment.

  Eight checks, in this order, each of which can refuse:

  1. the imprint is our digest, in our algorithm;
  2. the `content-type` signed attribute is `id-ct-TSTInfo`;
  3. the `message-digest` signed attribute is the digest of the encapsulated
     `TSTInfo`;
  4. a signer certificate is found, by whichever `SignerIdentifier` form the
     token used;
  5. the ESS attribute, in either version, where present, commits to that
     certificate and not another one holding the same key;
  6. the signer's `extKeyUsage` is `id-kp-timeStamping`, critical, and nothing
     else (RFC 3161 §2.3);
  7. every certificate on the chain was valid **at the moment being judged**,
     and the chain validates to an archived anchor;
  8. the signature over the re-tagged `signedAttrs` verifies under the signer's
     key.

  ## The moment

  `:validity_at` decides step 7's moment, and it is the whole substance of this
  module.

  `:gen_time`, the default, judges certificate validity at the token's own
  `genTime`. That is the correct question for a record: the token is evidence
  that the content existed no later than `genTime`, so what matters is whether
  the authority was trusted **then**. A record kept for thirty years outlives
  every certificate in its chain, and a verifier that asked about now would
  report every one of its own records as unverifiable on a Tuesday when a
  certificate quietly rolled over.

  `{:moment, datetime}` judges at a moment the caller names, and passing
  `DateTime.utc_now()` is the naive reading. It is not a mode for production —
  it is here because the failure has to be demonstrated rather than described,
  and a verifier with no way to be wrong is a verifier whose correctness cannot
  be tested. `EhSurveys.Tsa.ExpiredTest` asserts both directions over one
  token, so a regression collapsing the two moments is red whichever way it
  collapses them.

  What neither mode does is trust the clock for the *timestamp*. `genTime` is
  what the authority asserted, `accuracy` is the tolerance it asserted it
  within, and nothing here improves on either.
  """

  alias EhSurveys.Integrity
  alias EhSurveys.Tsa.Archive
  alias EhSurveys.Tsa.Certificate
  alias EhSurveys.Tsa.Der
  alias EhSurveys.Tsa.Rfc3161
  alias EhSurveys.Tsa.Token

  defmodule Verdict do
    @moduledoc """
    What a successful verification establishes, and how.

    `certificates` says where each certificate came from — the token or the
    archive — because "it verified from the archive" is a stronger finding than
    "it verified", and a verdict that did not say which material it used could
    not support the first. It is keyed by each certificate's **tagged digest**
    rather than by its common name: two certificates can carry one name, a
    re-keyed authority reissuing itself is the ordinary way that happens, and a
    map keyed by name would report one origin for two certificates.

    `archive` is the smallest archive this verification would need again: the
    one anchor it reached and the chain it climbed, as DER. It is what
    `EhSurveys.Tsa.stamp/2` stores, so what gets archived is what a
    verification actually consumed rather than everything an authority happened
    to send — which is what makes the withholding tests a claim about the row
    rather than about a list somebody wrote.
    """
    @enforce_keys [
      :gen_time,
      :accuracy,
      :policy,
      :serial,
      :signer,
      :chain,
      :anchor,
      :judged_at,
      :archive
    ]
    defstruct [
      :gen_time,
      :gen_time_text,
      :accuracy,
      :policy,
      :serial,
      :signer,
      :chain,
      :anchor,
      :judged_at,
      :archive,
      :digest_algorithm,
      :signature_algorithm,
      certificates: %{}
    ]

    @type t :: %__MODULE__{
            gen_time: DateTime.t(),
            gen_time_text: String.t(),
            accuracy: non_neg_integer() | nil,
            policy: String.t(),
            serial: integer(),
            signer: String.t() | nil,
            chain: [String.t() | nil],
            anchor: String.t() | nil,
            judged_at: DateTime.t(),
            archive: EhSurveys.Tsa.Archive.t(),
            digest_algorithm: String.t(),
            signature_algorithm: String.t(),
            certificates: %{optional(EhSurveys.Integrity.tagged()) => :token | :archive}
          }
  end

  @max_chain 8

  @doc """
  Verifies `token` as a timestamp over `tagged`, against `archive`.

  Options:

    * `:validity_at` — `:gen_time` (default) or `{:moment, DateTime.t()}`.
  """
  @spec verify(Token.t(), String.t(), Archive.t(), keyword()) ::
          {:ok, Verdict.t()} | {:error, term()}
  def verify(%Token{} = token, tagged, %Archive{} = archive, opts \\ []) do
    # Through the same boundary `Token.parse/1` uses, and for the same reason.
    # Parsing a token does not validate its attribute *values*:
    # `Token.attributes!/1` keeps each one as an unparsed value, so a token
    # whose `content-type` attribute carries an OCTET STRING instead of an
    # object identifier parses cleanly and is only found out here. Without this
    # the checks below would raise out of the one function a host calls on
    # stored bytes.
    Der.reading(fn -> checks(token, tagged, archive, opts) end)
  end

  defp checks(token, tagged, archive, opts) do
    judged_at =
      case Keyword.get(opts, :validity_at, :gen_time) do
        :gen_time -> token.tst_info.gen_time
        {:moment, %DateTime{} = moment} -> moment
      end

    with :ok <- check_imprint(token, tagged),
         :ok <- check_content_type(token),
         :ok <- check_message_digest(token),
         {:ok, signer, origin} <- find_signer(token, archive),
         :ok <- check_signing_certificate(token, signer),
         :ok <- check_key_usage(signer),
         {:ok, chain, anchor, origins} <- build_chain(token, archive, signer, origin),
         :ok <- check_validity([anchor | chain], judged_at),
         :ok <- validate_path(chain, anchor),
         :ok <- check_signature(token, signer) do
      {:ok,
       %Verdict{
         gen_time: token.tst_info.gen_time,
         gen_time_text: token.tst_info.gen_time_text,
         accuracy: Token.Accuracy.microseconds(token.tst_info.accuracy),
         policy: token.tst_info.policy,
         serial: token.tst_info.serial,
         signer: Certificate.common_name(signer),
         chain: Enum.map(chain, &Certificate.common_name/1),
         anchor: Certificate.common_name(anchor),
         judged_at: judged_at,
         archive: %Archive{anchors: [anchor], certificates: chain},
         digest_algorithm: token.signer_info.digest_algorithm,
         signature_algorithm: token.signer_info.signature_algorithm,
         certificates: origins
       }}
    end
  end

  defp check_imprint(token, tagged) do
    info = token.tst_info

    with {:ok, name, raw} <- split(tagged),
         {:ok, atom, imprint_name} <- hash(info.hash_algorithm) do
      # The imprint is checked against itself before it is checked against us,
      # and the order is the point. A `hashedMessage` whose length contradicts
      # the algorithm it names is malformed, and saying so is a different
      # answer from "these are not our bytes" — which is what a
      # length-mismatched imprint would otherwise be reported as, since the
      # comparison below happens to fail on length too. One of those messages
      # sends a reader to the token and the other sends them to the record.
      expected = byte_size(:crypto.hash(atom, ""))
      actual = byte_size(info.hashed_message)

      cond do
        actual != expected ->
          {:error, {:imprint, {:length, imprint_name, actual, expected}}}

        imprint_name != name ->
          {:error, {:imprint, {:algorithm, imprint_name, name}}}

        info.hashed_message != raw ->
          {:error, {:imprint, :different_bytes}}

        true ->
          :ok
      end
    end
  end

  defp check_content_type(token) do
    case Token.attribute(token, Rfc3161.attr_content_type()) do
      [value] ->
        if Der.oid!(value) == Rfc3161.tst_info() do
          :ok
        else
          {:error, {:attribute, {:content_type, Der.oid!(value)}}}
        end

      [] ->
        {:error, {:attribute, {:missing, :content_type}}}

      values ->
        {:error, {:attribute, {:content_type, {:multiple, length(values)}}}}
    end
  end

  defp check_message_digest(token) do
    with {:ok, atom, _name} <- hash(token.signer_info.digest_algorithm) do
      computed = :crypto.hash(atom, token.encapsulated)

      case Token.attribute(token, Rfc3161.attr_message_digest()) do
        [value] ->
          if Der.octet_string!(value) == computed do
            :ok
          else
            {:error, {:attribute, {:message_digest, :mismatch}}}
          end

        [] ->
          {:error, {:attribute, {:missing, :message_digest}}}

        values ->
          {:error, {:attribute, {:message_digest, {:multiple, length(values)}}}}
      end
    end
  end

  # A token may carry its signer, an archive may hold it, and a token with
  # `certReq` false carries nothing at all. The pool is both, and the origin is
  # reported, because "it verified" and "it verified from the archive" are
  # different findings and the archive's minimality is a claim about the
  # second.
  #
  # `archive.anchors` is in this pool to *find* a signer and for nothing else.
  # `build_chain/4` never offers an anchor as a candidate issuer, and nothing
  # here promotes a certificate the token carried into an anchor: a
  # self-signed certificate that arrived with the thing it vouches for vouches
  # for nothing, and an archive whose anchor came out of the response would be
  # a formality.
  defp find_signer(token, archive) do
    pool =
      Enum.map(token.certificates, &{&1, :token}) ++
        Enum.map(archive.certificates ++ archive.anchors, &{&1, :archive})

    case Enum.find(pool, fn {der, _} -> names?(der, token.signer_info.identifier) end) do
      {der, origin} -> {:ok, der, origin}
      nil -> {:error, {:signer, {:not_found, describe(token.signer_info.identifier)}}}
    end
  end

  defp names?(der, {:issuer_and_serial, issuer, serial}),
    do: Certificate.issuer_and_serial(der) == {issuer, serial}

  defp names?(der, {:subject_key_identifier, ski}),
    do: Certificate.subject_key_identifier(der) == ski

  defp describe({:issuer_and_serial, _, serial}), do: {:issuer_and_serial, serial}
  defp describe({:subject_key_identifier, ski}), do: {:subject_key_identifier, ski}

  # RFC 5035. Without it, a signer holding the same key under a different
  # certificate — a different validity window, a different issuer — would
  # satisfy every other check here.
  defp check_signing_certificate(token, signer) do
    case Token.attribute(token, Rfc3161.attr_signing_certificate_v2()) do
      [] ->
        case Token.attribute(token, Rfc3161.attr_signing_certificate()) do
          [] -> :ok
          [value] -> compare_ess_hash(value, signer, "1.3.14.3.2.26")
          _ -> {:error, {:attribute, {:signing_certificate, :multiple}}}
        end

      [value] ->
        compare_ess_hash(value, signer, nil)

      _ ->
        {:error, {:attribute, {:signing_certificate_v2, :multiple}}}
    end
  end

  # `SigningCertificateV2 ::= SEQUENCE { certs SEQUENCE OF ESSCertIDv2, ... }`
  # and `ESSCertIDv2 ::= SEQUENCE { hashAlgorithm DEFAULT sha256, certHash,
  # issuerSerial OPTIONAL }`. Only the first `ESSCertID` is required to be the
  # signer; the rest describe the chain.
  defp compare_ess_hash(value, signer, forced_algorithm) do
    [certs | _] = Der.children!(value)
    [first | _] = Der.children!(certs)

    {algorithm_oid, hash} =
      case Der.children!(first) do
        [%Der{tag: 0x30} = algorithm, hash | _] ->
          [oid | _] = Der.children!(algorithm)
          {Der.oid!(oid), Der.octet_string!(hash)}

        [hash | _] ->
          {forced_algorithm || "2.16.840.1.101.3.4.2.1", Der.octet_string!(hash)}
      end

    with {:ok, atom, _name} <- hash(algorithm_oid) do
      if :crypto.hash(atom, signer) == hash do
        :ok
      else
        {:error, {:attribute, {:signing_certificate, :names_another_certificate}}}
      end
    end
  end

  defp check_key_usage(signer) do
    time_stamping = Rfc3161.kp_time_stamping()

    case Certificate.extended_key_usage(signer) do
      {:ok, [^time_stamping], true} ->
        :ok

      {:ok, [^time_stamping], false} ->
        {:error, {:key_usage, :not_critical}}

      {:ok, usages, _critical} ->
        {:error, {:key_usage, {:not_only_time_stamping, usages}}}

      :absent ->
        {:error, {:key_usage, :absent}}
    end
  end

  defp build_chain(token, archive, signer, origin) do
    pool =
      Enum.map(token.certificates, &{&1, :token}) ++
        Enum.map(archive.certificates, &{&1, :archive})

    climb([signer], pool, archive.anchors, %{identity(signer) => origin}, @max_chain)
  end

  # A certificate's identity here is the digest of its own bytes, not its
  # common name. Two certificates can carry one name and mean different things
  # — a re-keyed authority reissuing itself is the ordinary case, and this
  # package's own fixtures include such a pair — so keying the origins map by
  # name would report one origin for two certificates and quietly understate
  # what the archive supplied. The name stays where it is useful, in `chain`
  # and `signer`, which are for a reader rather than for a lookup.
  defp identity(der), do: Integrity.digest(der)

  defp climb(_chain, _pool, _anchors, _origins, 0), do: {:error, {:chain, :too_long}}

  defp climb([current | _] = chain, pool, anchors, origins, budget) do
    case Enum.find(anchors, &Certificate.issued_by?(current, &1)) do
      nil ->
        candidate =
          Enum.find(pool, fn {der, _} ->
            Certificate.issued_by?(current, der) and der != current
          end)

        case candidate do
          nil ->
            # Two different absences produce this: no archived issuer for the
            # certificate in hand, and an archived chain that reaches a
            # self-issued certificate no anchor matches. Both are the same
            # failure from the archive's point of view — nothing here leads to
            # something trusted — and naming it after the issuer would suggest
            # the fix is a different intermediate when it may be the anchor.
            {:error, {:chain, {:no_path_to_anchor, Certificate.common_name(current)}}}

          {der, from} ->
            climb(
              [der | chain],
              pool,
              anchors,
              Map.put(origins, identity(der), from),
              budget - 1
            )
        end

      anchor ->
        {:ok, chain, anchor, Map.put(origins, identity(anchor), :archive)}
    end
  end

  defp check_validity(certificates, moment) do
    case Enum.find(certificates, &(not Certificate.valid_at?(&1, moment))) do
      nil ->
        :ok

      der ->
        {:error,
         {:certificate_not_valid_at, Certificate.common_name(der), DateTime.to_iso8601(moment),
          period(der)}}
    end
  end

  defp period(der) do
    case Certificate.validity_period(der) do
      {:ok, {from, until}} -> {DateTime.to_iso8601(from), DateTime.to_iso8601(until)}
      :error -> :unreadable_validity_dates
    end
  end

  # `:cert_expired` is accepted here and only here, because `check_validity/2`
  # has already answered that question at the moment that matters, and OTP
  # answers it at `calendar:universal_time()` with no option to say otherwise.
  # Every other reason still fails: this is a narrowing of one check, not a
  # `verify_fun` that says yes.
  defp validate_path(chain, anchor) do
    verify_fun =
      {fn
         _certificate, {:bad_cert, :cert_expired}, state ->
           {:valid, state}

         _certificate, {:bad_cert, reason}, _state ->
           {:fail, reason}

         _certificate, {:extension, extension}, state ->
           # See `EhSurveys.Tsa.Certificate.extension_id/1`: OTP does not process
           # `extKeyUsage`, and a TSA certificate must mark it critical, so the
           # one extension this verifier checks for itself is accepted here and
           # every other unrecognised extension is still left unknown.
           if Certificate.extension_id(extension) == Rfc3161.extended_key_usage() do
             {:valid, state}
           else
             {:unknown, state}
           end

         _certificate, :valid, state ->
           {:valid, state}

         _certificate, :valid_peer, state ->
           {:valid, state}
       end, []}

    # `{:error, {:bad_cert, reason}}` is the only failure `pkix_path_validation/3`
    # documents, so there is no second clause to cover it with: a different
    # shape one day is a `CaseClauseError` inside `EhSurveys.Tsa.Der.reading/1`,
    # which is the boundary that turns it into an answer rather than an outage.
    case :public_key.pkix_path_validation(anchor, chain, verify_fun: verify_fun) do
      {:ok, _chain} -> :ok
      {:error, {:bad_cert, reason}} -> {:error, {:path, reason}}
    end
  end

  defp check_signature(token, signer) do
    %{signature_algorithm: algorithm, digest_algorithm: digest, signature: signature} =
      token.signer_info

    with {:ok, _scheme, fixed} <- signature_scheme(algorithm),
         {:ok, digest_atom, _name} <- hash(digest) do
      # `rsaEncryption` names no digest, so the signer's own `digestAlgorithm`
      # supplies it; `sha256WithRSAEncryption` names one, and it wins.
      digest_type = fixed || digest_atom

      case token.signer_info.signed_attrs_der do
        nil ->
          {:error, {:signature, :no_signed_attributes}}

        signed ->
          if :public_key.verify(signed, digest_type, signature, Certificate.public_key(signer)) do
            :ok
          else
            {:error, {:signature, :invalid}}
          end
      end
    end
  end

  defp split(tagged) do
    case String.split(tagged, ":", parts: 2) do
      [name, hex] ->
        case Base.decode16(hex, case: :lower) do
          {:ok, raw} -> {:ok, name, raw}
          :error -> {:error, {:digest, :not_lowercase_hex}}
        end

      _ ->
        {:error, {:digest, :untagged}}
    end
  end

  defp hash(oid) do
    case Rfc3161.hash(oid) do
      {:ok, atom, name} -> {:ok, atom, name}
      :error -> {:error, {:algorithm, {:unknown_hash, oid}}}
    end
  end

  defp signature_scheme(oid) do
    case Rfc3161.signature(oid) do
      {:ok, scheme, digest} -> {:ok, scheme, digest}
      :error -> {:error, {:algorithm, {:unknown_signature, oid}}}
    end
  end
end
