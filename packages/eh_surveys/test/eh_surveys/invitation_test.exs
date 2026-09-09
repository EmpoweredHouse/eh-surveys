defmodule EhSurveys.InvitationTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Invitation

  doctest Invitation

  defp mint!(attrs \\ []) do
    {:ok, invitation, token} =
      Invitation.mint(
        Keyword.merge(
          [
            id: "inv_1",
            definition_slug: "intake",
            identity_method: "invitation",
            created_at: ~U[2026-09-09 09:00:00Z],
            expires_at: ~U[2026-09-10 09:00:00Z]
          ],
          attrs
        )
      )

    {invitation, token}
  end

  describe "minting" do
    test "returns the token once, and never puts it in the invitation" do
      {invitation, token} = mint!()

      assert byte_size(token) == 43, "32 bytes, base64url, no padding"
      assert invitation.token_hash == Invitation.token_hash(token)

      refute invitation
             |> Map.from_struct()
             |> Map.values()
             |> Enum.any?(&(&1 == token))
    end

    test "draws a different token every time" do
      tokens = for _ <- 1..64, do: elem(mint!(), 1)

      assert length(Enum.uniq(tokens)) == 64
      assert Enum.all?(tokens, &(String.length(&1) == 43))
    end

    test "a token survives being a URL without escaping" do
      {_invitation, token} = mint!()

      assert URI.encode_www_form(token) == token
    end

    test "defaults to one use, which is the safe answer" do
      {invitation, _token} = mint!()

      assert invitation.max_uses == 1
      assert invitation.uses_remaining == 1
    end

    test "takes a ttl in the shape a draft takes one" do
      {invitation, _token} = mint!(expires_at: nil, ttl: {:days, 7})

      assert invitation.expires_at == ~U[2026-09-16 09:00:00Z]
    end

    test "requires an expiry, because a capability that outlives its purpose was not decided" do
      assert {:error, [expires_at: {message, _options}]} =
               Invitation.mint(
                 id: "inv_1",
                 definition_slug: "intake",
                 identity_method: "invitation"
               )

      assert message =~ "needs"
    end

    test "refuses an expiry that is not after the moment of minting" do
      assert {:error, [expires_at: {message, []}]} =
               Invitation.mint(
                 id: "inv_1",
                 definition_slug: "intake",
                 identity_method: "invitation",
                 created_at: ~U[2026-09-09 09:00:00Z],
                 expires_at: ~U[2026-09-09 08:00:00Z]
               )

      assert message =~ "not after"
    end

    test "refuses a malformed ttl, expiry, moment or use count" do
      assert {:error, [ttl: _]} = Invitation.mint(base(expires_at: nil, ttl: {:weeks, 1}))
      assert {:error, [expires_at: _]} = Invitation.mint(base(expires_at: "tomorrow"))
      assert {:error, [created_at: _]} = Invitation.mint(base(created_at: "yesterday"))
      assert {:error, [max_uses: _]} = Invitation.mint(base(max_uses: 0))
      assert {:error, [max_uses: _]} = Invitation.mint(base(max_uses: "many"))

      assert {:error, [expires_at: {message, _options}]} =
               Invitation.mint(base(ttl: {:days, 1}))

      assert message =~ "already set by"
    end

    test "refuses an invitation that could not mint the grant it promises" do
      assert {:error, [one_per: {message, _options}]} = Invitation.mint(base(one_per: :subject))
      assert message =~ "no subject to be one per"

      assert {:error, [scope: _]} = Invitation.mint(base(scope: %{"who" => self()}))
      assert {:error, [identity_method: _]} = Invitation.mint(base(identity_method: ""))
    end

    test "refuses an identifier, slug or version it could not store" do
      assert {:error, [id: _]} = Invitation.mint(base(id: ""))
      assert {:error, [definition_slug: _]} = Invitation.mint(base(definition_slug: "Intake"))
      assert {:error, [definition_version: _]} = Invitation.mint(base(definition_version: 0))
    end

    test "pins a version, or leaves it to whatever is published" do
      {pinned, _token} = mint!(definition_version: 3)
      {unpinned, _token} = mint!()

      assert pinned.definition_version == 3
      assert is_nil(unpinned.definition_version)
    end
  end

  describe "the hash" do
    test "is tagged, so a second algorithm is additive rather than a migration" do
      {invitation, _token} = mint!()

      assert {:ok, "sha256", hex} = EhSurveys.Integrity.split(invitation.token_hash)
      assert String.length(hex) == 64
    end

    test "is what a store finds an invitation by, and differs per token" do
      {one, first} = mint!()
      {two, second} = mint!(id: "inv_2")

      refute one.token_hash == two.token_hash
      assert Invitation.token_hash(first) != Invitation.token_hash(second)
    end
  end

  describe "check/2" do
    test "says yes while it is good" do
      {invitation, _token} = mint!()

      assert Invitation.check(invitation, ~U[2026-09-09 10:00:00Z]) == :ok
    end

    test "reports expiry, exhaustion and revocation as three different facts" do
      {invitation, _token} = mint!()

      assert Invitation.check(invitation, ~U[2026-09-11 00:00:00Z]) == {:error, :expired}

      assert Invitation.check(%{invitation | uses_remaining: 0}, ~U[2026-09-09 10:00:00Z]) ==
               {:error, :exhausted}

      revoked = Invitation.revoke(invitation, ~U[2026-09-09 09:30:00Z])
      assert Invitation.check(revoked, ~U[2026-09-09 10:00:00Z]) == {:error, :revoked}
    end

    test "a revocation beats an expiry, because it is a decision somebody made" do
      {invitation, _token} = mint!()
      revoked = Invitation.revoke(%{invitation | uses_remaining: 0}, ~U[2026-09-09 09:30:00Z])

      assert Invitation.check(revoked, ~U[2026-09-11 00:00:00Z]) == {:error, :revoked}
    end

    test "expiry is inclusive of the moment itself" do
      {invitation, _token} = mint!()

      assert Invitation.check(invitation, invitation.expires_at) == {:error, :expired}
    end
  end

  describe "redeem/2" do
    test "spends one use and mints the grant the invitation carries" do
      {invitation, _token} =
        mint!(max_uses: 3, subject_ref: "u_1", scope: %{"tenant" => "acme"})

      assert {:ok, grant, spent} = Invitation.redeem(invitation, ~U[2026-09-09 10:00:00Z])

      assert grant.subject_ref == "u_1"
      assert grant.identity_method == "invitation"
      assert grant.scope == %{"tenant" => "acme"}
      assert spent.uses_remaining == 2
    end

    test "refuses one that is not good, without spending anything" do
      {invitation, _token} = mint!()

      assert Invitation.redeem(invitation, ~U[2026-09-11 00:00:00Z]) == {:error, :expired}
    end

    test "spends the last use and leaves nothing to spend" do
      {invitation, _token} = mint!()

      assert {:ok, _grant, spent} = Invitation.redeem(invitation, ~U[2026-09-09 10:00:00Z])
      assert spent.uses_remaining == 0
      assert Invitation.redeem(spent, ~U[2026-09-09 10:00:00Z]) == {:error, :exhausted}
    end
  end

  describe "revoke/2" do
    test "records when it stopped being good, and keeps the first moment" do
      {invitation, _token} = mint!()

      revoked = Invitation.revoke(invitation, ~U[2026-09-09 09:30:00Z])
      again = Invitation.revoke(revoked, ~U[2026-09-09 09:45:00Z])

      assert revoked.revoked_at == ~U[2026-09-09 09:30:00Z]
      assert again.revoked_at == ~U[2026-09-09 09:30:00Z]
    end
  end

  describe "errors/1" do
    test "answers about a row somebody edited" do
      {invitation, _token} = mint!()

      assert Invitation.errors(invitation) == []
      assert [uses_remaining: _] = Invitation.errors(%{invitation | uses_remaining: 9})
      assert [uses_remaining: _] = Invitation.errors(%{invitation | uses_remaining: -1})
      assert [token_hash: _] = Invitation.errors(%{invitation | token_hash: "not-a-digest"})
      assert [revoked_at: _] = Invitation.errors(%{invitation | revoked_at: "yesterday"})

      revoked = Invitation.revoke(invitation, ~U[2026-09-09 09:30:00Z])
      assert Invitation.errors(revoked) == []
      assert [subject_ref: _] = Invitation.errors(%{invitation | subject_ref: ""})
      assert [expires_at: _] = Invitation.errors(%{invitation | expires_at: nil})
    end

    test "refuses a digest naming an algorithm this version cannot compute" do
      {invitation, _token} = mint!()
      future = %{invitation | token_hash: "sha3_512:" <> String.duplicate("ab", 64)}

      assert [token_hash: {message, [algorithm: "sha3_512"]}] = Invitation.errors(future)
      assert message =~ "cannot compute"
    end

    test "answers about something that is not an invitation at all" do
      assert [invitation: {message, _options}] = Invitation.errors(:not_an_invitation)
      assert message =~ "must be an"
    end
  end

  test "inspecting an invitation prints neither the hash nor who it is about" do
    {invitation, _token} = mint!(subject_ref: "u_secret", operator_ref: "staff_secret")

    printed = inspect(invitation)

    refute printed =~ invitation.token_hash
    refute printed =~ "u_secret"
    refute printed =~ "staff_secret"
    assert printed =~ "inv_1"
    assert printed =~ "redacted"
  end

  defp base(attrs) do
    Keyword.merge(
      [
        id: "inv_1",
        definition_slug: "intake",
        identity_method: "invitation",
        created_at: ~U[2026-09-09 09:00:00Z],
        expires_at: ~U[2026-09-10 09:00:00Z]
      ],
      attrs
    )
  end
end
