# Four adapters that are each wrong in one way, so the fail-closed rules have
# something to close on. A host adapter is ordinary host code and will one day
# return `nil` from a `case` that missed a clause.
defmodule EhSurveys.AccessTest.Silent do
  @moduledoc false
  def authorize(_action, _context), do: nil
end

defmodule EhSurveys.AccessTest.Loose do
  @moduledoc false
  # Says yes with a grant nobody validated: `:subject` with no subject, which
  # would produce no dedup key and silently enforce nothing.
  def authorize(_action, _context) do
    {:ok, %EhSurveys.Grant{identity_method: "loose", one_per: :subject}}
  end
end

defmodule EhSurveys.AccessTest.Opinionated do
  @moduledoc false
  # Answers from the context, which is the whole job of an adapter.
  def authorize({:read, _id}, %{actor: :auditor}), do: EhSurveys.Grant.new(identity_method: "sso")
  def authorize(_action, _context), do: {:error, %{reason: "not an auditor", code: 403}}
end

defmodule EhSurveys.AccessTest.NotAnAdapter do
  @moduledoc false
  def hello, do: :world
end

defmodule EhSurveys.AccessTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Access
  alias EhSurveys.AccessTest.Loose
  alias EhSurveys.AccessTest.NotAnAdapter
  alias EhSurveys.AccessTest.Opinionated
  alias EhSurveys.AccessTest.Silent
  alias EhSurveys.Config
  alias EhSurveys.Grant

  doctest Access
  doctest EhSurveys.Access.Deny
  doctest EhSurveys.Access.Public

  defp configured(module), do: [config: Config.resolve(access: module)]

  describe "the action vocabulary" do
    test "is the ten of design §3, and it is closed" do
      assert Access.actions() == [
               :create_definition,
               :edit_definition,
               :publish_definition,
               :open_draft,
               :continue_draft,
               :complete,
               :correct,
               :read,
               :export_evidence,
               :erase
             ]
    end

    test "grants nothing new to the two shipped adapters that grant anything" do
      # An action added to the vocabulary must be refused by an existing
      # adapter on the day it is added. Both allow-list, so this holds by
      # construction — and asserting it is what would catch a deny-list
      # creeping back in.
      authoring = [:create_definition, :edit_definition, :publish_definition]

      for action <- authoring do
        assert EhSurveys.Access.Public.authorize({action, "intake"}, nil) ==
                 {:error, {:not_public, action}}

        assert EhSurveys.Access.Invitation.authorize({action, "intake"}, %{}) ==
                 {:error, {:not_invited, action}}
      end
    end

    test "accepts an action naming something, and nothing else" do
      for name <- Access.actions() do
        assert Access.action?({name, "reference"})
        refute Access.action?({name, ""})
        refute Access.action?({name, nil})
      end

      for given <- [{:delete, "x"}, :open_draft, {:open_draft, "a", "b"}, nil, "open_draft"] do
        refute Access.action?(given)
      end
    end

    test "refuses an action the library does not know without asking the host" do
      assert Access.authorize({:delete, "sub_1"}, nil, configured(Opinionated)) ==
               {:error, {:unknown_action, {:delete, "sub_1"}}}
    end
  end

  describe "with nothing configured" do
    test "every action is refused, with a reason that says what to configure" do
      for name <- Access.actions() do
        assert Access.authorize({name, "x"}, nil, config: Config.resolve([])) ==
                 {:error, {:denied, :no_access_implementation_is_configured}}
      end
    end

    test "the adapter in force is a module rather than nil" do
      assert Access.adapter!(Config.resolve([])) == EhSurveys.Access.Deny
    end
  end

  describe "an adapter that misbehaves" do
    test "answering with something that is not an outcome is a refusal" do
      assert Access.authorize({:read, "x"}, nil, configured(Silent)) ==
               {:error, {:invalid_adapter, Silent, nil}}
    end

    test "answering with a grant nobody validated is a refusal" do
      assert {:error, {:invalid_grant, [one_per: _]}} =
               Access.authorize({:read, "x"}, nil, configured(Loose))
    end

    test "not implementing the callback at all is a refusal" do
      assert Access.authorize({:read, "x"}, nil, configured(NotAnAdapter)) ==
               {:error, {:invalid_adapter, NotAnAdapter, :does_not_implement_authorize_2}}

      assert {:error, {:invalid_adapter, _module, :does_not_implement_authorize_2}} =
               Access.authorize({:read, "x"}, nil, configured(EhSurveys.NotAModuleAnywhere))
    end

    test "being configured as something that is not a module at all is a refusal" do
      assert {:error, {:invalid_adapter, Access, "MyApp.Access"}} =
               Access.authorize({:read, "x"}, nil, configured("MyApp.Access"))

      assert Access.adapter!(Config.resolve(access: "MyApp.Access")) == EhSurveys.Access.Deny
    end

    test "a configuration that is not a configuration is a refusal" do
      assert {:error, {:invalid_adapter, Config, :nonsense}} =
               Access.authorize({:read, "x"}, nil, config: :nonsense)
    end
  end

  describe "the context" do
    test "reaches the adapter untouched, whatever it is" do
      for context <- [
            :an_atom,
            {:a, :tuple},
            %{actor: :auditor},
            [keyword: :list],
            self(),
            fn -> :a_function end,
            nil
          ] do
        result = Access.authorize({:read, "sub_1"}, context, configured(Opinionated))

        assert match?({:ok, %Grant{}}, result) or
                 match?({:error, {:denied, %{code: 403}}}, result)
      end
    end

    test "an adapter's own reason travels back untouched" do
      assert Access.authorize({:complete, "sub_1"}, nil, configured(Opinionated)) ==
               {:error, {:denied, %{reason: "not an auditor", code: 403}}}
    end
  end

  describe "Deny" do
    test "refuses every action, and cannot be talked round" do
      for name <- Access.actions() do
        assert Access.authorize({name, "x"}, :anything, configured(EhSurveys.Access.Deny)) ==
                 {:error, {:denied, :denied}}
      end
    end
  end

  describe "Public" do
    test "grants filling in, anonymously" do
      for name <- EhSurveys.Access.Public.granted() do
        assert {:ok, grant} =
                 Access.authorize({name, "x"}, nil, configured(EhSurveys.Access.Public))

        assert is_nil(grant.subject_ref)
        assert grant.identity_method == "public"
        assert grant.one_per == :none
      end
    end

    test "refuses reading, exporting and correcting" do
      for name <- Access.actions() -- EhSurveys.Access.Public.granted() do
        assert Access.authorize({name, "x"}, nil, configured(EhSurveys.Access.Public)) ==
                 {:error, {:denied, {:not_public, name}}}
      end
    end

    test "its grant cannot fill a signed definition, which is the point of anonymity" do
      {:ok, grant} = EhSurveys.Access.Public.authorize({:complete, "x"}, nil)

      assert {:error, [subject_ref: _]} = Grant.check(grant, :signed)
      assert Grant.check(grant, :sealed) == :ok
    end
  end

  test "a slug is checked with the library's own identifier rule" do
    assert Access.slug?("intake")
    refute Access.slug?("Intake Form")
    refute Access.slug?(nil)
  end
end
