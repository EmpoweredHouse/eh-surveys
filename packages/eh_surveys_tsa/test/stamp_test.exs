defmodule EhSurveys.Tsa.StampTest do
  @moduledoc """
  The facade: obtaining a token, accepting one a host already holds, and what
  each refuses.

  The interesting assertions are refusals. A token that does not verify is
  never returned, a record below `:timestamped` is refused before a request is
  built rather than after an authority has been paid, and **the anchor is never
  taken from the response** — a self-signed certificate that arrived with the
  thing it vouches for vouches for nothing, and a verifier that pooled a
  response's certificates into its anchor set would pass every other assertion
  in this suite.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Config
  alias EhSurveys.Integrity
  alias EhSurveys.Submission
  alias EhSurveys.Timestamp
  alias EhSurveys.Tsa
  alias EhSurveys.Tsa.Archive
  alias EhSurveys.Tsa.Certificate
  alias EhSurveys.Tsa.Der
  alias EhSurveys.Tsa.Fixtures
  alias EhSurveys.Tsa.Token
  alias EhSurveys.Tsa.Verify

  # A client that replays a committed response. Replaying is the honest double
  # here: what `stamp/2` owns is building the request, calling the client and
  # verifying the answer, and an authority is not the thing under test.
  #
  # The nonce is not simulated, because it cannot be: a fixture's token is
  # signed over the nonce it was issued with, and re-nonceing it would mean
  # re-signing it. So the tests pass the fixture's own nonce as `:nonce`, which
  # exercises the echo check rather than skipping it — and one of them passes a
  # different one and asserts the refusal.
  defmodule Replay do
    @moduledoc false
    @behaviour EhSurveys.Timestamp.Client

    @impl EhSurveys.Timestamp.Client
    def request(_der, opts) do
      case Keyword.fetch(opts, :answer) do
        {:ok, {:error, reason}} -> {:error, reason}
        {:ok, {:raw, answer}} -> {:ok, answer}
        {:ok, other} -> other
        :error -> {:ok, Keyword.fetch!(opts, :response)}
      end
    end
  end

  defp config(client \\ Replay), do: Config.resolve(timestamp_client: client)

  defp record, do: Fixtures.record()

  defp anchors, do: [Fixtures.certificate("root.crt")]

  defp stamp_opts(name, extra \\ []) do
    Keyword.merge(
      [
        config: config(),
        anchors: anchors(),
        certificates: [Fixtures.certificate("sub.crt")],
        # The fixture's own nonce, so the authority's answer echoes what was
        # sent — which is the check, and skipping it by passing `nil` would
        # skip it.
        nonce: nonce(name),
        client_opts: [response: Fixtures.read(name <> ".tsr")]
      ],
      extra
    )
  end

  defp nonce(name), do: Fixtures.token(name).tst_info.nonce

  describe "stamp/2" do
    test "answers a verified timestamp over the record's own digest" do
      assert {:ok, timestamp} = Tsa.stamp(record(), stamp_opts("stamp2"))

      assert timestamp.submission_id == "tsa-fixture-record"
      assert timestamp.digest == Submission.digest(record())
      assert timestamp.digest == Fixtures.stamped_digest()
      # `DateTime.compare/2`, not `==`: `EhSurveys.Timestamp` normalises a
      # stored moment to microsecond precision so that a write returns what the
      # next read returns, and the token's own `genTime` carries the precision
      # the authority wrote. The two name the same instant and are not the same
      # term, which is the distinction and not an accident.
      assert DateTime.compare(timestamp.gen_time, Fixtures.gen_time("stamp2")) == :eq
      assert %DateTime{} = timestamp.stamped_at
    end

    test "the token it stores is the authority's bytes, and it verifies from the row" do
      assert {:ok, timestamp} = Tsa.stamp(record(), stamp_opts("stamp2"))

      assert timestamp.token == Fixtures.read("stamp2.tst")
      assert {:ok, verdict} = Tsa.verify(timestamp, Submission.digest(record()))
      assert DateTime.compare(verdict.judged_at, timestamp.gen_time) == :eq
    end

    test "what it archives is what the verification consumed, not everything sent" do
      # The row carries the anchor the host named and the chain that was
      # climbed — signer and intermediate — and nothing else. An archive of
      # "whatever the authority happened to send" would make the withholding
      # tests a claim about a pool rather than about the row.
      assert {:ok, timestamp} = Tsa.stamp(record(), stamp_opts("stamp2"))

      assert timestamp.anchors == anchors()

      assert Enum.map(timestamp.certificates, &Certificate.common_name/1) == [
               Fixtures.name("sub"),
               Fixtures.name("live")
             ]
    end

    test "the signer is archived even when the token already carries it" do
      # `certReq` was a request-time choice somebody made once, years ago. A
      # record's proof must not depend on it, so the signer goes into the row
      # whether or not the token has a copy.
      assert {:ok, timestamp} = Tsa.stamp(record(), stamp_opts("stamp2"))

      signer = Fixtures.certificate("live.crt")
      assert signer in timestamp.certificates
      assert signer in Fixtures.token("stamp2").certificates
    end

    test "a token whose signer expired still stamps, because validity is judged at genTime" do
      assert {:ok, timestamp} = Tsa.stamp(record(), stamp_opts("stamp1"))

      assert Enum.map(timestamp.certificates, &Certificate.common_name/1) == [
               Fixtures.name("sub"),
               Fixtures.name("stale")
             ]

      refute Certificate.valid_at?(Fixtures.certificate("stale.crt"), DateTime.utc_now())
    end

    test "an authority that does not echo the nonce is refused" do
      assert {:error, {:response, {:nonce, sent, expected}}} =
               Tsa.stamp(record(), stamp_opts("stamp2", nonce: 1))

      assert expected == 1
      assert sent == nonce("stamp2")
    end

    test "a request may carry no nonce, and then there is nothing to echo" do
      # `nil` is a legitimate request: the nonce defends the round trip and
      # nothing after it, which is why the archive does not carry one. A caller
      # who chose to send none cannot be told the answer failed to echo it.
      assert {:ok, timestamp} = Tsa.stamp(record(), stamp_opts("stamp2", nonce: nil))

      assert timestamp.token == Fixtures.read("stamp2.tst")
    end

    test "a token over other bytes is refused rather than stored" do
      # The response is a real, well-signed token — over `payload.bin` rather
      # than over this record. Everything about it verifies except the one
      # thing that matters.
      assert {:error, {:imprint, :different_bytes}} =
               Tsa.stamp(record(), stamp_opts("live", nonce: nonce("live")))
    end

    test "a record at any level but :timestamped is refused before a request is built" do
      # Refused before the client is called, so nobody is charged for a token
      # that could not be stored: the level is a property of the record and
      # never moves (`docs/design.md` §1.3).
      #
      # `:qualified` is in the list on purpose. It *satisfies* `:timestamped`,
      # so a check written with `Assurance.satisfies?/2` would admit it — and
      # every store refuses it, both adapters and the trigger alike, which
      # would mean paying an authority for a token that cannot then be filed.
      for level <- [:plain, :sealed, :signed, :qualified] do
        record = %{record() | assurance: level}

        assert {:error, {:record, {:assurance, ^level}}} =
                 Tsa.stamp(record, config: config(), anchors: anchors(), client_opts: []),
               "a #{level} record must be refused before an authority is asked"

        assert {:error, {:record, {:assurance, ^level}}} =
                 Tsa.accept(record, Fixtures.read("stamp2.tst"), anchors: anchors())
      end
    end

    test "a record with no digest, and one with no id, are refused" do
      assert {:error, {:record, :not_sealed}} =
               Tsa.stamp(%{record() | digest: nil}, config: config(), anchors: anchors())

      assert {:error, {:record, :unidentified}} =
               Tsa.stamp(%{record() | id: nil}, config: config(), anchors: anchors())
    end

    test "no configured client, and a configured non-client, are told apart" do
      assert {:error, {:config, {:timestamp_client, :not_configured}}} =
               Tsa.stamp(record(), config: Config.resolve(), anchors: anchors())

      assert {:error, {:config, {:timestamp_client, :not_a_client}}} =
               Tsa.stamp(record(), config: config(42), anchors: anchors())
    end

    test "the client's own reason travels back untouched" do
      assert {:error, {:client, {:econnrefused, "the authority is down"}}} =
               Tsa.stamp(
                 record(),
                 stamp_opts("stamp2",
                   client_opts: [answer: {:error, {:econnrefused, "the authority is down"}}]
                 )
               )
    end

    test "a client that answers with something that is not an answer is refused" do
      for answer <- [nil, :ok, {:ok, :not_bytes}] do
        assert {:error, {:client, {:not_an_answer, ^answer}}} =
                 Tsa.stamp(record(), stamp_opts("stamp2", client_opts: [answer: answer]))
      end
    end

    test "bytes that are not a response are a token error, not a crash" do
      assert {:error, {:token, {:malformed, _}}} =
               Tsa.stamp(
                 record(),
                 stamp_opts("stamp2", client_opts: [answer: {:raw, "<html>gateway error</html>"}])
               )
    end

    test "an authority's refusal carries its own status and words" do
      rejection =
        Der.encode_sequence([
          Der.encode_sequence([
            Der.encode_integer(2),
            Der.encode_sequence([Der.encode(0x0C, "policy not supported")])
          ])
        ])

      assert {:error, {:token, {:response, {:status, 2, "policy not supported"}}}} =
               Tsa.stamp(record(), stamp_opts("stamp2", client_opts: [answer: {:raw, rejection}]))
    end
  end

  describe "accept/3" do
    test "verifies bytes a host already holds and answers the same struct" do
      assert {:ok, from_bytes} =
               Tsa.accept(record(), Fixtures.read("stamp2.tst"),
                 anchors: anchors(),
                 certificates: [Fixtures.certificate("sub.crt")],
                 stamped_at: Fixtures.gen_time("stamp2")
               )

      assert {:ok, from_client} =
               Tsa.stamp(record(), stamp_opts("stamp2", stamped_at: Fixtures.gen_time("stamp2")))

      assert from_bytes == from_client
    end

    test "reads a response and a bare token without being told which" do
      for name <- ["stamp2.tst", "stamp2.tsr"] do
        assert {:ok, timestamp} =
                 Tsa.accept(record(), Fixtures.read(name),
                   anchors: anchors(),
                   certificates: [Fixtures.certificate("sub.crt")]
                 )

        assert timestamp.token == Fixtures.read("stamp2.tst")
      end
    end

    test "bytes that are neither are refused rather than guessed at" do
      assert {:error, {:token, {:bytes, :neither_a_response_nor_a_token}}} =
               Tsa.accept(record(), Der.encode_sequence([Der.encode_integer(1)]),
                 anchors: anchors()
               )
    end

    test "with no anchor there is nothing to trust, and it says so" do
      assert {:error, {:chain, {:no_path_to_anchor, _name}}} =
               Tsa.accept(record(), Fixtures.read("stamp2.tst"), anchors: [])
    end
  end

  describe "the anchor is never taken from the response" do
    test "a token carrying a self-signed root does not become its own anchor" do
      # The interoperability token carries its own root, self-issued. A
      # verifier that promoted a response's certificates into its anchor set
      # would verify this happily — and would be verifying a signature against
      # a certificate that arrived in the same envelope.
      {:ok, token} = "interop.tst" |> Fixtures.read() |> Token.parse()
      digest = "interop-digest.txt" |> Fixtures.read() |> String.trim()

      assert Enum.any?(token.certificates, &Certificate.self_issued?/1)

      assert {:error, {:chain, {:no_path_to_anchor, _name}}} =
               Verify.verify(token, digest, Archive.new(anchors: []))

      # Offered as *believed* certificates it is still not an anchor: the two
      # fields are separate for exactly this reason, and a chain that reaches a
      # self-issued certificate no anchor matches has reached nothing.
      assert {:error, {:chain, {:no_path_to_anchor, _name}}} =
               Verify.verify(
                 token,
                 digest,
                 Archive.new(anchors: [], certificates: token.certificates)
               )

      # And with the host's own copy of that root archived as an anchor — a
      # decision somebody made and recorded — the same token verifies.
      assert {:ok, _verdict} =
               Verify.verify(
                 token,
                 digest,
                 Archive.new(anchors: [Fixtures.certificate("interop-anchor.crt")])
               )
    end
  end

  describe "verify/3" do
    test "will not read the digest from the timestamp beside the token" do
      # `canon-v1` §8.2 one layer up: a stored copy of what a token ought to
      # bind to is not evidence that it does. The digest is an argument, and a
      # row whose own `digest` column disagreed with its token is exactly the
      # case this refuses to paper over.
      lying = %Timestamp{Fixtures.timestamp("stamp2") | digest: Integrity.digest("not this")}

      assert {:error, {:imprint, :different_bytes}} =
               Tsa.verify(lying, lying.digest)

      assert {:ok, _verdict} = Tsa.verify(lying, Fixtures.stamped_digest())
    end

    test "judges at genTime by default and at a named moment when asked" do
      timestamp = Fixtures.timestamp("stamp1")
      digest = Fixtures.stamped_digest()

      assert {:ok, verdict} = Tsa.verify(timestamp, digest)
      assert DateTime.compare(verdict.judged_at, timestamp.gen_time) == :eq

      assert {:error, {:certificate_not_valid_at, _name, _at, _period}} =
               Tsa.verify(timestamp, digest, validity_at: {:moment, DateTime.utc_now()})
    end

    test "a row whose token is not a token is an error rather than a crash" do
      broken = %Timestamp{Fixtures.timestamp("stamp2") | token: <<0x30, 0x80, 0x00, 0x00>>}

      assert {:error, {:token, {:malformed, _}}} =
               Tsa.verify(broken, Fixtures.stamped_digest())
    end
  end
end
