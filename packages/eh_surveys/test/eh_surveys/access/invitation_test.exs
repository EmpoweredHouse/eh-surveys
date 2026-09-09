defmodule EhSurveys.Access.InvitationTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Access
  alias EhSurveys.Access.Invitation, as: Adapter
  alias EhSurveys.Config
  alias EhSurveys.Invitation
  alias EhSurveys.MemoryStore

  doctest Adapter

  setup do
    {:ok, table} = MemoryStore.start_link()

    {:ok, invitation, token} =
      Invitation.mint(
        id: "inv_1",
        definition_slug: "intake",
        identity_method: "invitation",
        subject_ref: "u_1",
        max_uses: 2,
        expires_at: DateTime.add(DateTime.utc_now(), 3600, :second)
      )

    {:ok, _stored} = MemoryStore.put_invitation(invitation, table: table)

    %{
      token: token,
      context: Adapter.context(token, MemoryStore, table: table),
      config: Config.resolve(access: Adapter),
      table: table
    }
  end

  describe "holding a token" do
    test "authorises filling something in, with the grant the invitation carries", context do
      assert {:ok, grant} =
               Access.authorize({:open_draft, "intake"}, context.context, config: context.config)

      assert grant.subject_ref == "u_1"
      assert grant.identity_method == "invitation"
    end

    test "spends one use per authorisation", context do
      {:ok, _grant} = Adapter.authorize({:open_draft, "intake"}, context.context)
      {:ok, invitation} = MemoryStore.fetch_invitation("inv_1", table: context.table)

      assert invitation.uses_remaining == 1

      {:ok, _grant} = Adapter.authorize({:complete, "sub_1"}, context.context)

      assert Adapter.authorize({:complete, "sub_1"}, context.context) ==
               {:error, {:conflict, :exhausted}}
    end

    test "does not authorise correcting, reading or exporting", context do
      for action <- Access.actions() -- Adapter.granted() do
        assert Adapter.authorize({action, "sub_1"}, context.context) ==
                 {:error, {:not_invited, action}}
      end

      # And nothing was spent finding that out.
      {:ok, invitation} = MemoryStore.fetch_invitation("inv_1", table: context.table)
      assert invitation.uses_remaining == 2
    end

    test "a token naming nothing is not found, like a token that never existed", context do
      elsewhere = Adapter.context("not-a-real-token", MemoryStore, table: context.table)

      assert Adapter.authorize({:open_draft, "intake"}, elsewhere) == {:error, :not_found}
    end
  end

  describe "a context this adapter cannot read" do
    test "is a refusal naming the key, not a crash", context do
      assert Adapter.authorize({:open_draft, "intake"}, %{}) ==
               {:error, {:invalid_context, :token}}

      assert Adapter.authorize({:open_draft, "intake"}, %{token: "t"}) ==
               {:error, {:invalid_context, :store}}

      # A module name is an atom whether or not anything of that name exists,
      # and a mistyped one must refuse rather than raise.
      for store <- [EhSurveys.NotAModuleAnywhere, EhSurveys.Grant, "MyApp.Store", 7] do
        assert Adapter.authorize({:open_draft, "intake"}, %{token: "t", store: store}) ==
                 {:error, {:invalid_context, :store}}
      end

      assert Adapter.authorize({:open_draft, "intake"}, %{token: "", store: MemoryStore}) ==
               {:error, {:invalid_context, :token}}

      for given <- [nil, :a_token, "a token", [token: context.token]] do
        assert Adapter.authorize({:open_draft, "intake"}, given) ==
                 {:error, {:invalid_context, :not_a_map}}
      end
    end

    test "reaches the refusal through Access, which fails closed either way", context do
      assert Access.authorize({:open_draft, "intake"}, %{}, config: context.config) ==
               {:error, {:denied, {:invalid_context, :token}}}
    end
  end

  test "a store that answers with something undocumented is a refusal", context do
    elsewhere = Adapter.context(context.token, __MODULE__.Chatty, [])
    _ = Code.ensure_loaded(__MODULE__.Chatty)

    assert Adapter.authorize({:open_draft, "intake"}, elsewhere) ==
             {:error, {:invalid_store, __MODULE__.Chatty, :maybe}}
  end

  test "context/3 builds what the adapter reads, and nothing else" do
    assert Adapter.context("tok", MemoryStore) == %{
             token: "tok",
             store: MemoryStore,
             store_opts: []
           }
  end

  defmodule Chatty do
    @moduledoc false
    def redeem_invitation(_token, _now, _opts), do: :maybe
  end
end
