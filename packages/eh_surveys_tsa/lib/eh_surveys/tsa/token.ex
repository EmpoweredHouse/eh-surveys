defmodule EhSurveys.Tsa.Token do
  @moduledoc """
  Parses a timestamp token, and the response that carries one.

  A token is a CMS `SignedData` (RFC 5652) whose encapsulated content is a
  `TSTInfo` (RFC 3161 §2.4.2). Three things this parser keeps that a
  decode-into-records parser would not, and each of them is load-bearing:

  * `signed_attrs` keeps the raw `[0] IMPLICIT` value, because the signature
    was taken over the same octets tagged as a plain `SET OF` and re-tagging
    cannot disagree with the signer about what was signed.
  * `encapsulated` keeps the `TSTInfo` octets, because the `message-digest`
    attribute is a hash of exactly those.
  * every certificate keeps its DER, because a certificate's hash is what the
    ESS `signingCertificateV2` attribute commits to, and because
    `:public_key.pkix_path_validation/3` wants DER anyway.

  `parse/1` is the boundary that meets bytes nobody vouched for, so it returns
  `{:error, reason}` for anything malformed and never raises.
  """

  alias EhSurveys.Tsa.Der
  alias EhSurveys.Tsa.Rfc3161

  defmodule Accuracy do
    @moduledoc """
    The tolerance a `genTime` is stated with, in microseconds.

    Kept as its three separate members as well as a total, because RFC 3161
    §2.4.2 lets an authority state any of them and a reader that reported only
    the total would be unable to say the token stated nothing.
    """
    defstruct seconds: nil, millis: nil, micros: nil

    @type t :: %__MODULE__{
            seconds: non_neg_integer() | nil,
            millis: non_neg_integer() | nil,
            micros: non_neg_integer() | nil
          }

    @doc """
    The tolerance in microseconds, or `nil` when the token stated none.

    `nil` is not zero. A token with no accuracy makes no claim about how close
    `genTime` is to the moment it was generated, and reporting zero would
    invent a precision.
    """
    @spec microseconds(t()) :: non_neg_integer() | nil
    def microseconds(%__MODULE__{seconds: nil, millis: nil, micros: nil}), do: nil

    def microseconds(%__MODULE__{} = accuracy) do
      stated(accuracy.seconds) * 1_000_000 + stated(accuracy.millis) * 1_000 +
        stated(accuracy.micros)
    end

    # A struct pattern in a function head carries no field types, so the
    # arithmetic above has to establish for itself that it is over integers —
    # otherwise a total in microseconds could be a float, which is not a
    # tolerance anybody stated.
    defp stated(nil), do: 0
    defp stated(value) when is_integer(value) and value >= 0, do: value
  end

  defmodule TstInfo do
    @moduledoc "The `TSTInfo` a token encapsulates, RFC 3161 §2.4.2."
    @enforce_keys [:version, :policy, :hash_algorithm, :hashed_message, :serial, :gen_time]
    defstruct [
      :version,
      :policy,
      :hash_algorithm,
      :hashed_message,
      :serial,
      :gen_time,
      :gen_time_text,
      :accuracy,
      :ordering,
      :nonce,
      :tsa_name
    ]

    @type t :: %__MODULE__{
            version: integer(),
            policy: String.t(),
            hash_algorithm: String.t(),
            hashed_message: binary(),
            serial: integer(),
            gen_time: DateTime.t(),
            gen_time_text: String.t(),
            accuracy: EhSurveys.Tsa.Token.Accuracy.t(),
            ordering: boolean(),
            nonce: integer() | nil,
            tsa_name: binary() | nil
          }
  end

  defmodule SignerInfo do
    @moduledoc "The one `SignerInfo` a token may carry, RFC 3161 §2.4.2."
    @enforce_keys [:version, :identifier, :digest_algorithm, :signature_algorithm, :signature]
    defstruct [
      :version,
      :identifier,
      :digest_algorithm,
      :signature_algorithm,
      :signature,
      :signed_attrs,
      :signed_attrs_der,
      attributes: %{}
    ]

    @typedoc """
    How the token names its signer. Both forms occur in the wild, and a
    verifier that handled one would fail against half of the authorities.
    """
    @type signer_identifier ::
            {:issuer_and_serial, binary(), integer()} | {:subject_key_identifier, binary()}

    @type t :: %__MODULE__{
            version: integer(),
            identifier: signer_identifier(),
            digest_algorithm: String.t(),
            signature_algorithm: String.t(),
            signature: binary(),
            signed_attrs: EhSurveys.Tsa.Der.t() | nil,
            signed_attrs_der: binary() | nil,
            attributes: %{optional(String.t()) => [EhSurveys.Tsa.Der.t()]}
          }
  end

  @enforce_keys [:der, :tst_info, :signer_info, :encapsulated]
  defstruct [:der, :tst_info, :signer_info, :encapsulated, certificates: []]

  @type t :: %__MODULE__{
          der: binary(),
          tst_info: TstInfo.t(),
          signer_info: SignerInfo.t(),
          encapsulated: binary(),
          certificates: [binary()]
        }

  @doc """
  Parses a bare token — a CMS `ContentInfo`, which is what an authority's
  `-token_out` and a `.tst` file hold.
  """
  @spec parse(binary()) :: {:ok, t()} | {:error, term()}
  def parse(der) when is_binary(der), do: Der.reading(fn -> {:ok, parse!(der)} end)

  @doc """
  Parses a `TimeStampResp` — the status and the token, RFC 3161 §2.4.2.

  **Two statuses carry a token**: `granted` (0) and `grantedWithMods` (1), and
  both are accepted here. A caller is not told which, and that is the honest
  reading rather than an oversight — what "with modifications" means is that
  the authority did not use every field of the request as given, and what the
  token asserts is checked against the record regardless. Every other status is
  an error carrying the integer and any free text the authority sent, because a
  caller deciding whether to retry needs the authority's own words more than it
  needs ours.
  """
  @spec parse_response(binary()) :: {:ok, t()} | {:error, term()}
  def parse_response(der) when is_binary(der) do
    Der.reading(fn ->
      response = Der.read_only!(der)
      Der.assert_tag!(response, Der.sequence_tag(), "TimeStampResp")

      case Der.children!(response) do
        [status | rest] ->
          with :ok <- check_status(status) do
            case rest do
              [token] -> parse(token.raw)
              [] -> {:error, {:response, :no_token}}
              _ -> {:error, {:response, :unexpected_members}}
            end
          end

        [] ->
          {:error, {:response, :empty}}
      end
    end)
  end

  @doc """
  Parses whichever of the two an authority's bytes turn out to be.

  A host's HTTP client hands back a `TimeStampResp`; a token stored on its own
  — OpenSSL's `-token_out`, a `.tst` file, a row in somebody's old table — is a
  bare `ContentInfo`. Both reach `EhSurveys.Tsa.accept/3`, so the shape is read
  rather than assumed: a `TimeStampResp` opens with a `PKIStatusInfo`, which is
  a `SEQUENCE`, and a `ContentInfo` opens with its content type, which is an
  `OBJECT IDENTIFIER`. Neither can be mistaken for the other, and anything
  that is neither is refused rather than guessed at.
  """
  @spec parse_any(binary()) :: {:ok, t()} | {:error, term()}
  def parse_any(der) when is_binary(der) do
    Der.reading(fn ->
      outer = Der.read_only!(der)
      Der.assert_tag!(outer, Der.sequence_tag(), "TimeStampResp or ContentInfo")

      case Der.children!(outer) do
        [%Der{tag: 0x06} | _rest] -> parse(der)
        [%Der{tag: 0x30} | _rest] -> parse_response(der)
        _other -> {:error, {:bytes, :neither_a_response_nor_a_token}}
      end
    end)
  end

  @doc """
  The values of one signed attribute, by identifier, or `[]` when absent.

  A list because RFC 5652 gives an attribute a `SET OF` value, and a verifier
  that took the first would accept a token carrying two contradictory
  `message-digest` values.
  """
  @spec attribute(t(), String.t()) :: [Der.t()]
  def attribute(%__MODULE__{signer_info: %SignerInfo{attributes: attributes}}, oid),
    do: Map.get(attributes, oid, [])

  defp check_status(status) do
    Der.assert_tag!(status, Der.sequence_tag(), "PKIStatusInfo")

    case Der.children!(status) do
      [value | rest] ->
        case Der.integer!(value) do
          granted when granted in [0, 1] ->
            :ok

          other ->
            {:error, {:response, {:status, other, status_text(rest)}}}
        end

      [] ->
        {:error, {:response, :empty_status}}
    end
  end

  # `statusString PKIFreeText ::= SEQUENCE SIZE (1..MAX) OF UTF8String`. Carried
  # into the error because an authority's own words about a refusal are more
  # use to whoever reads the log than the integer beside them.
  defp status_text([]), do: nil

  defp status_text([free_text | _]) do
    case free_text do
      %Der{tag: 0x30} = sequence ->
        sequence
        |> Der.children!()
        |> Enum.filter(&(&1.tag == 0x0C))
        |> Enum.map_join(" ", & &1.contents)

      _ ->
        nil
    end
  end

  defp parse!(der) do
    content_info = Der.read_only!(der)
    Der.assert_tag!(content_info, Der.sequence_tag(), "ContentInfo")

    [content_type, wrapper] = Der.children!(content_info)

    unless Der.oid!(content_type) == Rfc3161.signed_data() do
      raise Der.Error,
        message: "ContentInfo is #{Der.oid!(content_type)}, not id-signedData"
    end

    Der.assert_tag!(wrapper, Der.context_tag(0), "ContentInfo content")
    signed_data = Der.read_only!(wrapper.contents)
    Der.assert_tag!(signed_data, Der.sequence_tag(), "SignedData")

    [_version, _digest_algorithms, encap | tail] = Der.children!(signed_data)

    {certificates, signer_infos} = split_tail!(tail)
    encapsulated = encapsulated!(encap)

    %__MODULE__{
      der: der,
      encapsulated: encapsulated,
      certificates: certificates,
      tst_info: tst_info!(encapsulated),
      signer_info: signer_info!(signer_infos)
    }
  end

  # `certificates [0] IMPLICIT` and `crls [1] IMPLICIT` are both optional and
  # both precede `signerInfos`, so the tail has to be read by tag rather than
  # by position. Getting this wrong is how a parser ends up reading a CRL as a
  # signer.
  defp split_tail!(tail) do
    certificates =
      case Enum.find(tail, &(&1.tag == Der.context_tag(0))) do
        nil ->
          []

        set ->
          set
          |> Der.children!()
          |> Enum.filter(&(&1.tag == Der.sequence_tag()))
          |> Enum.map(& &1.raw)
      end

    signer_infos =
      case Enum.find(tail, &(&1.tag == Der.set_tag())) do
        nil -> raise Der.Error, message: "SignedData has no signerInfos"
        set -> Der.children!(set)
      end

    {certificates, signer_infos}
  end

  defp encapsulated!(encap) do
    Der.assert_tag!(encap, Der.sequence_tag(), "EncapsulatedContentInfo")

    case Der.children!(encap) do
      [type, wrapper] ->
        unless Der.oid!(type) == Rfc3161.tst_info() do
          raise Der.Error,
            message: "encapsulated content is #{Der.oid!(type)}, not id-ct-TSTInfo"
        end

        Der.assert_tag!(wrapper, Der.context_tag(0), "eContent")
        wrapper.contents |> Der.read_only!() |> Der.octet_string!()

      [type] ->
        raise Der.Error,
          message: "token has no eContent, only #{Der.oid!(type)} — it is a detached signature"
    end
  end

  defp tst_info!(der) do
    info = Der.read_only!(der)
    Der.assert_tag!(info, Der.sequence_tag(), "TSTInfo")

    [version, policy, imprint, serial, gen_time | optional] = Der.children!(info)

    {algorithm, hashed} = message_imprint!(imprint)
    {moment, text} = Der.generalized_time!(gen_time)

    %TstInfo{
      version: Der.integer!(version),
      policy: Der.oid!(policy),
      hash_algorithm: algorithm,
      hashed_message: hashed,
      serial: Der.integer!(serial),
      gen_time: moment,
      gen_time_text: text,
      accuracy: accuracy!(optional),
      ordering: ordering!(optional),
      nonce: nonce!(optional),
      tsa_name: tsa_name!(optional)
    }
  end

  @doc """
  The algorithm identifier and hashed message of a `MessageImprint`.

  Public because "this token is over this record" is asserted over it directly,
  and because a request's imprint and a token's imprint are the same structure.
  """
  @spec message_imprint!(Der.t()) :: {String.t(), binary()}
  def message_imprint!(imprint) do
    Der.assert_tag!(imprint, Der.sequence_tag(), "MessageImprint")
    [algorithm, hashed] = Der.children!(imprint)
    Der.assert_tag!(algorithm, Der.sequence_tag(), "AlgorithmIdentifier")
    [oid | _parameters] = Der.children!(algorithm)

    {Der.oid!(oid), Der.octet_string!(hashed)}
  end

  defp accuracy!(optional) do
    case Enum.find(optional, &(&1.tag == Der.sequence_tag())) do
      nil ->
        %Accuracy{}

      sequence ->
        Enum.reduce(Der.children!(sequence), %Accuracy{}, fn member, accuracy ->
          cond do
            member.tag == 0x02 -> %{accuracy | seconds: tolerance!(Der.integer!(member))}
            member.tag == 0x80 -> %{accuracy | millis: :binary.decode_unsigned(member.contents)}
            member.tag == 0x81 -> %{accuracy | micros: :binary.decode_unsigned(member.contents)}
            true -> accuracy
          end
        end)
    end
  end

  # `INTEGER` is signed and `Accuracy`'s seconds member is read as one, so a
  # token can carry `seconds: -1`. A negative tolerance is not a tolerance, and
  # refusing it here rather than where it is summed matters: `microseconds/1`
  # is public, documented to answer a non-negative integer or `nil`, and a
  # caller displaying an accuracy is not the place to find out. The two smaller
  # members are read unsigned and cannot be negative.
  defp tolerance!(seconds) when seconds >= 0, do: seconds

  defp tolerance!(seconds) do
    raise Der.Error, message: "Accuracy states #{seconds} seconds, which is not a tolerance"
  end

  defp ordering!(optional) do
    case Enum.find(optional, &(&1.tag == 0x01)) do
      nil -> false
      value -> Der.boolean!(value)
    end
  end

  defp nonce!(optional) do
    case Enum.find(optional, &(&1.tag == 0x02)) do
      nil -> nil
      value -> Der.integer!(value)
    end
  end

  # `tsa [0] EXPLICIT GeneralName`. Kept as the raw name rather than decoded to
  # a string: it is informative, RFC 3161 §2.4.2 says the identity that counts
  # is the certificate's, and a decoder for every `GeneralName` form would be
  # code carrying no weight.
  defp tsa_name!(optional) do
    case Enum.find(optional, &(&1.tag == Der.context_tag(0))) do
      nil -> nil
      value -> value.contents
    end
  end

  defp signer_info!([signer]) do
    Der.assert_tag!(signer, Der.sequence_tag(), "SignerInfo")
    [version, sid, digest_algorithm | tail] = Der.children!(signer)

    {signed_attrs, tail} =
      case tail do
        [%Der{tag: 0xA0} = attrs | rest] -> {attrs, rest}
        rest -> {nil, rest}
      end

    [signature_algorithm, signature | _unsigned] = tail

    %SignerInfo{
      version: Der.integer!(version),
      identifier: identifier!(sid),
      digest_algorithm: algorithm_oid!(digest_algorithm, "digestAlgorithm"),
      signature_algorithm: algorithm_oid!(signature_algorithm, "signatureAlgorithm"),
      signature: Der.octet_string!(signature),
      signed_attrs: signed_attrs,
      signed_attrs_der: signed_attrs && Der.retag(signed_attrs, Der.set_tag()),
      attributes: attributes!(signed_attrs)
    }
  end

  defp signer_info!(signers) do
    raise Der.Error,
      message: "token carries #{length(signers)} signers; RFC 3161 §2.4.2 permits exactly one"
  end

  defp identifier!(%Der{tag: 0x30} = sid) do
    [issuer, serial] = Der.children!(sid)
    {:issuer_and_serial, issuer.raw, Der.integer!(serial)}
  end

  defp identifier!(%Der{tag: 0x80} = sid), do: {:subject_key_identifier, sid.contents}

  defp identifier!(%Der{tag: tag}) do
    raise Der.Error,
      message: "SignerIdentifier has tag 0x#{Integer.to_string(tag, 16)}, which is neither form"
  end

  defp algorithm_oid!(algorithm, what) do
    Der.assert_tag!(algorithm, Der.sequence_tag(), what)
    [oid | _] = Der.children!(algorithm)
    Der.oid!(oid)
  end

  defp attributes!(nil), do: %{}

  defp attributes!(attrs) do
    attrs
    |> Der.children!()
    |> Enum.reduce(%{}, fn attribute, acc ->
      Der.assert_tag!(attribute, Der.sequence_tag(), "Attribute")
      [oid, values] = Der.children!(attribute)
      Der.assert_tag!(values, Der.set_tag(), "AttributeValue")

      Map.update(acc, Der.oid!(oid), Der.children!(values), &(&1 ++ Der.children!(values)))
    end)
  end
end
