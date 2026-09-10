defmodule Spike.InteropTest do
  @moduledoc """
  Criterion 1, against a real authority rather than against OpenSSL.

  `mix spike.interop` made one request and wrote what came back into
  `fixtures/`. Everything here reads those files, so the finding is permanent
  and the network is never touched again — which is also why the interop task
  is not part of the suite.
  """
  use ExUnit.Case, async: true

  alias Spike.Archive
  alias Spike.Certificate
  alias Spike.Fixtures
  alias Spike.Rfc3161
  alias Spike.Rfc3161.Token
  alias Spike.Rfc3161.Verify

  setup do
    {:ok, token} = "interop.tst" |> Fixtures.read() |> Token.parse()

    %{
      token: token,
      digest: "interop-digest.txt" |> Fixtures.read() |> String.trim(),
      anchor: Fixtures.certificate("interop-anchor.crt")
    }
  end

  test "a real authority's token parses and verifies", %{
    token: token,
    digest: digest,
    anchor: anchor
  } do
    assert {:ok, verdict} = Verify.verify(token, digest, Archive.new(anchors: [anchor]))
    assert verdict.signer == "www.freetsa.org"
    assert verdict.judged_at == token.tst_info.gen_time
  end

  test "it is signed with ECDSA on P-521, which no local fixture is", %{
    token: token,
    digest: digest,
    anchor: anchor
  } do
    # This is what the one request bought. Every certificate OpenSSL issued for
    # this spike is RSA, so `Spike.Certificate.public_key/1` returned an EC
    # point without its curve and `:public_key.verify/4` raised
    # `ArgumentError` — a crash rather than a `false`, in the one code path a
    # verifier must never be wrong in. The suite was green throughout.
    assert token.signer_info.signature_algorithm == "1.2.840.10045.4.3.4"
    assert token.signer_info.digest_algorithm == "2.16.840.1.101.3.4.2.3"

    # The signer is the certificate in the token that is not the root; the root
    # itself is RSA, which is a normal mixed chain and a reminder that the key
    # to reach for is the signer's.
    signer = Enum.find(token.certificates, &(not Certificate.self_issued?(&1)))
    assert {{:ECPoint, _point}, _curve} = Certificate.public_key(signer)

    assert {:ok, _} = Verify.verify(token, digest, Archive.new(anchors: [anchor]))
  end

  test "it carries the older ESS attribute, not signingCertificateV2", %{token: token} do
    # RFC 2634's `signingCertificate`, hashed with SHA-1 and still in service.
    # A verifier that only understood RFC 5035 would accept this token without
    # checking which certificate the signer committed to, which is a check
    # silently not happening rather than a failure.
    assert Token.attribute(token, Rfc3161.attr_signing_certificate()) != []
    assert Token.attribute(token, Rfc3161.attr_signing_certificate_v2()) == []
  end

  test "it states no accuracy, so the reader must claim none", %{token: token} do
    # `nil`, not zero. The authority made no claim about how close `genTime` is
    # to the moment it stamped, and a reader reporting `0` would have invented
    # a precision on its behalf.
    assert Token.Accuracy.microseconds(token.tst_info.accuracy) == nil
  end

  test "its genTime has no fractional part at all", %{token: token} do
    # A third width, after the two OpenSSL produced. `canon-v1` §6.8's exactly
    # three digits is a rule about `submitted_at`, and this is the evidence
    # that applying it to a `genTime` would rewrite what an authority wrote.
    assert token.tst_info.gen_time_text == "20260910185617Z"
    refute String.contains?(token.tst_info.gen_time_text, ".")
  end

  test "its root is in no operating-system trust store", %{anchor: anchor} do
    # Criterion 5's sharpest illustration, and it came for free. This authority
    # runs its own root, so `:public_key.cacerts_get()` does not contain it and
    # the token chains to nothing the host already trusts. Archiving the anchor
    # is therefore a decision somebody makes and records — not a copy from a
    # store that happens to have it.
    store =
      Enum.map(:public_key.cacerts_get(), fn
        {:cert, der, _decoded} -> der
        der when is_binary(der) -> der
      end)

    refute anchor in store
    assert Certificate.self_issued?(anchor)
  end

  test "the token verifies against nothing else", %{token: token, anchor: anchor} do
    assert {:error, {:imprint, :different_bytes}} =
             Verify.verify(
               token,
               EhSurveys.Integrity.digest("not what was stamped"),
               Archive.new(anchors: [anchor])
             )
  end
end
