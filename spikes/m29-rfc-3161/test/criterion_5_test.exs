defmodule Spike.Criterion5Test do
  @moduledoc """
  Criterion 5 — the archival list, shown minimal by withholding each item.
  """
  use ExUnit.Case, async: true

  alias Spike.Archive
  alias Spike.Fixtures
  alias Spike.Rfc3161.Verify

  # The list. Four items, and the fourth is not a certificate.
  #
  # It is written here as a table rather than as prose because criterion 5 is
  # not "here is a list" but "here is a list, and each item has been shown to
  # matter". Every row is withheld in turn below; a row that could be withheld
  # with no consequence would not belong.
  @archival [
    {:anchor, "M29 Spike Root CA"},
    {:intermediate, "M29 Spike Issuing CA"},
    {:signer, "M29 Spike TSA (stale)"}
  ]

  describe "criterion 5 — every archived item is shown to matter" do
    test "the whole archive verifies the token whose signer has expired" do
      assert {:ok, _} =
               Verify.verify(
                 Fixtures.token("stale"),
                 Fixtures.payload_digest(),
                 Fixtures.archive()
               )
    end

    for {role, name} <- @archival do
      test "withholding the #{role} breaks verification, or is carried by the token" do
        withheld = Archive.without(Fixtures.archive(), unquote(name))
        result = Verify.verify(Fixtures.token("stale"), Fixtures.payload_digest(), withheld)

        case unquote(role) do
          :anchor ->
            assert {:error, {:chain, {:no_path_to_anchor, _}}} = result

          :intermediate ->
            assert {:error, {:chain, {:no_path_to_anchor, _}}} = result

          :signer ->
            # The honest result, and the one that shapes the list: this token
            # was requested with `certReq` true, so it embeds its own signer
            # and the archived copy is redundant *for this token*. It is still
            # on the list, because whether a token embeds its signer is a
            # request-time choice a host made once, years ago, and the `bare`
            # case below is what happens when it chose otherwise.
            assert {:ok, verdict} = result
            assert verdict.certificates[unquote(name)] == :token
        end
      end
    end

    test "with no certificates in the token at all, the archive carries every one" do
      bare = Fixtures.token("bare")
      assert bare.certificates == []

      assert {:ok, verdict} = Verify.verify(bare, Fixtures.payload_digest(), Fixtures.archive())

      # Every certificate came from the archive, which is what makes the
      # withholding results below unambiguous.
      assert verdict.certificates == %{
               "M29 Spike Root CA" => :archive,
               "M29 Spike Issuing CA" => :archive,
               "M29 Spike TSA (live)" => :archive
             }
    end

    test "and withholding any one of the three then breaks it" do
      for name <- ["M29 Spike Root CA", "M29 Spike Issuing CA", "M29 Spike TSA (live)"] do
        withheld = Archive.without(Fixtures.archive(), name)
        result = Verify.verify(Fixtures.token("bare"), Fixtures.payload_digest(), withheld)

        # Two assertions rather than `assert pattern = expr, message`: with a
        # message, `assert/2` evaluates its first argument and checks it for
        # truthiness, so a match there fails as a `MatchError` and the message
        # never appears. The pattern gets `assert/1`, which is the form that
        # reports what it found, and the message goes on the claim it explains.
        assert {:error, reason} = result

        assert match?({:chain, _}, reason) or match?({:signer, _}, reason),
               "withholding #{name} should have broken verification, got #{inspect(reason)}"
      end
    end

    test "the fourth item is not a certificate: it is the record's own bytes" do
      # The record is not in the archive and must not be. `EhSurveys.Submission`
      # holds the bytes and the tagged digest, and the token binds to the
      # digest — so an archive that also carried them would be a second source
      # of truth about what was stamped, which is what `M22` refused for the
      # evidence bundle. Withholding it is therefore not an archive operation:
      # it is losing the record, and then there is nothing to verify.
      assert {:error, {:imprint, :different_bytes}} =
               Verify.verify(
                 Fixtures.token("stale"),
                 EhSurveys.Integrity.digest("a different record"),
                 Fixtures.archive()
               )
    end

    test "no clock is archived, because the moment to judge at is inside the token" do
      # The item a long-term archive most often gets wrong is a recorded "this
      # was valid at" moment, which can be wrong and which nothing checks.
      # `genTime` cannot be, in the sense that matters: it is covered by the
      # signature, so a changed `genTime` is a broken token rather than a
      # believed one.
      token = Fixtures.token("stale")
      moved = %{token | encapsulated: String.replace(token.encapsulated, "2026", "2027")}

      assert {:error, {:attribute, {:message_digest, :mismatch}}} =
               Verify.verify(moved, Fixtures.payload_digest(), Fixtures.archive())
    end

    test "revocation information is not on the list, and that is a gap not a finding" do
      # Named rather than implemented, and named here so it cannot be lost.
      # Once a TSA certificate has expired, nothing in the archive says whether
      # it had been revoked before it expired — and after expiry a CRL will not
      # tell you either, because a CA stops listing an expired certificate. A
      # long-term validation profile archives the revocation data as of the
      # moment of stamping for exactly this reason. This spike does not, and
      # the verification path above consumes none, so `Spike.Archive` carries
      # no field for it: a field nothing reads would make the archive look
      # complete while changing nothing.
      #
      # The assertion is that the gap is real rather than an oversight: a
      # revoked signer verifies here exactly as an unrevoked one does.
      assert {:ok, _} =
               Verify.verify(
                 Fixtures.token("stale"),
                 Fixtures.payload_digest(),
                 Fixtures.archive()
               )

      refute Map.has_key?(Map.from_struct(Fixtures.archive()), :revocations)
    end
  end
end
