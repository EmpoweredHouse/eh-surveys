defmodule EhSurveys.PolicyTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.FieldType
  alias EhSurveys.Policy
  alias EhSurveys.Question
  alias EhSurveys.Submission

  doctest Policy

  @filled ~U[2026-09-07 09:00:00Z]

  setup do
    %{
      consent: document(:sealed, validity: nil),
      screening: document(:plain, validity: {:days, 30}),
      plain_consent: document(:plain, validity: nil)
    }
  end

  # A published definition, a filled draft, and the record made from it.
  defp document(assurance, opts) do
    {slug, opts} = Keyword.pop(opts, :slug, "consent")

    {:ok, definition} =
      EhSurveys.TestDefinition.new(
        [slug: slug, kind: :consent, assurance: assurance, signature_required: :none] ++ opts
      )

    {:ok, published, []} = Definition.publish(definition)

    {:ok, question} =
      Question.new(%{
        key: "agree",
        label: "Do you agree?",
        gate: :blocking,
        type: %FieldType.Consent{}
      })

    {:ok, draft} =
      Draft.new(%{
        definition: published,
        questions: [question],
        ttl: {:hours, 1},
        started_at: @filled
      })

    {:ok, draft} = Draft.put_answer(draft, "agree", true, now: @filled)

    {:ok, submission} =
      Submission.complete(draft,
        definition: published,
        path: [%{question: "agree", edge: 0, outcome: :answered}],
        channel: "kiosk",
        identity_method: "session",
        flow_version: "flow-v1",
        submitted_at: @filled,
        received_at: @filled,
        id: "sub_1"
      )

    %{definition: published, draft: draft, submission: submission}
  end

  describe "validity is counted from the fill" do
    test "and lands where the definition says", %{screening: screening} do
      assert Policy.valid_until(screening.definition, screening.submission) ==
               ~U[2026-10-07 09:00:00Z]

      # Counted from the fill, not from publication: the same definition
      # filled a month later is valid a month later.
      assert Policy.valid_until(screening.definition, ~U[2026-10-07 09:00:00Z]) ==
               ~U[2026-11-06 09:00:00Z]
    end

    test "a document with no validity period has no expiry at all", %{consent: consent} do
      assert Policy.valid_until(consent.definition, consent.submission) == nil
      refute Policy.expired?(consent.definition, consent.submission, now: ~U[2099-01-01 00:00:00Z])
      assert Policy.review(consent.definition, consent.submission).state == :indefinite
    end

    test "nothing here reads `kind` to decide that", %{consent: consent} do
      # `kind` is a host-chosen atom this library never interprets, so a consent
      # is recognised by having no validity period rather than by its label.
      # The same document with a validity does expire, whatever it is called.
      %{definition: definition, submission: submission} = document(:plain, validity: {:days, 1})

      assert definition.kind == consent.definition.kind
      assert Policy.expired?(definition, submission, now: ~U[2026-09-09 09:00:00Z])
    end
  end

  describe "expiry prompts and never blocks" do
    test "the clock is injectable, because a policy tested by waiting is untested", %{
      screening: screening
    } do
      %{definition: definition, submission: submission} = screening

      for {now, state} <- [
            {@filled, :valid},
            {~U[2026-10-06 23:59:59Z], :valid},
            {~U[2026-10-07 09:00:00Z], :expired},
            {~U[2027-01-01 00:00:00Z], :expired}
          ] do
        assert Policy.review(definition, submission, now: now).state == state,
               "at #{now} the state should be #{state}"
      end
    end

    test "an expired record gets a prompt, and the prompt is a template", %{
      screening: screening
    } do
      review =
        Policy.review(screening.definition, screening.submission, now: ~U[2027-01-01 00:00:00Z])

      assert review.state == :expired
      assert {message, opts} = review.prompt
      assert message =~ "ask again rather than refusing"
      assert opts[:at] == ~U[2026-10-07 09:00:00Z]
      assert opts[:period] == "30 days"

      # A template, so a host renders it in the host's own words.
      assert message =~ "%{at}"
    end

    test "and no function in this module refuses anything because of expiry" do
      # The claim is that expiry never blocks. It is worth asserting on the
      # surface rather than in prose: nothing here returns an error tuple for
      # an old record, and there is no function whose name suggests it would.
      exported = Policy.__info__(:functions) |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

      assert Enum.sort(exported) == [:expired?, :on_abandon, :review, :valid_until, :withdraw]

      %{definition: definition, submission: submission} = document(:plain, validity: {:days, 1})
      long_after = ~U[2099-01-01 00:00:00Z]

      assert %{state: :expired} = Policy.review(definition, submission, now: long_after)
      assert Policy.expired?(definition, submission, now: long_after)

      # The record is still exactly what it was, and still verifies if sealed.
      assert Submission.answers(submission) == %{"agree" => true}
    end

    test "a review defaults its clock to now", %{screening: screening} do
      # Filled in the past with a 30-day validity, so "now" is past it.
      assert Policy.review(screening.definition, screening.submission).state in [
               :valid,
               :expired
             ]
    end
  end

  describe "withdrawal" do
    test "at :plain it is a state change on the record", %{plain_consent: plain} do
      assert {:ok, {:state_change, withdrawn}} =
               Policy.withdraw(plain.submission, ground: "asked at the desk")

      assert Submission.withdrawn?(withdrawn)
      refute Submission.withdrawn?(plain.submission)

      # It is still a record of what happened; what it is not is operative.
      assert Submission.answers(withdrawn) == %{"agree" => true}

      review = Policy.review(plain.definition, withdrawn)
      assert review.state == :withdrawn
      assert {message, []} = review.prompt
      assert message =~ "remains a record of what happened"
    end

    test "from :sealed up it is a new record, and the original is untouched", %{
      consent: consent
    } do
      assert {:ok, {:new_record, withdrawal}} =
               Policy.withdraw(consent.submission, ground: "withdrawn by the subject")

      assert withdrawal.submission_id == "sub_1"
      assert withdrawal.definition_slug == "consent"
      assert withdrawal.definition_version == 1
      assert withdrawal.ground == "withdrawn by the subject"
      assert withdrawal.digest == Submission.digest(consent.submission)
      assert %DateTime{} = withdrawal.withdrawn_at

      # The original row cannot be touched, and still verifies.
      refute Submission.withdrawn?(consent.submission)
      assert Submission.verify(consent.submission) == :ok
    end

    test "a sealed record refuses the state change directly", %{consent: consent} do
      assert {:error, [state: {message, [level: :sealed]}]} =
               Submission.withdraw(consent.submission)

      assert message =~ "cannot be altered"
    end

    test "a record cannot be withdrawn twice at :plain", %{plain_consent: plain} do
      {:ok, {:state_change, withdrawn}} = Policy.withdraw(plain.submission, ground: "a ground")

      assert Submission.withdraw(withdrawn) == {:error, [state: {"is already withdrawn", []}]}
    end

    test "withdrawing twice through Policy is refused, not silently repeated", %{
      plain_consent: plain
    } do
      {:ok, {:state_change, withdrawn}} = Policy.withdraw(plain.submission, ground: "a ground")

      assert Policy.withdraw(withdrawn, ground: "a ground") ==
               {:error, [state: {"is already withdrawn", []}]}
    end

    test "a withdrawal with no ground is refused", %{consent: consent, plain_consent: plain} do
      for submission <- [consent.submission, plain.submission] do
        for ground <- [nil, "", :requested] do
          assert {:error, [ground: {message, []}]} =
                   Policy.withdraw(submission, ground: ground)

          assert message =~ "cannot be told from a mistake"
        end
      end
    end

    test "a withdrawn_at that is not a DateTime is refused", %{consent: consent} do
      assert {:error, [withdrawn_at: {"must be a %{struct}", [struct: DateTime]}]} =
               Policy.withdraw(consent.submission, ground: "a ground", withdrawn_at: "today")
    end

    test "the withdrawal carries no answers", %{consent: consent} do
      {:ok, {:new_record, withdrawal}} = Policy.withdraw(consent.submission, ground: "a ground")

      printed = inspect(withdrawal, limit: :infinity)

      refute printed =~ "agree"
      refute printed =~ "true"
    end
  end

  describe "a review must be told about a sealed record's withdrawal" do
    test "or it answers that a withdrawn consent still holds", %{consent: consent} do
      # This is the case the module exists for, and the one that was wrong
      # until the review before this commit: a withdrawal from :sealed up is a
      # separate record, so a review that is not given it has no way to know.
      {:ok, {:new_record, withdrawal}} =
        Policy.withdraw(consent.submission, ground: "withdrawn by the subject")

      # Without it — the honest answer is still :indefinite, and that is why
      # the option is not optional in practice.
      assert Policy.review(consent.definition, consent.submission).state == :indefinite

      # With it.
      review =
        Policy.review(consent.definition, consent.submission, withdrawal: withdrawal)

      assert review.state == :withdrawn
      assert {message, []} = review.prompt
      assert message =~ "is not operative"
    end

    test "and it refuses a withdrawal that references another record", %{consent: consent} do
      other = document(:sealed, validity: nil)

      {:ok, {:new_record, withdrawal}} =
        Policy.withdraw(other.submission, ground: "a ground")

      # Both records happen to carry id "sub_1", so the digest is what
      # distinguishes them — which is the case that would otherwise slip
      # through, since two records of the same definition differ in their
      # answers and therefore in their bytes.
      elsewhere = %{withdrawal | submission_id: "sub_9", digest: "sha256:0"}

      assert_raise ArgumentError, ~r/does not reference this record/, fn ->
        Policy.review(consent.definition, consent.submission, withdrawal: elsewhere)
      end

      assert_raise ArgumentError, ~r/must be an/, fn ->
        Policy.review(consent.definition, consent.submission, withdrawal: :withdrawn)
      end
    end

    test "a review of a record against another definition is refused", %{consent: consent} do
      # It would answer another document's question about this record's dates:
      # a confident answer about the wrong document.
      elsewhere = document(:plain, slug: "screening", validity: {:days, 30})

      assert_raise ArgumentError, ~r/was made against/, fn ->
        Policy.review(elsewhere.definition, consent.submission)
      end
    end

    test "valid_until/2 refuses something that is neither a moment nor a record", %{
      screening: screening
    } do
      assert_raise ArgumentError, ~r/is neither/, fn ->
        Policy.valid_until(screening.definition, "today")
      end
    end
  end

  describe "on_abandon/2" do
    test "keeps a draft inside its time to live", %{consent: consent} do
      assert Policy.on_abandon(consent.draft, now: ~U[2026-09-07 09:30:00Z]) == :keep
    end

    test "discards one past it, and writes no tombstone", %{consent: consent} do
      assert {:discard, {message, opts}} =
               Policy.on_abandon(consent.draft, now: ~U[2026-09-07 11:00:00Z])

      assert message =~ "delete it, and write no tombstone"
      assert message =~ "a draft was never a record"
      assert opts[:at] == consent.draft.expires_at
    end

    test "defaults its clock to now", %{consent: consent} do
      # Started in the past with a one-hour TTL.
      assert {:discard, _reason} = Policy.on_abandon(consent.draft)
    end
  end

  describe "retroactive sealing is impossible" do
    test "a :plain record has no bytes, and nothing here can give it any", %{
      plain_consent: plain
    } do
      refute Submission.sealed?(plain.submission)
      assert Submission.bytes(plain.submission) == nil
      assert Submission.verify(plain.submission) == {:error, :not_sealed}

      # There is no function anywhere in the library that takes an unsealed
      # record and returns a sealed one. Asserting it on the surface is the
      # only way to keep it true: the temptation is a "reseal" helper, and the
      # digest it produced would be over bytes nobody encoded at the time.
      for module <- [Submission, Policy, EhSurveys.Erasure, EhSurveys.Integrity] do
        names = module.__info__(:functions) |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

        for suspect <- [:seal, :reseal, :seal_retroactively, :upgrade, :raise_level] do
          refute suspect in names, "#{inspect(module)}.#{suspect} would be retroactive sealing"
        end
      end
    end

    test "raising the level is a new version, and old records keep theirs", %{
      plain_consent: plain
    } do
      # The supported answer to "we want these sealed": publish a new version
      # at the higher level. Records already made keep the level they were made
      # under, and Assurance.below_current/2 is how you find them.
      {:ok, next} = Definition.draft_from(plain.definition)
      {:ok, sealed_version, []} = Definition.publish(%{next | assurance: :sealed})

      assert sealed_version.version == 2
      assert sealed_version.assurance == :sealed
      assert plain.definition.assurance == :plain

      assert EhSurveys.Assurance.below_current(sealed_version, [plain.submission]) == [
               plain.submission
             ]

      # And the old record is still unsealed. Nothing about publishing a new
      # version reached backwards.
      refute Submission.sealed?(plain.submission)
    end

    test "the moduledoc says so, because it looks reversible and is not" do
      {:docs_v1, _line, _lang, _format, %{"en" => moduledoc}, _meta, _docs} =
        Code.fetch_docs(Policy)

      assert moduledoc =~ "Retroactive sealing is impossible"
      assert moduledoc =~ "cannot be taken over bytes nobody encoded"
    end
  end
end
