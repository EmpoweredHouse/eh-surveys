defmodule EhSurveys.SubmissionLoadTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Integrity
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Store.Submission, as: Rows
  alias EhSurveys.Submission

  defp published(opts \\ []) do
    {:ok, published, _warnings} = Definition.publish(Fixtures.definition(opts))
    published
  end

  # The members `load/1` takes, taken from a record this module built through
  # the ordinary path — so a test can change exactly one of them and see what
  # loading says about it.
  defp members(record, definition) do
    %{
      id: Submission.id(record),
      definition_slug: Submission.definition_slug(record),
      definition_version: Submission.definition_version(record),
      assurance: Submission.assurance(record),
      state: if(Submission.withdrawn?(record), do: :withdrawn, else: :complete),
      channel: Submission.context(record).channel,
      identity_method: Submission.context(record).identity_method,
      signer_role: Submission.context(record).signer_role,
      subject_ref: Submission.context(record).subject_ref,
      operator_ref: Submission.context(record).operator_ref,
      device_ref: Submission.context(record).device_ref,
      scope: Submission.context(record).scope,
      submitted_at: Submission.submitted_at(record),
      received_at: Submission.received_at(record),
      answers: Submission.answers(record),
      path: Submission.path(record),
      ink: Submission.ink(record),
      questions: Rows.snapshot(definition, Submission.path(record)),
      signed_payload: Submission.bytes(record),
      digest: Submission.digest(record),
      canon_version: Submission.versions(record).canon,
      flow_version: Submission.versions(record).flow,
      supersedes_id: nil,
      superseded_reason: nil
    }
  end

  describe "a record the rows still describe" do
    test "loads, and is the record that was completed" do
      definition = published()
      record = Fixtures.record(definition)

      assert Submission.load(members(record, definition)) == {:ok, record}
    end

    test "loads at plain, where there is nothing to compare bytes against" do
      definition = published(slug: "plain_load", assurance: :plain)
      record = Fixtures.record(definition)

      assert Submission.load(members(record, definition)) == {:ok, record}
    end
  end

  describe "the bytes and the projection" do
    test "a projection that no longer encodes to the stored bytes is refused" do
      definition = published()
      record = Fixtures.record(definition)
      members = members(record, definition)
      drifted = %{members | answers: Map.put(members.answers, "age", 1)}

      assert {:error, [signed_payload: {message, []}]} = Submission.load(drifted)
      assert message =~ "the projection"
    end

    test "a digest that does not match the stored bytes is refused" do
      definition = published()
      record = Fixtures.record(definition)
      members = members(record, definition)
      elsewhere = Integrity.digest("not these bytes")

      assert {:error, [digest: {message, []}]} = Submission.load(%{members | digest: elsewhere})
      assert message =~ "does not verify"
    end

    test "a digest naming an algorithm this version cannot compute still loads" do
      definition = published()
      members = members(Fixtures.record(definition), definition)
      future = "sha3_512:" <> String.duplicate("ab", 64)

      assert {:ok, loaded} = Submission.load(%{members | digest: future})
      assert Submission.verify(loaded) == {:error, :unknown_algorithm}
    end

    test "a sealed record missing its bytes or its digest is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      for absent <- [%{members | signed_payload: nil}, %{members | digest: nil}] do
        assert {:error, [signed_payload: {message, _options}]} = Submission.load(absent)
        assert message =~ "carries canonical bytes and a digest"
      end
    end

    test "a plain record carrying bytes or a digest is refused" do
      definition = published(slug: "plain_bytes", assurance: :plain)
      members = members(Fixtures.record(definition), definition)

      assert {:error, [signed_payload: {message, _options}]} =
               Submission.load(%{members | signed_payload: "bytes"})

      assert message =~ "a %{plain} record has none"

      assert {:error, [digest: _]} = Submission.load(%{members | digest: "sha256:00"})
    end

    test "a payload the encoder refuses names the clause, and never the value" do
      # The encoder's own §2.4 message interpolates the value it refused, and
      # here that value is somebody's stored answer being read back by somebody
      # who did not write it — and reported onward by `EhSurveys.Verification`
      # to an operator and a `mix` command. So the read path carries the clause
      # and not the message. `complete/2` still carries the message, because
      # there the caller supplied the value a moment ago.
      definition = published()
      members = members(Fixtures.record(definition), definition)
      key = members.answers |> Map.keys() |> Enum.sort() |> hd()
      answers = Map.put(members.answers, key, {:no, :encoding, "penicillin allergy"})

      assert {:error, [payload: {message, [clause: clause]}]} =
               Submission.load(%{members | answers: answers})

      assert clause == "2.4"
      assert message =~ "cannot be encoded under canon-v1 §%{clause}"
      refute message =~ "penicillin"
    end

    test "a record naming a canon version this release cannot encode loads" do
      # §7.5's reading of an unknown digest algorithm, applied to the encoder:
      # re-encoding a later version's projection with the canon-v1 encoder
      # produces different bytes, and reporting that as a disagreement would
      # raise an incident about a record that is fine. The digest is still
      # checked, because hashing needs no encoder.
      definition = published()
      members = members(Fixtures.record(definition), definition)

      assert {:ok, loaded} = Submission.load(%{members | canon_version: "canon-v9"})
      assert Submission.versions(loaded).canon == "canon-v9"
      assert Submission.verify(loaded) == :ok

      # And the half that was not answered is reported as unanswered rather
      # than lost: EhSurveys.Verification calls it `:not_checked`.
      refute EhSurveys.Canonical.encodable?("canon-v9")
    end
  end

  describe "the biconditionals of §6.4.2, §6.6.3 and §6.6.4" do
    test "an answer that is not answered on the path is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      assert {:error, [{"terms", {message, [member: :answers]}}]} =
               Submission.load(%{members | answers: Map.put(members.answers, "terms", "text")})

      assert message =~ "is not answered on the path"
    end

    test "a question answered on the path with no answer is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      assert {:error, [{"age", {message, [member: :answers]}}]} =
               Submission.load(%{members | answers: Map.delete(members.answers, "age")})

      assert message =~ "is absent from"
    end

    test "ink for something that is not an answered signature is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)
      geometry = Fixtures.ink()

      assert {:error, [{"age", {_message, [member: :ink]}}]} =
               Submission.load(%{members | ink: Map.put(members.ink, "age", geometry)})
    end

    test "an answered signature with no ink is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      assert {:error, [{"sign", {message, [member: :ink]}}]} =
               Submission.load(%{members | ink: %{}})

      assert message =~ "is absent from"
    end
  end

  describe "the path" do
    test "a step naming a question with no snapshot is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      assert {:error, [{"age", {message, []}} | _rest]} =
               Submission.load(%{members | questions: Map.delete(members.questions, "age")})

      assert message =~ "carries no question text"
    end

    test "a step with a negative edge ordinal is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      assert {:error, [{"consent", {message, [edge: -1]}}]} =
               Submission.load(%{members | path: patch_step(members.path, "consent", :edge, -1)})

      assert message =~ "non-negative ordinal"
    end

    test "a step with an outcome that is not one of the four is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      path = patch_step(members.path, "consent", :outcome, :abandoned)

      assert {:error, [{"consent", {message, _options}} | _rest]} =
               Submission.load(%{members | path: path})

      assert message =~ "not one of the four"
    end

    test "a step that is not a step at all is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      assert {:error, errors} = Submission.load(%{members | path: [:consent | members.path]})

      assert Enum.any?(errors, fn
               {:path, {message, _options}} -> message =~ "a step is"
               _other -> false
             end)
    end

    test "a snapshot carrying something that is not a type name is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)
      untyped = put_in(members.questions["age"]["type"], 7)

      assert {:error, [{"age", {message, [type: "7"]}}]} = Submission.load(untyped)

      assert message =~ "a stored type is a name"
    end

    test "a question appearing twice on the path is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)
      repeated = members.path ++ [List.first(members.path)]

      assert {:error, errors} = Submission.load(%{members | path: repeated})
      assert Enum.any?(errors, fn {_field, {message, _}} -> message =~ "appears twice" end)
    end
  end

  describe "the enumerations" do
    test "a level nothing declares is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      assert {:error, [assurance: {message, _options}]} =
               Submission.load(%{members | assurance: :notarised})

      assert message =~ "not one of"
    end

    test "a state nothing declares is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      assert {:error, [state: {message, _options}]} =
               Submission.load(%{members | state: :abandoned})

      assert message =~ "not a recorded state"
    end

    test "a sealed record stored as withdrawn is refused" do
      definition = published()
      members = members(Fixtures.record(definition), definition)

      assert {:error, [state: {message, _options}]} =
               Submission.load(%{members | state: :withdrawn})

      assert message =~ "withdrawn in place"
    end

    test "a plain record stored as withdrawn loads" do
      definition = published(slug: "plain_withdrawn", assurance: :plain)
      members = members(Fixtures.record(definition), definition)

      assert {:ok, loaded} = Submission.load(%{members | state: :withdrawn})
      assert Submission.withdrawn?(loaded)
    end
  end

  defp patch_step(path, key, field, value) do
    Enum.map(path, fn
      %{question: ^key} = step -> Map.put(step, field, value)
      step -> step
    end)
  end
end
