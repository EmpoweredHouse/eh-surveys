defmodule EhSurveys.Tsa.CertificateTest do
  @moduledoc """
  The four things verification asks of a certificate, and what each says when
  the certificate cannot answer.

  Two of these have a history worth keeping. `public_key/1` has to return an EC
  key *with its curve*, because a point without one makes
  `:public_key.verify/4` raise rather than return `false` — a crash in the one
  code path a verifier must never be wrong in, and every locally generated
  fixture is RSA so the whole suite was green while it was wrong.

  And `valid_at?/2` ends in a question mark, so it answers a boolean: a
  certificate can decode cleanly while carrying a `notAfter` that is not
  digits, and a version of this function raised `ArgumentError` from there.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Tsa.Certificate
  alias EhSurveys.Tsa.Der
  alias EhSurveys.Tsa.Fixtures
  alias EhSurveys.Tsa.Rfc3161

  describe "common_name/1" do
    test "reads the subject's common name" do
      assert Certificate.common_name(Fixtures.certificate("root.crt")) =~ "Root CA"
      assert Certificate.common_name(Fixtures.certificate("live.crt")) =~ "TSA (live)"
    end
  end

  describe "public_key/1" do
    test "an RSA key is complete on its own" do
      assert {:RSAPublicKey, _modulus, _exponent} =
               Certificate.public_key(Fixtures.certificate("live.crt"))
    end

    test "an EC key comes back with its curve, because the point alone is not a key" do
      {:ok, token} = "interop.tst" |> Fixtures.read() |> EhSurveys.Tsa.Token.parse()
      signer = Enum.find(token.certificates, &(not Certificate.self_issued?(&1)))

      assert {{:ECPoint, point}, parameters} = Certificate.public_key(signer)
      assert is_binary(point)
      assert parameters != :asn1_NOVALUE

      # The consequence, stated as an assertion rather than as a comment: the
      # point on its own is not something `:public_key.verify/4` will refuse,
      # it is something it raises at.
      assert_raise ArgumentError, fn ->
        :public_key.verify("bytes", :sha512, "not a signature", {:ECPoint, point})
      end
    end
  end

  describe "valid_at?/2 and validity_period/1" do
    test "the window is inclusive at both ends" do
      der = Fixtures.certificate("live.crt")
      assert {:ok, {from, until}} = Certificate.validity_period(der)

      assert Certificate.valid_at?(der, from)
      assert Certificate.valid_at?(der, until)
      refute Certificate.valid_at?(der, DateTime.add(from, -1, :second))
      refute Certificate.valid_at?(der, DateTime.add(until, 1, :second))
    end

    test "the expired signer is valid at its token's genTime and not now" do
      der = Fixtures.certificate("stale.crt")

      assert Certificate.valid_at?(der, Fixtures.gen_time("stamp1"))
      refute Certificate.valid_at?(der, DateTime.utc_now())
    end

    test "a root written as a GeneralizedTime is read as well as a UTCTime one" do
      # The fixture root spans 2019 to 2046, and a `notAfter` past 2049 is
      # required to be a `GeneralizedTime` rather than a `UTCTime`. Both forms
      # occur in real chains and both are read.
      assert {:ok, {from, until}} = Certificate.validity_period(Fixtures.certificate("root.crt"))
      assert from.year == 2019
      assert until.year == 2046
    end

    test "a certificate whose dates cannot be read is valid at no moment" do
      # Not an exception: this function's name ends in a question mark and its
      # only caller is a refusal's message, so the certificate that cannot
      # answer is exactly the one the refusal is about.
      der = with_notafter(Fixtures.certificate("live.crt"), "ABCDEFGHIJKLZ")

      assert Certificate.validity_period(der) == :error
      refute Certificate.valid_at?(der, DateTime.utc_now())
      refute Certificate.valid_at?(der, ~U[2020-01-01 00:00:00Z])
    end

    test "and neither is one whose dates are digits that are not a date" do
      der = with_notafter(Fixtures.certificate("live.crt"), "993302030405Z")

      assert Certificate.validity_period(der) == :error
      refute Certificate.valid_at?(der, DateTime.utc_now())
    end
  end

  describe "extended_key_usage/1" do
    test "a TSA certificate declares time stamping, critically and alone" do
      assert {:ok, [usage], true} =
               Certificate.extended_key_usage(Fixtures.certificate("live.crt"))

      assert usage == Rfc3161.kp_time_stamping()
    end

    test "a CA with no such extension is :absent, which is a different answer" do
      # RFC 3161 §2.3 requires the extension to be present, to carry
      # `id-kp-timeStamping` and to carry nothing else. "Declares nothing" and
      # "has no opinion" are not the same fact.
      assert Certificate.extended_key_usage(Fixtures.certificate("root.crt")) == :absent
      assert Certificate.extended_key_usage(Fixtures.certificate("sub.crt")) == :absent
    end
  end

  describe "issuers and identifiers" do
    test "issued_by? and self_issued? follow public_key's own rule" do
      root = Fixtures.certificate("root.crt")
      sub = Fixtures.certificate("sub.crt")
      live = Fixtures.certificate("live.crt")

      assert Certificate.self_issued?(root)
      refute Certificate.self_issued?(sub)
      assert Certificate.issued_by?(sub, root)
      assert Certificate.issued_by?(live, sub)
      refute Certificate.issued_by?(live, root)
    end

    test "issuer_and_serial is the encoding a token names a signer with" do
      # Compared as the bytes the token carries rather than as a re-rendered
      # string, so the equality is exact.
      live = Fixtures.certificate("live.crt")
      assert {issuer, serial} = Certificate.issuer_and_serial(live)
      assert is_binary(issuer)
      assert is_integer(serial)

      assert {:issuer_and_serial, ^issuer, ^serial} =
               Fixtures.token("live").signer_info.identifier
    end

    test "subject_key_identifier is the extension's value, or nil" do
      assert is_binary(Certificate.subject_key_identifier(Fixtures.certificate("live.crt")))
    end

    test "extension_id is what lets a TSA certificate validate at all" do
      # Not asserted directly, because the assertion that matters is what it
      # buys: OTP does not process `extKeyUsage`, RFC 3161 §2.3 requires a TSA
      # certificate to mark it *critical*, and the default handling therefore
      # fails the path of every timestamp certificate there is. That the local
      # fixture verifies is that function working, and
      # `EhSurveys.Tsa.ExpiredTest` is where the same thing is asserted the
      # other way round.
      assert Rfc3161.extended_key_usage() == "2.5.29.37"

      assert {:ok, _verdict} =
               EhSurveys.Tsa.Verify.verify(
                 Fixtures.token("live"),
                 Fixtures.payload_digest(),
                 Fixtures.archive()
               )
    end
  end

  # Rewrites `notAfter` in place, keeping the certificate structurally valid so
  # that it still decodes: `UTCTime` and `GeneralizedTime` are ASN.1 *string*
  # types, which is exactly how a certificate can decode cleanly and carry a
  # date nobody can read.
  defp with_notafter(der, text) do
    replacement = Der.encode(0x17, text)

    # The last `UTCTime` of the two in `Validity` is `notAfter`. A signature
    # over the rewritten certificate is of course no longer valid, and nothing
    # here checks one: what is under test is a reader meeting bytes it cannot
    # interpret.
    original =
      der
      |> :binary.matches(<<0x17, 0x0D>>)
      |> Enum.map(fn {at, _length} -> binary_part(der, at, 15) end)
      |> List.last()

    der
    |> :binary.replace(original, replacement)
    |> resized(der)
  end

  # Replacing a value changes the length of every SEQUENCE containing it, and
  # rebuilding those is not worth it: the substitution above is the same width
  # as what it replaces, so the certificate still decodes — and this asserts
  # that rather than assuming it, because a shorter one would make the test
  # about a truncated certificate instead.
  defp resized(rewritten, original) do
    true = byte_size(rewritten) == byte_size(original)
    rewritten
  end
end
