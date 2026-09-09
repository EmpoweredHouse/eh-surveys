defmodule EhSurveys.GrantAttributionTest do
  @moduledoc """
  Attribution supplied once, at draft open, and carried to the record.

  `docs/design.md` §3 puts the host's answer in one place and this is the chain
  it travels: a grant opens a draft, the draft carries the references, and the
  same grant completes it and decides what slot the record occupies.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.Grant
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Submission

  defp published(opts \\ []) do
    {:ok, published, _warnings} = Definition.publish(Fixtures.definition(opts))
    published
  end

  defp grant!(attrs) do
    {:ok, grant} = Grant.new(Keyword.put_new(attrs, :identity_method, "badge"))
    grant
  end

  describe "opening a draft with a grant" do
    test "copies the references and the scope, and nothing else" do
      definition = published(assurance: :plain)
      grant = grant!(subject_ref: "u_1", operator_ref: "staff_7", scope: %{"tenant" => "acme"})

      draft = Fixtures.draft(definition, grant: grant)

      assert draft.subject_ref == "u_1"
      assert draft.operator_ref == "staff_7"
      assert draft.scope == %{"tenant" => "acme"}
      assert draft.device_ref == "device-1", "which tablet is not an authorisation"
    end

    test "refuses an anonymous grant against a signed definition" do
      definition = published(assurance: :signed, signature_required: :handwritten)
      grant = grant!(identity_method: "public")

      assert {:error, [subject_ref: {message, _options}]} =
               Draft.new(%{
                 definition: definition,
                 questions: definition.questions,
                 ttl: {:hours, 1},
                 grant: grant
               })

      assert message =~ "needs a signatory this library can name"
    end

    test "refuses a reference supplied twice, rather than merging them" do
      definition = published(assurance: :plain)
      grant = grant!(subject_ref: "u_1")

      for field <- [:subject_ref, :operator_ref, :scope] do
        attrs =
          Map.put(
            %{
              definition: definition,
              questions: definition.questions,
              ttl: {:hours, 1},
              grant: grant
            },
            field,
            "elsewhere"
          )

        assert {:error, [{^field, {message, []}}]} = Draft.new(attrs)

        assert message =~ "given once, at draft open"
      end
    end

    test "refuses something that is not a grant" do
      definition = published(assurance: :plain)

      assert {:error, [grant: {message, _options}]} =
               Draft.new(%{
                 definition: definition,
                 questions: definition.questions,
                 ttl: {:hours, 1},
                 grant: %{subject_ref: "u_1"}
               })

      assert message =~ "must be an"
    end

    test "refuses a grant nobody validated, rather than enforcing nothing" do
      definition = published(assurance: :plain)
      hand_built = %Grant{identity_method: "badge", one_per: :subject}

      assert {:error, [one_per: {message, _options}]} =
               Draft.new(%{
                 definition: definition,
                 questions: definition.questions,
                 ttl: {:hours, 1},
                 grant: hand_built
               })

      assert message =~ "no subject to be one per"
    end
  end

  describe "completing with a grant" do
    test "supplies the identity method, so the host does not restate it" do
      definition = published(assurance: :plain)
      grant = grant!(subject_ref: "u_1", identity_method: "oauth_google")

      record = Fixtures.record(definition, grant: grant)

      assert Submission.context(record).identity_method == "oauth_google"
    end

    test "resolves the slot the record occupies" do
      definition = published(assurance: :plain)

      for {one_per, key} <- [
            {:none, nil},
            {:subject, "u_1"},
            {{:key, "sha256:household"}, "sha256:household"}
          ] do
        grant = grant!(subject_ref: "u_1", one_per: one_per)
        record = Fixtures.record(definition, grant: grant, id: "record_#{inspect(one_per)}")

        assert Submission.dedup_key(record) == key
      end
    end

    test "refuses an identity method that disagrees with the grant" do
      definition = published(assurance: :plain)
      grant = grant!(subject_ref: "u_1", identity_method: "oauth_google")
      draft = Fixtures.draft(definition, grant: grant)

      assert {:error, [identity_method: {message, _options}]} =
               complete(draft, definition, grant: grant, identity_method: "something_else")

      assert message =~ "the grant is the authorisation"
    end

    test "accepts an identity method that agrees with the grant" do
      definition = published(assurance: :plain)
      grant = grant!(subject_ref: "u_1", identity_method: "oauth_google")
      draft = Fixtures.draft(definition, grant: grant)

      assert {:ok, record} =
               complete(draft, definition, grant: grant, identity_method: "oauth_google")

      assert Submission.context(record).identity_method == "oauth_google"
    end

    test "refuses a grant that is not the one the draft was opened with" do
      definition = published(assurance: :plain)
      draft = Fixtures.draft(definition, grant: grant!(subject_ref: "u_1"))

      assert {:error, [subject_ref: {message, _options}]} =
               complete(draft, definition, grant: grant!(subject_ref: "u_2"))

      assert message =~ "on the draft it is completing"
    end

    test "refuses an anonymous grant against a signed definition" do
      definition = published()
      draft = Fixtures.draft(definition, grant: grant!(subject_ref: "u_1"))
      anonymous = %{grant!(subject_ref: "u_1") | subject_ref: nil}

      assert {:error, [subject_ref: _]} = complete(draft, definition, grant: anonymous)
    end

    test "refuses something that is not a grant" do
      definition = published(assurance: :plain)
      draft = Fixtures.draft(definition)

      assert {:error, [grant: {message, _options}]} =
               complete(draft, definition, grant: :not_a_grant)

      assert message =~ "must be an"
    end

    # A grant that `Grant.new/1` would have refused reaches a record with no
    # slot, and the host believes one response per person is being enforced.
    test "refuses a grant nobody validated, at this end of the fill too" do
      definition = published(assurance: :plain)
      draft = Fixtures.draft(definition)
      hand_built = %Grant{identity_method: "badge", one_per: :subject}

      assert {:error, [one_per: {message, _options}]} =
               complete(draft, definition, grant: hand_built)

      assert message =~ "no subject to be one per"
    end

    test "names the field a conflicting value was given for" do
      definition = published(assurance: :plain)
      draft = Fixtures.draft(definition)

      assert {:error, [channel: {message, []}]} =
               complete(draft, definition, channel: :conflicting, identity_method: "badge")

      assert message =~ "is required"
    end

    test "a correction takes no slot, whatever the grant says" do
      definition = published(assurance: :plain)
      grant = grant!(subject_ref: "u_1", one_per: :subject)

      original = Fixtures.record(definition, grant: grant, id: "original")
      assert Submission.dedup_key(original) == "u_1"

      draft = Fixtures.draft(definition, id: "again", grant: grant)
      {:ok, traversal} = Fixtures.traverse(definition, draft)

      assert {:ok, correction} =
               Submission.correct(original, draft,
                 id: "successor",
                 reason: "the age was wrong",
                 definition: definition,
                 grant: grant,
                 path: traversal.path,
                 channel: "kiosk",
                 flow_version: "flow-v1"
               )

      assert is_nil(Submission.dedup_key(correction))
    end
  end

  describe "loading a record" do
    test "refuses a stored successor that claims a slot" do
      definition = published(assurance: :plain)
      grant = grant!(subject_ref: "u_1", one_per: :subject)
      record = Fixtures.record(definition, grant: grant)

      rows = elem(EhSurveys.Store.Submission.to_rows(record, definition, loaders: loaders()), 1)

      assert {:error, [dedup_key: {message, []}]} =
               EhSurveys.Store.Submission.from_rows(
                 %{rows | supersedes_id: "elsewhere", superseded_reason: "why"},
                 definition,
                 loaders: loaders()
               )

      assert message =~ "already holds that slot"
    end

    test "refuses a slot that is not an opaque key" do
      definition = published(assurance: :plain)
      record = Fixtures.record(definition)
      rows = elem(EhSurveys.Store.Submission.to_rows(record, definition, loaders: loaders()), 1)

      assert {:error, [dedup_key: {message, _options}]} =
               EhSurveys.Store.Submission.from_rows(
                 %{rows | dedup_key: ""},
                 definition,
                 loaders: loaders()
               )

      assert message =~ "opaque key or absent"
    end
  end

  defp loaders, do: Fixtures.loaders()

  defp complete(draft, definition, opts) do
    {:ok, traversal} = Fixtures.traverse(definition, draft)

    Submission.complete(
      draft,
      Keyword.merge(
        [
          id: "record-1",
          definition: definition,
          path: traversal.path,
          channel: "kiosk",
          flow_version: "flow-v1"
        ],
        opts
      )
    )
  end
end
