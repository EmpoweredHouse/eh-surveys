defmodule EhSurveys.SubmissionTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Canonical.V1
  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.FieldType
  alias EhSurveys.Integrity
  alias EhSurveys.Question
  alias EhSurveys.Submission

  doctest Submission

  @completion [
    channel: "kiosk",
    identity_method: "session",
    flow_version: "flow-v1",
    submitted_at: ~U[2026-09-07 11:02:04.318Z]
  ]

  setup do
    %{sealed: fixture(:sealed), plain: fixture(:plain)}
  end

  defp fixture(assurance) do
    {:ok, definition} =
      EhSurveys.TestDefinition.new(
        slug: "intake",
        kind: :consent,
        assurance: assurance,
        signature_required: :none
      )

    {:ok, published, []} = Definition.publish(definition)

    {:ok, allergy} =
      Question.new(%{
        key: "allergy",
        label: "Any drug allergies?",
        gate: :required,
        type: %FieldType.Boolean{}
      })

    {:ok, details} =
      Question.new(%{
        key: "allergy_details",
        label: "Which ones?",
        gate: :optional,
        type: %FieldType.Text{}
      })

    {:ok, weight} =
      Question.new(%{
        key: "weight",
        label: "Weight in kg",
        gate: :required,
        type: %FieldType.Number{}
      })

    {:ok, terms} =
      Question.new(%{
        key: "terms",
        label: "The terms you are agreeing to",
        gate: :optional,
        type: %FieldType.Statement{}
      })

    {:ok, draft} =
      Draft.new(%{
        definition: published,
        questions: [allergy, details, weight, terms],
        ttl: {:hours, 2}
      })

    %{definition: published, draft: draft}
  end

  defp filled(%{draft: draft} = context) do
    {:ok, draft} = Draft.put_answer(draft, "allergy", true)
    {:ok, draft} = Draft.put_answer(draft, "weight", 72.5)
    %{context | draft: draft}
  end

  defp path do
    [
      %{question: "allergy", edge: 0, outcome: :answered},
      %{question: "weight", edge: 0, outcome: :answered}
    ]
  end

  defp complete(context, overrides \\ []) do
    context = filled(context)

    Submission.complete(
      context.draft,
      Keyword.merge(@completion ++ [definition: context.definition, path: path()], overrides)
    )
  end

  describe "complete/2 at :sealed" do
    test "produces bytes and a tagged digest over them", %{sealed: sealed} do
      {:ok, submission} = complete(sealed)

      assert Submission.sealed?(submission)
      assert is_binary(Submission.bytes(submission))
      assert {:ok, "sha256", _hex} = Integrity.split(Submission.digest(submission))
      assert Submission.verify(submission) == :ok
    end

    test "the bytes are the payload canon-v1 Appendix A describes", %{sealed: sealed} do
      {:ok, submission} = complete(sealed)
      bytes = Submission.bytes(submission)

      # Byte order puts answers first and template last; §3.3.7 strips the
      # trailing zero from 72.5; ink is {} rather than absent (§6.7.5).
      assert String.starts_with?(bytes, ~S({"answers":{"allergy":true,"weight":72.5}))
      assert String.ends_with?(bytes, ~S("template":{"slug":"intake","version":1}}))
      assert bytes =~ ~S("ink":{})
      assert bytes =~ ~S("canon":"canon-v1")
      assert bytes =~ ~S("submitted_at":"2026-09-07T11:02:04.318Z")
    end

    test "re-encoding the record's own payload reproduces the bytes exactly", %{sealed: sealed} do
      # §9.3: a receiving server independently re-encodes and compares. If that
      # is to mean anything, our own encoder has to be a fixed point.
      {:ok, submission} = complete(sealed)

      assert {:ok, decoded} = Jason.decode(Submission.bytes(submission))

      assert decoded |> V1.encode_payload() |> IO.iodata_to_binary() ==
               Submission.bytes(submission)
    end

    test "the questions member carries only what was presented", %{sealed: sealed} do
      {:ok, submission} = complete(sealed)
      bytes = Submission.bytes(submission)

      assert bytes =~ ~S("label":"Any drug allergies?")
      assert bytes =~ ~S("label":"Weight in kg")

      # `allergy_details` and `terms` are questions of the definition that this
      # respondent was never shown. §6.5 records what was shown.
      refute bytes =~ "Which ones?"
      refute bytes =~ "terms"
    end
  end

  describe "complete/2 at :plain" do
    test "produces no bytes and no digest, because :plain promises neither", %{plain: plain} do
      {:ok, submission} = complete(plain)

      refute Submission.sealed?(submission)
      assert Submission.bytes(submission) == nil
      assert Submission.digest(submission) == nil
      assert Submission.answers(submission) == %{"allergy" => true, "weight" => 72.5}
    end

    test "verify/1 says not sealed, which is not the same as broken", %{plain: plain} do
      {:ok, submission} = complete(plain)
      assert Submission.verify(submission) == {:error, :not_sealed}
    end
  end

  describe "pruning" do
    test "an answer on a branch not taken does not survive completion", %{sealed: sealed} do
      # The draft keeps it (flow-v1 §6.4.1); the record must not (§6.4.2).
      context = filled(sealed)
      {:ok, draft} = Draft.put_answer(context.draft, "allergy_details", "penicillin")

      assert draft.answers["allergy_details"] == "penicillin"

      {:ok, submission} =
        Submission.complete(
          draft,
          @completion ++ [definition: context.definition, path: path()]
        )

      assert Map.keys(Submission.answers(submission)) == ["allergy", "weight"]
      refute Submission.bytes(submission) =~ "penicillin"
    end

    test "a statement is on the path and never in answers, per §6.4.2", %{sealed: sealed} do
      context = filled(sealed)

      {:ok, submission} =
        Submission.complete(
          context.draft,
          @completion ++
            [
              definition: context.definition,
              path: path() ++ [%{question: "terms", edge: 0, outcome: :presented}]
            ]
        )

      refute Map.has_key?(Submission.answers(submission), "terms")
      assert Submission.bytes(submission) =~ ~S("outcome":"presented","question":"terms")
    end

    test "a refused answer is on the path and carries no value", %{sealed: sealed} do
      context = filled(sealed)
      {:ok, draft} = Draft.put_outcome(context.draft, "weight", :refused)

      {:ok, submission} =
        Submission.complete(
          draft,
          @completion ++
            [
              definition: context.definition,
              path: [
                %{question: "allergy", edge: 0, outcome: :answered},
                %{question: "weight", edge: 0, outcome: :refused}
              ]
            ]
        )

      assert Map.keys(Submission.answers(submission)) == ["allergy"]
      assert Submission.bytes(submission) =~ ~S("outcome":"refused")
    end

    test "a path claiming an answer the draft does not hold is refused", %{sealed: sealed} do
      context = filled(sealed)

      assert {:error, [{"allergy_details", {message, []}}]} =
               Submission.complete(
                 context.draft,
                 @completion ++
                   [
                     definition: context.definition,
                     path: path() ++ [%{question: "allergy_details", edge: 0, outcome: :answered}]
                   ]
               )

      assert message =~ "the draft holds no value"
    end
  end

  describe "complete/2 refusals" do
    test "a definition that is not the one the draft pinned", %{sealed: sealed} do
      {:ok, other} =
        EhSurveys.TestDefinition.new(
          slug: "other",
          kind: :survey,
          assurance: :sealed,
          signature_required: :none
        )

      {:ok, published, []} = Definition.publish(other)

      assert {:error, [definition: {message, opts}]} = complete(sealed, definition: published)
      assert message =~ "the draft was opened against"
      assert opts[:pinned] == "intake v1"
    end

    test "a definition that is a draft, or not a definition at all", %{sealed: sealed} do
      {:ok, unpublished} =
        EhSurveys.TestDefinition.new(
          slug: "intake",
          kind: :consent,
          assurance: :sealed,
          signature_required: :none
        )

      assert {:error, [definition: {"must be published", []}]} =
               complete(sealed, definition: unpublished)

      assert {:error, [definition: {"must be an %{struct}", _}]} = complete(sealed, definition: :x)
    end

    test "a missing or malformed path", %{sealed: sealed} do
      for path <- [nil, [], "path"] do
        assert {:error, [path: {"must be a non-empty list of %{shape}", _}]} =
                 complete(sealed, path: path)
      end

      assert {:error, [{:path, {message, _}}]} = complete(sealed, path: [:allergy])
      assert message =~ "a step is"
    end

    test "a path step that is not a question, has a bad edge, or a bad outcome", %{sealed: sealed} do
      assert {:error, [{"nonesuch", {message, []}}]} =
               complete(sealed, path: [%{question: "nonesuch", edge: 0, outcome: :answered}])

      assert message =~ "not a question of this definition"

      assert {:error, [{"allergy", {"has edge %{edge}" <> _, [edge: -1]}}]} =
               complete(sealed, path: [%{question: "allergy", edge: -1, outcome: :answered}])

      assert {:error, [{"allergy", {"has outcome %{outcome}" <> _, [outcome: :abandoned]}}]} =
               complete(sealed, path: [%{question: "allergy", edge: 0, outcome: :abandoned}])
    end

    test "a key twice on the path, because this version has no loops", %{sealed: sealed} do
      assert {:error, [{"allergy", {message, []}}]} = complete(sealed, path: path() ++ path())
      assert message =~ "appears twice"
    end

    test "a missing channel or identity_method, both required with no default", %{sealed: sealed} do
      assert {:error, [channel: {"is required, and is never null", []}]} =
               complete(sealed, channel: nil)

      assert {:error, [identity_method: {"is required, and is never null", []}]} =
               complete(sealed, identity_method: nil)

      assert {:error, [channel: _, identity_method: _]} =
               complete(sealed, channel: "", identity_method: 7)
    end

    test "a signer_role that is not text, and an ink that is not a map", %{sealed: sealed} do
      assert {:error, [signer_role: {"must be text, or absent", []}]} =
               complete(sealed, signer_role: :guardian)

      assert {:error, [ink: {"must be a map keyed by question key", []}]} =
               complete(sealed, ink: [])
    end

    test "a missing flow_version, because the bytes name the specification", %{
      sealed: sealed,
      plain: plain
    } do
      for version <- [nil, ""] do
        assert {:error, [flow_version: {message, [level: :sealed]}]} =
                 complete(sealed, flow_version: version)

        assert message =~ "is required from"
      end

      # At :plain there are no bytes, so there is nothing to name.
      assert {:ok, submission} = complete(plain, flow_version: nil)
      assert submission.flow_version == nil

      # A value given at :plain is still checked, because it reaches the record
      # either way and an unchecked member is a member nobody validated. A
      # store asks for one there too, so this is the ordinary case rather than
      # a corner: `EhSurveys.Store.Submission` says why.
      assert {:ok, named} = complete(plain, flow_version: "flow-v1")
      assert named.flow_version == "flow-v1"

      for version <- ["", :flow_v1] do
        assert {:error, [flow_version: {message, []}]} =
                 complete(plain, flow_version: version)

        assert message =~ "or be absent"
      end
    end

    test "an ink that does not match the path is an error, not an exception", %{sealed: sealed} do
      # §6 is enforced in one place — the encoder, which raises because §2.4
      # makes every rejection hard. complete/2 promises an error list, so the
      # rejection is translated rather than duplicated.
      assert {:error, [payload: {message, [clause: "6.6.4"]}]} =
               complete(sealed, ink: %{"nonesuch" => %{"h" => 1, "w" => 1, "strokes" => []}})

      assert message =~ "canon-v1 §6.6.4"

      # A malformed capture *for a signature that is on the path* is where the
      # shape rules fire; for any other key the biconditional fires first.
      context = filled(sealed)

      {:ok, signature} =
        Question.new(%{
          key: "sign",
          label: "Sign here",
          gate: :required,
          type: %FieldType.Signature{}
        })

      {:ok, draft} =
        Draft.new(%{
          definition: context.definition,
          questions: Map.values(context.draft.questions) ++ [signature],
          ttl: {:hours, 1}
        })

      {:ok, draft} = Draft.put_answer(draft, "allergy", true)
      {:ok, draft} = Draft.put_answer(draft, "weight", 72.5)

      assert {:error, [payload: {_message, [clause: "6.7"]}]} =
               Submission.complete(
                 draft,
                 @completion ++
                   [
                     definition: context.definition,
                     path: path() ++ [%{question: "sign", edge: 0, outcome: :answered}],
                     ink: %{"sign" => %{"h" => 1}}
                   ]
               )
    end

    test "a submitted_at that is not a DateTime", %{sealed: sealed} do
      assert {:error, [submitted_at: {"must be a %{struct}", [struct: DateTime]}]} =
               complete(sealed, submitted_at: "2026-09-07")

      assert {:error, [received_at: {"must be a %{struct}", [struct: DateTime]}]} =
               complete(sealed, received_at: 0)
    end
  end

  describe "verify/1 reads the bytes and nothing else" do
    test "a mutated projection does not change the answer", %{sealed: sealed} do
      {:ok, submission} = complete(sealed)

      # §8.2: verification must not reconstruct the bytes from parsed answers.
      # So corrupting the projection cannot make verification fail — and this
      # is the test that proves the implementation reads only the bytes.
      tampered = %{submission | answers: %{"allergy" => false, "weight" => 0}}

      assert Submission.verify(tampered) == :ok
      assert Submission.answers(tampered) == %{"allergy" => false, "weight" => 0}
    end

    test "one mutated byte of the payload does change it", %{sealed: sealed} do
      {:ok, submission} = complete(sealed)
      bytes = Submission.bytes(submission)

      flipped = String.replace(bytes, ~S("allergy":true), ~S("allergy":fals), global: false)
      refute flipped == bytes

      assert Submission.verify(%{submission | signed_payload: flipped}) ==
               {:error, :digest_mismatch}
    end

    test "a mutated digest changes it too", %{sealed: sealed} do
      {:ok, submission} = complete(sealed)

      assert Submission.verify(%{submission | digest: "sha256:" <> String.duplicate("0", 64)}) ==
               {:error, :digest_mismatch}
    end

    test "an algorithm this version cannot compute is not corruption", %{sealed: sealed} do
      # §7.5 makes adding an algorithm additive, so an older release will meet
      # a record written under a newer one. "I cannot check this" must not read
      # as "this record is broken".
      {:ok, submission} = complete(sealed)

      for digest <- ["sha3-256:" <> String.duplicate("0", 64), "nonsense", "", ":x"] do
        assert Submission.verify(%{submission | digest: digest}) ==
                 {:error, :unknown_algorithm}
      end
    end
  end

  describe "correct/3" do
    test "supersedes with a reason, and both records remain readable", %{sealed: sealed} do
      {:ok, original} = complete(sealed)

      context = filled(sealed)
      {:ok, draft} = Draft.put_answer(context.draft, "weight", 73.0)
      {:ok, original_with_id} = {:ok, %{original | id: "sub_1"}}

      {:ok, corrected} =
        Submission.correct(
          original_with_id,
          draft,
          @completion ++
            [
              definition: context.definition,
              path: path(),
              reason: "weight was mistyped at the desk"
            ]
        )

      assert Submission.supersedes(corrected) ==
               {"sub_1", "weight was mistyped at the desk"}

      # Both verify, and neither was edited to make that true.
      assert Submission.verify(original_with_id) == :ok
      assert Submission.verify(corrected) == :ok

      assert Submission.answers(original_with_id)["weight"] == 72.5
      assert Submission.answers(corrected)["weight"] == 73.0

      refute Submission.bytes(original_with_id) == Submission.bytes(corrected)
      refute Submission.digest(original_with_id) == Submission.digest(corrected)
    end

    test "a correction without a reason is refused", %{sealed: sealed} do
      {:ok, original} = complete(sealed)
      context = filled(sealed)

      for reason <- [nil, "", :mistyped] do
        assert {:error, [reason: {message, []}]} =
                 Submission.correct(
                   original,
                   context.draft,
                   @completion ++
                     [definition: context.definition, path: path(), reason: reason]
                 )

        assert message =~ "cannot be told"
      end
    end

    test "a correction of a different document is refused", %{sealed: sealed} do
      {:ok, original} = complete(sealed)
      original = %{original | id: "sub_1"}

      {:ok, elsewhere} =
        EhSurveys.TestDefinition.new(
          slug: "elsewhere",
          kind: :survey,
          assurance: :sealed,
          signature_required: :none
        )

      {:ok, elsewhere_published, []} = Definition.publish(elsewhere)

      {:ok, question} =
        Question.new(%{key: "a", label: "A", gate: :optional, type: %FieldType.Boolean{}})

      {:ok, elsewhere_draft} =
        Draft.new(%{definition: elsewhere_published, questions: [question], ttl: {:hours, 1}})

      assert {:error, [previous: {message, _opts}]} =
               Submission.correct(
                 original,
                 elsewhere_draft,
                 @completion ++
                   [
                     definition: elsewhere_published,
                     path: [%{question: "a", edge: 0, outcome: :skipped}],
                     reason: "a reason"
                   ]
               )

      assert message =~ "is a record of"
    end

    test "a record with no id cannot be superseded, because nothing would link them" do
      # This library mints no identifiers, so an unstored record is the normal
      # case rather than an edge one. Supersession is recorded only on the
      # successor, so a correction with no reference is unlinkable from both
      # sides.
      context = filled(fixture(:sealed))
      {:ok, original} = complete(context)

      assert original.id == nil

      assert {:error, [previous: {message, []}]} =
               Submission.correct(
                 original,
                 context.draft,
                 @completion ++ [definition: context.definition, path: path(), reason: "mistyped"]
               )

      assert message =~ "carries no id"
    end

    test "supersedes/1 is nil for a record that corrects nothing", %{sealed: sealed} do
      {:ok, submission} = complete(sealed)
      assert Submission.supersedes(submission) == nil
    end
  end

  describe "the record carries what the tables carry" do
    test "the pin, the level, the refs and the versions", %{sealed: sealed} do
      context = filled(sealed)

      {:ok, draft} =
        Draft.new(%{
          definition: context.definition,
          questions: Map.values(context.draft.questions),
          ttl: {:hours, 1},
          subject_ref: "s_41c9",
          operator_ref: "op_7",
          device_ref: "kiosk-2",
          scope: %{tenant: "one"}
        })

      {:ok, draft} = Draft.put_answer(draft, "allergy", true)
      {:ok, draft} = Draft.put_answer(draft, "weight", 72.5)

      {:ok, submission} =
        Submission.complete(
          draft,
          @completion ++ [definition: context.definition, path: path(), id: "sub_9"]
        )

      assert submission.id == "sub_9"
      assert submission.definition_slug == "intake"
      assert submission.definition_version == 1
      assert submission.assurance == :sealed
      assert submission.channel == "kiosk"
      assert submission.identity_method == "session"
      assert submission.subject_ref == "s_41c9"
      assert submission.operator_ref == "op_7"
      assert submission.device_ref == "kiosk-2"
      assert submission.scope == %{tenant: "one"}
      assert submission.canon_version == "canon-v1"
      assert submission.flow_version == "flow-v1"
      assert submission.state == :complete

      # The refs reach the bytes, because the record must state its own context.
      assert Submission.bytes(submission) =~ ~S("subject_ref":"s_41c9")
      assert Submission.bytes(submission) =~ ~S("device_ref":"kiosk-2")
    end

    test "submitted_at is truncated to three fractional digits, per §6.8", %{sealed: sealed} do
      for {given, expected} <- [
            {~U[2026-09-07 11:02:04.318999Z], "2026-09-07T11:02:04.318Z"},
            {~U[2026-09-07 11:02:04.300000Z], "2026-09-07T11:02:04.300Z"},
            {~U[2026-09-07 11:02:04Z], "2026-09-07T11:02:04.000Z"}
          ] do
        {:ok, submission} = complete(sealed, submitted_at: given)
        assert Submission.bytes(submission) =~ ~s("submitted_at":"#{expected}")
      end
    end
  end

  describe "the accessors" do
    test "path/1 returns the steps in presentation order", %{sealed: sealed} do
      {:ok, submission} = complete(sealed)

      assert Submission.path(submission) == path()
    end

    test "a signer_role and options reach the record", %{sealed: sealed} do
      context = filled(sealed)

      {:ok, choice} =
        FieldType.SelectOne.from_config(%{
          "options" => [
            %{"value" => "yes", "label" => "Yes"},
            %{"value" => "no", "label" => "No"}
          ]
        })

      {:ok, question} =
        Question.new(%{key: "agree", label: "Do you agree?", gate: :required, type: choice})

      {:ok, draft} =
        Draft.new(%{
          definition: context.definition,
          questions: [question],
          ttl: {:hours, 1}
        })

      {:ok, draft} = Draft.put_answer(draft, "agree", "no")

      {:ok, submission} =
        Submission.complete(
          draft,
          @completion ++
            [
              definition: context.definition,
              path: [%{question: "agree", edge: 1, outcome: :answered}],
              signer_role: "guardian"
            ]
        )

      assert submission.signer_role == "guardian"

      # §6.5.2: the option labels travel with the value, because a record that
      # said only "no" would be unprovable the moment somebody re-worded it.
      bytes = Submission.bytes(submission)
      assert bytes =~ ~S("options":[{"label":"Yes","value":"yes"},{"label":"No","value":"no"}])
      assert bytes =~ ~S("signer_role":"guardian")
    end

    test "a record with a digest but no bytes cannot verify either", %{sealed: sealed} do
      # Both halves are checked, because half a seal is not a seal.
      {:ok, submission} = complete(sealed)

      assert Submission.verify(%{submission | digest: nil}) == {:error, :not_sealed}
      assert Submission.verify(%{submission | signed_payload: nil}) == {:error, :not_sealed}
    end
  end

  describe "inspect" do
    test "redacts answers, ink and the bytes", %{sealed: sealed} do
      context = filled(sealed)
      {:ok, draft} = Draft.put_answer(context.draft, "allergy_details", "penicillin, severe")

      {:ok, submission} =
        Submission.complete(
          draft,
          @completion ++
            [
              definition: context.definition,
              path: path() ++ [%{question: "allergy_details", edge: 0, outcome: :answered}]
            ]
        )

      printed = inspect(submission, pretty: true)

      refute printed =~ "penicillin"
      refute printed =~ "72.5"
      assert printed =~ "redacted"
      assert printed =~ "intake v1"
      assert printed =~ "sha256:"
    end

    test "a plain record prints no payload at all", %{plain: plain} do
      {:ok, submission} = complete(plain)
      printed = inspect(submission)

      refute printed =~ "72.5"
      assert printed =~ "signed_payload: nil"
    end
  end
end
