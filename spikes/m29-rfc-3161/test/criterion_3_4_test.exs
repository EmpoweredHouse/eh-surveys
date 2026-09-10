defmodule Spike.Criterion34Test do
  @moduledoc """
  Criteria 3 and 4 — the half the verdict rests on.
  """
  use ExUnit.Case, async: false

  alias Spike.Archive
  alias Spike.Certificate
  alias Spike.Der
  alias Spike.Fixtures
  alias Spike.Rfc3161
  alias Spike.Rfc3161.Verify

  describe "criterion 3 — the signature verifies from archived material alone" do
    test "a token verifies with no network application even running" do
      # `inets` and `ssl` are started for one thing in this project, the single
      # interoperability request. Stopping them and verifying anyway is the
      # cheapest honest demonstration that the verification path reaches
      # nothing: if a CRL fetch or an OCSP round trip were hiding in it, this
      # would fail rather than merely be slow.
      Application.stop(:inets)
      Application.stop(:ssl)

      on_exit(fn ->
        Application.ensure_all_started(:ssl)
        Application.ensure_all_started(:inets)
      end)

      assert {:ok, verdict} =
               Verify.verify(
                 Fixtures.token("live"),
                 Fixtures.payload_digest(),
                 Fixtures.archive()
               )

      assert verdict.signer == "M29 Spike TSA (live)"
      assert verdict.anchor == "M29 Spike Root CA"
      assert verdict.chain == ["M29 Spike Issuing CA", "M29 Spike TSA (live)"]
    end

    test "trust comes only from the archive's anchors, never from the host's store" do
      # The fixture root is in no operating-system trust store, which is why the
      # positive case above already proves the store is not consulted. This is
      # the other direction: with the anchor withheld the same chain refuses,
      # so trust is not being found somewhere else.
      assert {:error, {:chain, {:no_path_to_anchor, "M29 Spike Issuing CA"}}} =
               Verify.verify(
                 Fixtures.token("live"),
                 Fixtures.payload_digest(),
                 Archive.new(anchors: [], certificates: [Fixtures.certificate("sub.crt")])
               )
    end

    test "an intermediate offered as an anchor is not a path to the real one" do
      # Anchors and believed certificates are separate fields for this reason.
      # The intermediate is a perfectly good certificate and a host that
      # archived it as an anchor would have shortened its own chain by one
      # link without noticing.
      assert {:ok, verdict} =
               Verify.verify(
                 Fixtures.token("live"),
                 Fixtures.payload_digest(),
                 Archive.new(anchors: [Fixtures.certificate("sub.crt")], certificates: [])
               )

      assert verdict.anchor == "M29 Spike Issuing CA"
      assert verdict.chain == ["M29 Spike TSA (live)"]
    end

    test "the signature is over the signed attributes, re-tagged and not re-encoded" do
      token = Fixtures.token("live")
      attrs = token.signer_info.signed_attrs

      assert attrs.tag == Der.context_tag(0)
      assert token.signer_info.signed_attrs_der == Der.encode(Der.set_tag(), attrs.contents)

      # Identical but for the tag byte and, where the length crosses 127, the
      # length octets — which is exactly why re-tagging is safe and
      # re-encoding would not be.
      assert byte_size(token.signer_info.signed_attrs_der) == byte_size(attrs.raw)

      assert binary_part(token.signer_info.signed_attrs_der, 1, byte_size(attrs.raw) - 1) ==
               binary_part(attrs.raw, 1, byte_size(attrs.raw) - 1)
    end

    test "a perturbed signature, imprint or content is refused" do
      token = Fixtures.token("live")
      digest = Fixtures.payload_digest()
      archive = Fixtures.archive()

      flipped = %{
        token
        | signer_info: %{token.signer_info | signature: flip(token.signer_info.signature)}
      }

      assert {:error, {:signature, :invalid}} = Verify.verify(flipped, digest, archive)

      moved = %{token | encapsulated: token.encapsulated <> " "}

      assert {:error, {:attribute, {:message_digest, :mismatch}}} =
               Verify.verify(moved, digest, archive)

      assert {:error, {:imprint, :different_bytes}} =
               Verify.verify(token, EhSurveys.Integrity.digest("not the record"), archive)
    end

    test "the ESS attribute commits to a certificate, not merely to a key" do
      # `stale` and `live` are different certificates. Swapping the archive's
      # copy does not help an attacker, because `signingCertificateV2` hashes
      # the certificate — but the check has to be there, and this asserts it is
      # by pointing the token's identifier at the other certificate.
      token = Fixtures.token("stale")
      identifier = Certificate.issuer_and_serial(Fixtures.certificate("live.crt"))

      swapped = %{
        token
        | certificates: [Fixtures.certificate("live.crt")],
          signer_info: %{
            token.signer_info
            | identifier: {:issuer_and_serial, elem(identifier, 0), elem(identifier, 1)}
          }
      }

      assert {:error, {:attribute, {:signing_certificate, :names_another_certificate}}} =
               Verify.verify(swapped, Fixtures.payload_digest(), Fixtures.archive())
    end

    test "a certificate without timeStamping as its only critical purpose is refused" do
      # RFC 3161 §2.3. The intermediate is a CA certificate with no extended
      # key usage at all, which is the shape a substituted signer would have.
      #
      # Two assertions, because the order of the checks is itself the finding:
      # with the ESS attribute present the substitution never reaches the key
      # usage, since `signingCertificateV2` already commits to one certificate.
      # A token that carries no ESS attribute — which RFC 3161 permits — has
      # only the extended key usage standing between it and a CA certificate
      # signing timestamps, so both checks have to be there.
      token = Fixtures.token("bare")
      identifier = Certificate.issuer_and_serial(Fixtures.certificate("sub.crt"))

      pointed_at_a_ca = %{
        token
        | signer_info: %{
            token.signer_info
            | identifier: {:issuer_and_serial, elem(identifier, 0), elem(identifier, 1)}
          }
      }

      assert {:error, {:attribute, {:signing_certificate, :names_another_certificate}}} =
               Verify.verify(pointed_at_a_ca, Fixtures.payload_digest(), Fixtures.archive())

      without_ess = %{
        pointed_at_a_ca
        | signer_info: %{
            pointed_at_a_ca.signer_info
            | attributes:
                Map.drop(pointed_at_a_ca.signer_info.attributes, [
                  Rfc3161.attr_signing_certificate_v2(),
                  Rfc3161.attr_signing_certificate()
                ])
          }
      }

      assert {:error, {:key_usage, :absent}} =
               Verify.verify(without_ess, Fixtures.payload_digest(), Fixtures.archive())
    end

    test "what OTP is asked for is documented API, and one gap is handled here" do
      # Criterion 7's evidence in executable form. `pkix_path_validation/3`
      # does not process `extKeyUsage`, and RFC 3161 §2.3 requires a TSA
      # certificate to mark it critical — so OTP hands it back as an
      # unprocessed critical extension and the default handling fails every
      # timestamp certificate there is.
      {:ok, usages, critical} = Certificate.extended_key_usage(Fixtures.certificate("live.crt"))
      assert usages == [Rfc3161.kp_time_stamping()]
      assert critical

      strict =
        {fn
           _certificate, {:bad_cert, :cert_expired}, state -> {:valid, state}
           _certificate, {:bad_cert, reason}, _state -> {:fail, reason}
           _certificate, {:extension, _extension}, state -> {:unknown, state}
           _certificate, :valid, state -> {:valid, state}
           _certificate, :valid_peer, state -> {:valid, state}
         end, []}

      assert {:error, {:bad_cert, :unknown_critical_extension}} =
               :public_key.pkix_path_validation(
                 Fixtures.certificate("root.crt"),
                 [Fixtures.certificate("sub.crt"), Fixtures.certificate("live.crt")],
                 verify_fun: strict
               )
    end
  end

  describe "criterion 4 — a token whose certificate has expired still verifies" do
    setup do
      %{
        token: Fixtures.token("stale"),
        digest: Fixtures.payload_digest(),
        archive: Fixtures.archive()
      }
    end

    test "the signer certificate really is expired, so the criterion is not vacuous", %{
      token: token
    } do
      signer = Fixtures.certificate("stale.crt")
      assert {:ok, {_from, until}} = Certificate.validity_period(signer)

      refute Certificate.valid_at?(signer, DateTime.utc_now())
      assert DateTime.compare(until, DateTime.utc_now()) == :lt

      # And the token was stamped while it was valid, which is what makes the
      # archived chain able to answer at all.
      assert Certificate.valid_at?(signer, token.tst_info.gen_time)
    end

    test "it verifies when validity is judged at genTime", %{
      token: token,
      digest: digest,
      archive: archive
    } do
      assert {:ok, verdict} = Verify.verify(token, digest, archive)
      assert verdict.signer == "M29 Spike TSA (stale)"
      assert verdict.judged_at == token.tst_info.gen_time
      assert verdict.gen_time == token.tst_info.gen_time
    end

    test "and the same token, same archive, fails when judged at wall-clock now", %{
      token: token,
      digest: digest,
      archive: archive
    } do
      # Both assertions in one test on purpose. "The expired token verifies" is
      # something a verifier that checks nothing also passes; the pair is the
      # criterion, and a regression that collapsed the two moments into one
      # would fail here whichever way it collapsed them.
      assert {:ok, _} = Verify.verify(token, digest, archive)

      assert {:error, {:certificate_not_valid_at, "M29 Spike TSA (stale)", _at, _period}} =
               Verify.verify(token, digest, archive, validity_at: {:moment, DateTime.utc_now()})
    end

    test "a token stamped after its signer expired is refused at genTime too", %{
      digest: digest,
      archive: archive
    } do
      # The other direction, and the one a naive verifier gets right by
      # accident: judging at genTime is not a way of accepting anything. A
      # token claiming a moment outside its signer's validity is refused, so
      # `:gen_time` is a different question rather than a weaker one.
      token = Fixtures.token("stale")
      later = %{token | tst_info: %{token.tst_info | gen_time: ~U[2030-01-01 00:00:00.000Z]}}

      assert {:error, {:certificate_not_valid_at, "M29 Spike TSA (stale)", _at, _period}} =
               Verify.verify(later, digest, archive)
    end

    test "the verdict says which moment it judged, so a reader cannot mistake it", %{
      token: token,
      digest: digest,
      archive: archive
    } do
      # A moment inside the signer's window, but not `genTime`, so that the
      # verdict has to distinguish the two rather than echo one of them.
      moment = DateTime.add(token.tst_info.gen_time, 1, :millisecond)

      assert {:ok, verdict} =
               Verify.verify(token, digest, archive, validity_at: {:moment, moment})

      assert verdict.judged_at == moment
      assert verdict.gen_time != moment
    end
  end

  defp flip(<<first, rest::binary>>), do: <<Bitwise.bxor(first, 0x01), rest::binary>>
end
