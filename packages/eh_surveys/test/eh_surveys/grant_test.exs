defmodule EhSurveys.GrantTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Grant

  doctest Grant

  defp definition(assurance) do
    {:ok, definition} =
      Definition.new(
        slug: "intake",
        kind: :consent,
        assurance: assurance,
        signature_required: :none
      )

    definition
  end

  describe "what a grant carries" do
    test "an anonymous one is legal, and says so by having no subject" do
      assert {:ok, grant} = Grant.new(identity_method: "public")
      assert is_nil(grant.subject_ref)
      assert is_nil(grant.operator_ref)
      assert grant.one_per == :none
      assert Grant.valid?(grant)
    end

    test "an attributed one carries the references the record will" do
      assert {:ok, grant} =
               Grant.new(
                 subject_ref: "u_1",
                 operator_ref: "staff_7",
                 identity_method: "badge",
                 scope: %{"tenant" => "acme"}
               )

      assert Grant.attribution(grant) == %{
               subject_ref: "u_1",
               operator_ref: "staff_7",
               scope: %{"tenant" => "acme"}
             }
    end

    test "refuses a reference that is not an opaque one" do
      for {field, value} <- [subject_ref: "", operator_ref: 7, subject_ref: :u_1] do
        assert {:error, errors} =
                 Grant.new([{field, value}] ++ [identity_method: "badge"])

        assert Keyword.has_key?(errors, field)
      end
    end

    test "refuses a scope a record could not carry" do
      assert {:error, [scope: {message, []}]} =
               Grant.new(identity_method: "badge", scope: %{"who" => self()})

      assert message =~ "map of data a record can carry"

      assert {:error, [scope: _]} = Grant.new(identity_method: "badge", scope: "acme")
    end

    test "requires an identity method, and it is a string" do
      assert_raise ArgumentError, fn -> Grant.new(subject_ref: "u_1") end

      for value <- ["", :oauth_google, nil, 7] do
        assert {:error, [identity_method: {message, []}]} = Grant.new(identity_method: value)
        assert message =~ "is required"
      end
    end
  end

  describe "one response per person" do
    test "defaults to as many as the host authorised" do
      {:ok, grant} = Grant.new(subject_ref: "u_1", identity_method: "badge")

      assert grant.one_per == :none
      assert is_nil(Grant.dedup_key(grant))
    end

    test "per subject is the subject, and needs one" do
      {:ok, grant} = Grant.new(subject_ref: "u_1", identity_method: "badge", one_per: :subject)
      assert Grant.dedup_key(grant) == "u_1"

      assert {:error, [one_per: {message, [setting: :subject]}]} =
               Grant.new(identity_method: "public", one_per: :subject)

      assert message =~ "no subject to be one per"
    end

    test "per key is the host's own digest, and the library never reads it" do
      {:ok, grant} = Grant.new(identity_method: "public", one_per: {:key, "sha256:household"})

      assert Grant.dedup_key(grant) == "sha256:household"
    end

    test "refuses a setting that is neither" do
      for setting <- [:everyone, {:key, ""}, {:key, :atom}, "subject", nil] do
        assert {:error, [one_per: {message, _options}]} =
                 Grant.new(identity_method: "public", one_per: setting)

        assert message =~ "must be"
      end
    end
  end

  describe "check/2" do
    test "an anonymous grant may fill anything below the signed tiers" do
      {:ok, grant} = Grant.new(identity_method: "public")

      for level <- [:plain, :sealed] do
        assert Grant.check(grant, definition(level)) == :ok
      end
    end

    test "an anonymous grant may not fill a signed one, or anything above it" do
      {:ok, grant} = Grant.new(identity_method: "public")

      for level <- [:signed, :timestamped, :qualified] do
        assert {:error, [subject_ref: {message, options}]} =
                 Grant.check(grant, definition(level))

        assert message =~ "needs a signatory this library can name"
        assert options[:level] == level
      end
    end

    test "a grant with a subject may fill any of them" do
      {:ok, grant} = Grant.new(subject_ref: "u_1", identity_method: "badge")

      for level <- [:plain, :sealed, :signed, :timestamped, :qualified] do
        assert Grant.check(grant, definition(level)) == :ok
      end
    end

    test "takes a level as readily as a definition, because the rule is the ladder's" do
      {:ok, grant} = Grant.new(identity_method: "public")

      assert Grant.check(grant, :plain) == :ok
      assert {:error, _errors} = Grant.check(grant, :signed)
    end
  end

  describe "errors/1 and valid?/1" do
    test "answer about a struct nobody validated" do
      hand_built = %Grant{identity_method: "badge", one_per: :subject}

      refute Grant.valid?(hand_built)
      assert [one_per: _] = Grant.errors(hand_built)
    end

    test "answer about something that is not a grant at all" do
      refute Grant.valid?(%{identity_method: "badge"})
      assert [grant: {message, _options}] = Grant.errors(:not_a_grant)
      assert message =~ "must be an"
    end
  end

  test "inspecting a grant does not print who it is about" do
    {:ok, grant} =
      Grant.new(
        subject_ref: "u_secret",
        operator_ref: "staff_secret",
        identity_method: "badge",
        scope: %{"tenant" => "acme_secret"},
        one_per: {:key, "sha256:household_secret"}
      )

    printed = inspect(grant)

    refute printed =~ "u_secret"
    refute printed =~ "staff_secret"
    refute printed =~ "acme_secret"
    refute printed =~ "household_secret"
    assert printed =~ "badge"
    assert printed =~ "redacted"
  end
end
