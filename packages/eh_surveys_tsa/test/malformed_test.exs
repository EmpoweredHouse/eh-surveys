defmodule EhSurveys.Tsa.MalformedTest do
  @moduledoc """
  Every refusal the reader and the verifier can make, exercised.

  These are the branches a corpus of real tokens cannot reach: no authority
  emits two signers, a detached signature or an attribute carrying two
  contradictory values. They are also the branches that matter most, because
  this is the code that meets bytes nobody vouched for — and an unexercised
  refusal is a branch nobody has ever run in the module standing between a
  record and a verdict about it.

  Two properties are asserted throughout rather than once. Nothing raises:
  `EhSurveys.Tsa.Token.parse/1` and `EhSurveys.Tsa.Verify.verify/4` are the
  functions a host calls on stored bytes, and
  `EhSurveys.Integrity.verify/2`'s rule applies — a verification that raised
  would turn "this cannot be checked" into an outage on a page that was only
  trying to display a record. And each refusal says *which* thing is wrong,
  because "malformed" sends a reader to the token and "different bytes" sends
  them to the record.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Integrity
  alias EhSurveys.Tsa.Archive
  alias EhSurveys.Tsa.Builder
  alias EhSurveys.Tsa.Certificate
  alias EhSurveys.Tsa.Der
  alias EhSurveys.Tsa.Fixtures
  alias EhSurveys.Tsa.Rfc3161
  alias EhSurveys.Tsa.Token
  alias EhSurveys.Tsa.Verify

  defp malformed!(der, message) do
    assert {:error, {:malformed, reported}} = Token.parse(der)
    assert reported =~ message
  end

  describe "the ContentInfo and the SignedData" do
    test "a content type that is not id-signedData is named in the refusal" do
      malformed!(
        Builder.content_info(Builder.signed_data(), content_type: Rfc3161.tst_info()),
        "not id-signedData"
      )
    end

    test "a SignedData with no signerInfos at all is refused" do
      malformed!(
        Builder.content_info(Builder.signed_data(omit_signers: true)),
        "no signerInfos"
      )
    end

    test "two signers are refused, and the count is reported" do
      two = [Builder.signer_info(), Builder.signer_info(signature: "another")]

      malformed!(
        Builder.content_info(Builder.signed_data(signers: two)),
        "carries 2 signers"
      )
    end

    test "encapsulated content that is not a TSTInfo is named" do
      malformed!(
        Builder.content_info(Builder.signed_data(encapsulated_type: Rfc3161.signed_data())),
        "not id-ct-TSTInfo"
      )
    end

    test "a detached signature is refused as one, rather than as a missing member" do
      # A `SignedData` with no `eContent` is a legitimate CMS structure and a
      # useless timestamp: there is nothing for the `message-digest` attribute
      # to be a digest of.
      malformed!(
        Builder.content_info(Builder.signed_data(encapsulated: :detached)),
        "detached signature"
      )
    end

    test "certificates and CRLs are read by tag, not by position" do
      # `certificates [0]` and `crls [1]` are both optional and both precede
      # `signerInfos`, so a parser reading the tail by position ends up reading
      # a CRL as a signer.
      der =
        Builder.content_info(
          Builder.signed_data(certificates: [Fixtures.certificate("live.crt")])
        )

      assert {:ok, token} = Token.parse(der)
      assert token.certificates == [Fixtures.certificate("live.crt")]
    end
  end

  describe "the SignerInfo" do
    test "both SignerIdentifier forms are read" do
      # ADR 0030: both occur in the wild, and a verifier that handled one would
      # fail against half of the authorities.
      assert {:ok, token} = Token.parse(Builder.content_info(Builder.signed_data()))
      assert {:issuer_and_serial, _issuer, 7} = token.signer_info.identifier

      identified = Builder.signer_info(identifier: :subject_key_identifier)

      assert {:ok, token} =
               Token.parse(Builder.content_info(Builder.signed_data(signers: [identified])))

      assert token.signer_info.identifier ==
               {:subject_key_identifier, "a key identifier"}
    end

    test "a SignerIdentifier in neither form is refused, and the tag is reported" do
      neither = Builder.signer_info(identifier: {:tag, 0x83})

      malformed!(
        Builder.content_info(Builder.signed_data(signers: [neither])),
        "tag 0x83, which is neither form"
      )
    end

    test "a signer with no signed attributes parses, and fails verification" do
      # Parsing and verifying are different questions. A `SignerInfo` may omit
      # `signedAttrs` and still be a `SignerInfo`; what it cannot be is a
      # timestamp, because the signature is taken over those attributes.
      unsigned = Builder.signer_info(signed_attrs: :omit)

      assert {:ok, token} =
               Token.parse(Builder.content_info(Builder.signed_data(signers: [unsigned])))

      assert token.signer_info.signed_attrs == nil
      assert token.signer_info.signed_attrs_der == nil
      assert token.signer_info.attributes == %{}

      assert {:error, {:attribute, {:missing, :content_type}}} =
               Verify.verify(token, imprint_digest(), Fixtures.archive())
    end
  end

  describe "the TSTInfo's optional members" do
    test "every absence is an absence rather than a default" do
      assert {:ok, token} = Token.parse(Builder.content_info(Builder.signed_data()))
      info = token.tst_info

      assert Token.Accuracy.microseconds(info.accuracy) == nil
      assert info.ordering == false
      assert info.nonce == nil
      assert info.tsa_name == nil
    end

    test "a negative accuracy is refused where it is read, not where it is summed" do
      # `INTEGER` is signed, so a token can carry `seconds: -1`. It is refused
      # at parse time because `Accuracy.microseconds/1` is public and documented
      # to answer a non-negative integer or `nil` — and a caller displaying a
      # tolerance is the wrong place to discover that a token stated a negative
      # one.
      encapsulated = Builder.tst_info(accuracy: {-1, nil, nil})

      malformed!(
        Builder.content_info(Builder.signed_data(encapsulated: encapsulated)),
        "which is not a tolerance"
      )

      # Zero is a tolerance, and a stated zero is a different fact from a
      # stated nothing.
      assert {:ok, token} =
               Token.parse(
                 Builder.content_info(
                   Builder.signed_data(encapsulated: Builder.tst_info(accuracy: {0, nil, nil}))
                 )
               )

      assert Token.Accuracy.microseconds(token.tst_info.accuracy) == 0
    end

    test "microseconds are read, and a member this reader does not know is ignored" do
      encapsulated =
        Builder.tst_info(
          accuracy: {nil, nil, 250},
          accuracy_extra: [Der.encode(0x85, "something later")],
          ordering: false,
          nonce: 99,
          tsa_name: "a name"
        )

      assert {:ok, token} =
               Token.parse(Builder.content_info(Builder.signed_data(encapsulated: encapsulated)))

      assert token.tst_info.accuracy.micros == 250
      assert Token.Accuracy.microseconds(token.tst_info.accuracy) == 250
      assert token.tst_info.ordering == false
      assert token.tst_info.nonce == 99
      assert token.tst_info.tsa_name == "a name"
    end
  end

  describe "the response" do
    test "a response with no token, and one with too many, are told apart" do
      assert {:error, {:response, :no_token}} =
               Token.parse_response(Builder.response(status: 0, tokens: :none))

      assert {:error, {:response, :unexpected_members}} =
               Token.parse_response(
                 Builder.response(
                   status: 0,
                   tokens: [
                     Builder.content_info(Builder.signed_data()),
                     Builder.content_info(Builder.signed_data())
                   ]
                 )
               )
    end

    test "an empty PKIStatusInfo, and an empty response, are refused" do
      assert {:error, {:response, :empty_status}} = Token.parse_response(Builder.response())

      assert {:error, {:response, :empty}} =
               Token.parse_response(Der.encode_sequence([]))
    end

    test "granted and granted-with-modifications both carry a token" do
      for status <- [0, 1] do
        assert {:ok, _token} = Token.parse_response(Builder.response(status: status))
      end
    end

    test "a refusal carries the authority's own words, or nothing where it gave none" do
      assert {:error, {:response, {:status, 2, "policy not supported"}}} =
               Token.parse_response(Builder.response(status: {2, "policy not supported"}))

      assert {:error, {:response, {:status, 5, nil}}} =
               Token.parse_response(Builder.response(status: 5))

      # Free text that is not a `SEQUENCE OF UTF8String` is reported as no
      # text rather than as a second failure: the status integer is the fact,
      # and the words are a courtesy.
      assert {:error, {:response, {:status, 2, nil}}} =
               Token.parse_response(Builder.response(status: {2, :not_a_sequence}))
    end

    test "parse_any reads either, and refuses anything else" do
      assert {:ok, _} = Token.parse_any(Builder.response(status: 0))
      assert {:ok, _} = Token.parse_any(Builder.content_info(Builder.signed_data()))

      assert {:error, {:bytes, :neither_a_response_nor_a_token}} =
               Token.parse_any(Der.encode_sequence([Der.encode_integer(1)]))

      assert {:error, {:malformed, _}} = Token.parse_any(<<0x04, 0x01, ?a>>)
    end
  end

  describe "the signed attributes" do
    test "a missing content-type or message-digest is named" do
      assert {:error, {:attribute, {:missing, :content_type}}} =
               Verify.verify(built(signed_attrs: []), imprint_digest(), Fixtures.archive())

      assert {:error, {:attribute, {:missing, :message_digest}}} =
               Verify.verify(
                 built(signed_attrs: [content_type()]),
                 imprint_digest(),
                 Fixtures.archive()
               )
    end

    test "two values for one attribute is no answer, and says how many" do
      # RFC 5652 gives an attribute a `SET OF` value, so a verifier that took
      # the first would accept a token carrying two contradictory ones.
      assert {:error, {:attribute, {:content_type, {:multiple, 2}}}} =
               Verify.verify(
                 built(
                   signed_attrs: [
                     Builder.attribute(Rfc3161.attr_content_type(), [
                       Der.encode_oid(Rfc3161.tst_info()),
                       Der.encode_oid(Rfc3161.signed_data())
                     ])
                   ]
                 ),
                 imprint_digest(),
                 Fixtures.archive()
               )

      assert {:error, {:attribute, {:message_digest, {:multiple, 2}}}} =
               Verify.verify(
                 built(
                   signed_attrs: [
                     content_type(),
                     Builder.attribute(Rfc3161.attr_message_digest(), [
                       Der.encode_octet_string("one"),
                       Der.encode_octet_string("two")
                     ])
                   ]
                 ),
                 imprint_digest(),
                 Fixtures.archive()
               )
    end

    test "a content-type naming something else is named" do
      assert {:error, {:attribute, {:content_type, oid}}} =
               Verify.verify(
                 built(
                   signed_attrs: [
                     Builder.attribute(Rfc3161.attr_content_type(), [
                       Der.encode_oid(Rfc3161.signed_data())
                     ])
                   ]
                 ),
                 imprint_digest(),
                 Fixtures.archive()
               )

      assert oid == Rfc3161.signed_data()
    end

    test "a message-digest over other octets is a mismatch" do
      assert {:error, {:attribute, {:message_digest, :mismatch}}} =
               Verify.verify(
                 built(signed_attrs: [content_type(), message_digest("not the content")]),
                 imprint_digest(),
                 Fixtures.archive()
               )
    end

    test "two ESS attributes of either version are refused" do
      ski = Certificate.subject_key_identifier(Fixtures.certificate("live.crt"))

      for oid <- [Rfc3161.attr_signing_certificate_v2(), Rfc3161.attr_signing_certificate()] do
        token =
          built(
            identifier: {:ski, ski},
            signed_attrs: [
              content_type(),
              message_digest(Builder.tst_info()),
              Builder.attribute(oid, [ess(), ess()])
            ]
          )

        assert {:error, {:attribute, {kind, :multiple}}} =
                 Verify.verify(token, imprint_digest(), Fixtures.archive())

        assert kind in [:signing_certificate, :signing_certificate_v2]
      end

      # And an ESS attribute naming a certificate that is not the signer is
      # refused rather than skipped: without the check, a signer holding the
      # same key under a different certificate — a different validity window,
      # a different issuer — would satisfy every other check here.
      naming_another =
        built(
          identifier: {:ski, ski},
          signed_attrs: [
            content_type(),
            message_digest(Builder.tst_info()),
            Builder.attribute(Rfc3161.attr_signing_certificate_v2(), [ess()])
          ]
        )

      assert {:error, {:attribute, {:signing_certificate, :names_another_certificate}}} =
               Verify.verify(naming_another, imprint_digest(), Fixtures.archive())
    end
  end

  describe "finding the signer" do
    test "a signer nobody has is reported by whichever form named it" do
      assert {:error, {:signer, {:not_found, {:issuer_and_serial, 7}}}} =
               Verify.verify(
                 built(signed_attrs: [content_type(), message_digest(Builder.tst_info())]),
                 imprint_digest(),
                 Fixtures.archive()
               )

      assert {:error, {:signer, {:not_found, {:subject_key_identifier, "a key identifier"}}}} =
               Verify.verify(
                 built(
                   identifier: :subject_key_identifier,
                   signed_attrs: [content_type(), message_digest(Builder.tst_info())]
                 ),
                 imprint_digest(),
                 Fixtures.archive()
               )
    end

    test "a signer is found by its subjectKeyIdentifier when the token names one that way" do
      # The other half of ADR 0030's "both forms occur": a token identifying by
      # key rather than by issuer and serial finds the same certificate.
      ski = Certificate.subject_key_identifier(Fixtures.certificate("live.crt"))

      token =
        built(
          identifier: {:ski, ski},
          signed_attrs: [content_type(), message_digest(Builder.tst_info())]
        )

      # "Found" looks like this from here: the lookup does not refuse, and the
      # refusal that follows is about a later check. Asserting *which* later
      # check would tie this test to the fixture generator's calendar, which is
      # a different subject.
      assert {:error, reason} = key_usage_or_later(token)
      refute match?({:signer, _}, reason)
    end
  end

  describe "the key usage" do
    test "an extension that is not critical is refused" do
      # RFC 3161 §2.3 requires *critical*, and this is the quiet mistake: OTP
      # hands an unrecognised **critical** extension back to the caller and
      # accepts a non-critical one without a word, so a verifier that did not
      # check for itself would take this certificate.
      assert {:key_usage, :not_critical} = usage_refusal("loose")
    end

    test "a certificate declaring more than time stamping is refused" do
      assert {:key_usage, {:not_only_time_stamping, usages}} = usage_refusal("broad")

      assert Rfc3161.kp_time_stamping() in usages
      assert length(usages) == 2
    end

    test "no extension at all is a different answer from an empty one" do
      # `:absent` rather than `{:ok, [], _}`: RFC 3161 §2.3 requires the
      # extension to be present, and a CA certificate that never claimed to be
      # a timestamp authority is a different failure from one that claims it
      # badly.
      assert {:key_usage, :absent} = usage_refusal("sub")
      assert Certificate.extended_key_usage(Fixtures.certificate("root.crt")) == :absent
    end
  end

  describe "algorithms nobody here can compute" do
    test "an imprint algorithm this release does not know is named" do
      encapsulated = Builder.tst_info(algorithm: "1.2.840.113549.2.5")

      token =
        built(
          encapsulated: encapsulated,
          signed_attrs: [content_type(), message_digest(encapsulated)]
        )

      assert {:error, {:algorithm, {:unknown_hash, "1.2.840.113549.2.5"}}} =
               Verify.verify(token, imprint_digest(), Fixtures.archive())
    end

    test "a digest that is not tagged, or not hex, is refused before any of that" do
      token = Fixtures.token("live")

      assert {:error, {:digest, :untagged}} =
               Verify.verify(token, String.duplicate("a", 64), Fixtures.archive())

      assert {:error, {:digest, :not_lowercase_hex}} =
               Verify.verify(token, "sha256:NOTHEX", Fixtures.archive())
    end

    test "the OID table answers :error for an algorithm it does not carry" do
      assert Rfc3161.hash("1.2.3.4") == :error
      assert Rfc3161.hash_oid("md5") == :error
      assert Rfc3161.signature("1.2.3.4") == :error
    end
  end

  describe "the chain" do
    test "a chain longer than anything real is refused rather than followed" do
      # Not reachable from a real archive, and that is the point: a pool of
      # cross-signed certificates can make `climb/5` walk further than any
      # authority's chain, and an unbounded climb over host-supplied data is
      # not something to find out about in production.
      direct = Fixtures.certificate("direct.crt")

      token =
        built(
          identifier: {:ski, Certificate.subject_key_identifier(direct)},
          signed_attrs: [content_type(), message_digest(Builder.tst_info())]
        )

      # `twin.crt` is a second self-signed certificate carrying the root's own
      # distinguished name — a re-keyed CA reissuing itself, which happens. Each
      # is the other's issuer by name, and the signer chains into that name, so
      # a climb with no anchor to stop it alternates between them.
      archive =
        Archive.new(
          anchors: [],
          certificates: [
            direct,
            Fixtures.certificate("root.crt"),
            Fixtures.certificate("twin.crt")
          ]
        )

      assert {:error, {:chain, :too_long}} =
               Verify.verify(token, imprint_digest(), archive)
    end

    test "a certificate whose validity cannot be read is refused, with that said" do
      # The refusal's message asks the certificate for its period, and the
      # certificate that cannot answer is exactly the one being refused — so
      # the message says so rather than raising while composing itself.
      assert {:error, {:certificate_not_valid_at, _name, _at, period}} =
               Verify.verify(
                 Fixtures.token("stamp1"),
                 Fixtures.stamped_digest(),
                 Fixtures.archive(),
                 validity_at: {:moment, ~U[2019-01-01 00:00:00Z]}
               )

      assert match?({_from, _until}, period)
    end
  end

  # --- helpers ---------------------------------------------------------------

  defp built(opts) do
    encapsulated = Keyword.get_lazy(opts, :encapsulated, fn -> Builder.tst_info() end)

    signer =
      Builder.signer_info(
        identifier: identifier(Keyword.get(opts, :identifier, :issuer_and_serial)),
        signed_attrs: Keyword.get(opts, :signed_attrs, :default)
      )

    der =
      Builder.content_info(Builder.signed_data(encapsulated: encapsulated, signers: [signer]))

    {:ok, token} = Token.parse(der)

    case Keyword.get(opts, :identifier) do
      {:ski, ski} ->
        %{token | signer_info: %{token.signer_info | identifier: {:subject_key_identifier, ski}}}

      _other ->
        token
    end
  end

  defp identifier({:ski, _ski}), do: :subject_key_identifier
  defp identifier(other), do: other

  defp content_type do
    Builder.attribute(Rfc3161.attr_content_type(), [Der.encode_oid(Rfc3161.tst_info())])
  end

  defp message_digest(octets) do
    Builder.attribute(Rfc3161.attr_message_digest(), [
      Der.encode_octet_string(:crypto.hash(:sha256, octets))
    ])
  end

  defp ess do
    Der.encode_sequence([
      Der.encode_sequence([
        Der.encode_sequence([Der.encode_octet_string(:crypto.hash(:sha256, "whatever"))])
      ])
    ])
  end

  defp imprint_digest, do: Integrity.digest("bytes")

  # The key-usage check is the sixth of the eight, so reaching it means the five
  # before it passed. The token is built and its signer is a real fixture
  # certificate, found by `subjectKeyIdentifier` so that no signature has to be
  # produced: what is under test is what the certificate declares.
  defp usage_refusal(certificate) do
    der = Fixtures.certificate(certificate <> ".crt")

    token =
      built(
        identifier: {:ski, Certificate.subject_key_identifier(der)},
        signed_attrs: [content_type(), message_digest(Builder.tst_info())]
      )

    archive = Archive.new(anchors: [Fixtures.certificate("root.crt")], certificates: [der])

    assert {:error, refusal} = Verify.verify(token, imprint_digest(), archive)
    refusal
  end

  defp key_usage_or_later(token) do
    Verify.verify(
      token,
      imprint_digest(),
      Archive.new(
        anchors: [Fixtures.certificate("root.crt")],
        certificates: [Fixtures.certificate("live.crt"), Fixtures.certificate("sub.crt")]
      )
    )
  end
end
