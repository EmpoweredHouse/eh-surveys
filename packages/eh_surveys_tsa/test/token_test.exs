defmodule EhSurveys.Tsa.TokenTest do
  @moduledoc """
  Reading a token whole, and the binding to one record's digest.

  The easy half, asserted because the hard half is meaningless without it. Two
  members are reached here because they are the two easiest to lose:
  `accuracy`, without which "no later than this moment" claims a precision the
  token never asserted, and the *text* of `genTime`, which has no fixed width
  and would be rewritten by any reader that reformatted it.

  The sharpest assertion in the file is that the request this library builds is
  **bit-identical** to the one an independent implementation builds over the
  same digest. That is a stronger statement than a round trip through our own
  code, and it is what caught a base-128 encoder that parsed every real token
  correctly and encoded one field backwards.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Tsa.Der
  alias EhSurveys.Tsa.Fixtures
  alias EhSurveys.Tsa.Rfc3161
  alias EhSurveys.Tsa.Request
  alias EhSurveys.Tsa.Token
  alias EhSurveys.Tsa.Verify

  describe "a token this repository did not produce is parsed, whole" do
    test "every TSTInfo member RFC 3161 §2.4.2 defines is reached" do
      info = Fixtures.token("live").tst_info

      assert info.version == 1
      assert info.policy == "1.3.6.1.4.1.99999.30.1"
      assert info.hash_algorithm == "2.16.840.1.101.3.4.2.1"
      assert byte_size(info.hashed_message) == 32
      assert is_integer(info.serial)
      assert %DateTime{} = info.gen_time
      assert info.ordering == true
      assert is_integer(info.nonce)
      assert is_binary(info.tsa_name)

      # The token states one second plus five hundred milliseconds, and the
      # reader has to report both halves rather than a rounded total.
      assert info.accuracy.seconds == 1
      assert info.accuracy.millis == 500
      assert Token.Accuracy.microseconds(info.accuracy) == 1_500_000
    end

    test "accuracy absent is nil rather than zero, because the token claimed nothing" do
      assert Token.Accuracy.microseconds(%Token.Accuracy{}) == nil
    end

    test "genTime keeps the text the authority wrote, not a reformatting of it" do
      token = Fixtures.token("live")
      text = token.tst_info.gen_time_text

      # Verbatim: the text appears in the token's own bytes.
      assert String.contains?(token.encapsulated, text)

      # And it is not necessarily what `canon-v1` §6.8 would have written.
      # DER forbids a trailing zero in the fraction, so an authority stamping
      # at .790 writes `.79`, and one stamping at .800 writes `.8`. §6.8
      # requires exactly three digits of `submitted_at`; formatting a genTime
      # that way would reformat somebody else's evidence, so the text is kept
      # beside the `DateTime` rather than instead of it.
      # The `DateTime`'s own precision carries how many digits were stated, so
      # even the parsed value does not claim more than the token did.
      assert {~U[2026-01-02 03:04:05.79Z], "20260102030405.79Z"} =
               Der.generalized_time!(Der.read_only!(Der.encode(0x18, "20260102030405.79Z")))

      assert {~U[2026-01-02 03:04:05.8Z], "20260102030405.8Z"} =
               Der.generalized_time!(Der.read_only!(Der.encode(0x18, "20260102030405.8Z")))

      assert_raise Der.Error, fn ->
        Der.generalized_time!(Der.read_only!(Der.encode(0x18, "20260102030405.790Z")))
      end
    end

    test "the signer is located by the identifier form the token actually used" do
      assert {:issuer_and_serial, issuer, serial} = Fixtures.token("live").signer_info.identifier
      assert is_binary(issuer)
      assert is_integer(serial)

      # The issuer is compared as the bytes the token carries, not as a
      # re-rendered string: `EhSurveys.Tsa.Certificate.issuer_and_serial/1` returns the
      # same encoding, and the equality is exact.
      assert EhSurveys.Tsa.Certificate.issuer_and_serial(Fixtures.certificate("live.crt")) ==
               {issuer, serial}
    end

    test "the four signed attributes OpenSSL's authority emits are all read" do
      attributes = Map.keys(Fixtures.token("live").signer_info.attributes)

      assert Rfc3161.attr_content_type() in attributes
      assert Rfc3161.attr_message_digest() in attributes
      assert Rfc3161.attr_signing_certificate_v2() in attributes

      # `signingTime`, which a verifier must not read as the timestamp: it is
      # the signer's own unauthenticated claim, and `genTime` is the assertion
      # the token exists to make.
      assert "1.2.840.113549.1.9.5" in attributes
    end

    test "a TimeStampResp is parsed, and its status is checked before its token" do
      assert {:ok, token} = "live.tsr" |> Fixtures.read() |> Token.parse_response()
      assert token.tst_info.serial == Fixtures.token("live").tst_info.serial
    end

    test "a response whose status is a rejection is an error, not a missing token" do
      # PKIStatus 2 is `rejection`, and `PKIFreeText` carries the reason.
      rejection =
        Der.encode_sequence([
          Der.encode_sequence([
            Der.encode_integer(2),
            Der.encode_sequence([Der.encode(0x0C, "policy not supported")])
          ])
        ])

      assert {:error, {:response, {:status, 2, "policy not supported"}}} =
               Token.parse_response(rejection)
    end

    test "parse/1 answers malformed bytes rather than raising at them" do
      assert {:error, {:malformed, _}} = Token.parse(<<0x30, 0x80, 0x00, 0x00>>)
      assert {:error, {:malformed, _}} = Token.parse(<<>>)
      assert {:error, {:malformed, _}} = Token.parse(:crypto.strong_rand_bytes(64))

      truncated = "live.tst" |> Fixtures.read() |> binary_part(0, 200)
      assert {:error, {:malformed, _}} = Token.parse(truncated)
    end
  end

  describe "the token binds to our digest, and to no other" do
    test "the imprint is the raw bytes behind EhSurveys.Integrity's tagged form" do
      tagged = Fixtures.payload_digest()
      assert "sha256:" <> hex = tagged
      assert {:ok, raw} = Base.decode16(hex, case: :lower)

      assert Fixtures.token("live").tst_info.hashed_message == raw
    end

    test "the imprint's algorithm identifier is the algorithm our tag names" do
      oid = Fixtures.token("live").tst_info.hash_algorithm
      assert {:ok, :sha256, "sha256"} = Rfc3161.hash(oid)
      assert {:ok, ^oid} = Rfc3161.hash_oid(EhSurveys.Integrity.algorithm())
    end

    test "a request is built over a tagged digest and nothing else" do
      tagged = Fixtures.payload_digest()
      assert {:ok, der, nonce} = Request.build(tagged, cert_req: true)
      assert is_integer(nonce)

      # The request's own imprint is read back with the same parser the token's
      # imprint goes through, which is how we know both mean the same thing.
      request = Der.read_only!(der)
      [_version, imprint | _] = Der.children!(request)
      assert {algorithm, hashed} = Token.message_imprint!(imprint)
      assert {:ok, :sha256, "sha256"} = Rfc3161.hash(algorithm)
      assert "sha256:" <> hex = tagged
      assert Base.encode16(hashed, case: :lower) == hex
    end

    test "an untagged or unknown digest is refused rather than guessed at" do
      assert {:error, {:digest, :untagged}} = Request.build(String.duplicate("a", 64))
      assert {:error, {:digest, :not_lowercase_hex}} = Request.build("sha256:NOTHEX")
      assert {:error, {:digest, {:unknown_algorithm, "md5"}}} = Request.build("md5:00ff")
    end

    test "the request is byte-identical to the one an independent authority built" do
      # This is the assertion that catches a hand-written encoder. The fixture
      # `withcert.tsq` is OpenSSL's own `TimeStampReq` over the same digest, so
      # rebuilding it with the same nonce either produces the same bytes or
      # ours are wrong — and one version of `EhSurveys.Tsa.Der`'s base-128 encoder was,
      # in a way no amount of parsing real tokens would have shown.
      theirs = Fixtures.read("withcert.tsq")
      [_version, _imprint, nonce, _cert_req] = theirs |> Der.read_only!() |> Der.children!()

      assert {:ok, ours, _nonce} =
               Request.build(Fixtures.payload_digest(),
                 nonce: Der.integer!(nonce),
                 cert_req: true
               )

      assert ours == theirs
    end

    test "an imprint whose length contradicts its own algorithm is malformed" do
      # Criterion 2's second half, and it is a different answer from "not our
      # bytes": a SHA-256 imprint carrying twenty octets is a broken token,
      # whoever's record it was taken over.
      token = Fixtures.token("live")
      truncated = binary_part(token.tst_info.hashed_message, 0, 20)
      short = %{token | tst_info: %{token.tst_info | hashed_message: truncated}}

      assert {:error, {:imprint, {:length, "sha256", 20, 32}}} =
               Verify.verify(short, Fixtures.payload_digest(), Fixtures.archive())

      # And a correctly sized imprint over other bytes is the other message.
      assert {:error, {:imprint, :different_bytes}} =
               Verify.verify(token, EhSurveys.Integrity.digest("other"), Fixtures.archive())
    end

    test "an attribute value of the wrong shape is refused, not raised at" do
      # `Token.parse/1` keeps attribute values unparsed, so this is the first
      # place a malformed one is met — and `verify/4` is the function a host
      # calls on stored bytes.
      token = Fixtures.token("live")

      malformed = %{
        token
        | signer_info: %{
            token.signer_info
            | attributes:
                Map.put(token.signer_info.attributes, Rfc3161.attr_content_type(), [
                  Der.read_only!(Der.encode_octet_string("not an object identifier"))
                ])
          }
      }

      assert {:error, {:malformed, _}} =
               Verify.verify(malformed, Fixtures.payload_digest(), Fixtures.archive())
    end

    test "the high-tag-number form is refused rather than half-read" do
      assert_raise Der.Error, fn -> Der.read!(<<0x3F, 0x81, 0x02, 0x00, 0x00>>) end
    end

    test "the nonce is omitted when asked for, because at rest it proves nothing" do
      assert {:ok, der, nil} = Request.build(Fixtures.payload_digest(), nonce: nil)
      assert [_version, _imprint, cert_req] = der |> Der.read_only!() |> Der.children!()
      assert Der.boolean!(cert_req)
    end
  end
end
