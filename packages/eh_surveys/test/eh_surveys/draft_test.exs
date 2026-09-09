defmodule EhSurveys.DraftTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.FieldType
  alias EhSurveys.Question

  doctest Draft

  # The public surface, listed so that adding a function is a deliberate act.
  # In particular: nothing here turns a draft into a record. That is `M11`.
  @public_api [
    expired?: 1,
    expired?: 2,
    extend: 2,
    extend: 3,
    new: 1,
    progress: 1,
    put_answer: 3,
    put_ink: 3,
    put_ink: 4,
    put_answer: 4,
    put_outcome: 3,
    put_outcome: 4
  ]

  setup do
    {:ok, definition} =
      EhSurveys.TestDefinition.new(
        slug: "intake",
        kind: :consent,
        assurance: :plain,
        signature_required: :none
      )

    {:ok, published, []} = Definition.publish(definition)

    {:ok, allergies} =
      Question.new(%{
        key: "has_allergies",
        label: "Do you have any allergies?",
        gate: :required,
        type: %FieldType.Boolean{}
      })

    {:ok, details} =
      Question.new(%{
        key: "allergy_details",
        label: "Which ones?",
        hint: "As much detail as you can give.",
        gate: :optional,
        type: %FieldType.Text{}
      })

    {:ok, consent} =
      Question.new(%{
        key: "consent_given",
        label: "Do you consent?",
        gate: :blocking,
        type: %FieldType.Consent{}
      })

    {:ok, terms} =
      Question.new(%{
        key: "terms",
        label: "The terms you are agreeing to",
        gate: :optional,
        type: %FieldType.Statement{}
      })

    questions = [allergies, details, consent, terms]

    {:ok, draft} =
      Draft.new(%{definition: published, questions: questions, ttl: {:hours, 2}})

    %{definition: published, questions: questions, draft: draft}
  end

  describe "a draft is not a submission" do
    test "and no function here turns one into the other" do
      exported =
        Draft.__info__(:functions)
        |> Enum.reject(fn {name, _arity} -> name == :__struct__ end)
        |> Enum.sort()

      assert exported == Enum.sort(@public_api),
             """
             The public surface changed. A draft becomes a record only through
             `complete/2` in M11, where pruning (flow-v1 §6.4.2) and
             canonicalisation happen together. Nothing here may shortcut that.
             """
    end

    test "the conversion exists, and it does not live here" do
      # Until M11 this asserted that no submission struct existed at all, and it
      # failed the moment one did — which is what a boundary assertion is for.
      # The boundary itself has not moved: a draft still does not convert
      # itself, because pruning and canonicalisation have to happen together.
      #
      # `Code.ensure_loaded!/1` because `function_exported?/3` answers about a
      # module that is *loaded*, and this file no longer happens to load it by
      # accident — a test whose result depends on what ran before it is not a
      # test of anything.
      Code.ensure_loaded!(EhSurveys.Submission)
      assert function_exported?(EhSurveys.Submission, :complete, 2)

      refute Enum.any?(@public_api, fn {name, _arity} ->
               name in [:complete, :prune, :seal, :to_submission]
             end)
    end

    test "it is a separate module and a separate struct from the definition", %{draft: draft} do
      assert draft.__struct__ == Draft
      assert draft.definition_slug == "intake"
      assert draft.definition_version == 1
      refute Map.has_key?(draft, :assurance)
    end
  end

  describe "opening one" do
    test "pins the definition's slug and version", %{draft: draft} do
      assert draft.definition_slug == "intake"
      assert draft.definition_version == 1
      assert draft.answers == %{}
      assert draft.outcomes == %{}
      assert draft.started_at == draft.updated_at
    end

    test "refuses an unpublished definition: there is nothing to pin to", %{questions: questions} do
      {:ok, unpublished} =
        EhSurveys.TestDefinition.new(
          slug: "intake",
          kind: :survey,
          assurance: :plain,
          signature_required: :none
        )

      assert Draft.new(%{definition: unpublished, questions: questions, ttl: {:hours, 1}}) ==
               {:error, [definition: {"must be published before it can be filled", []}]}

      assert {:error, [definition: {"must be an %{struct}", [struct: Definition]}]} =
               Draft.new(%{definition: :intake, questions: questions, ttl: {:hours, 1}})
    end

    test "takes questions as a list or as a map, and keys them", %{
      definition: definition,
      questions: questions
    } do
      {:ok, from_list} = Draft.new(%{definition: definition, questions: questions, ttl: {:days, 1}})

      by_key = Map.new(questions, &{&1.key, &1})

      {:ok, from_map} = Draft.new(%{definition: definition, questions: by_key, ttl: {:days, 1}})

      assert from_list.questions == by_key
      assert from_map.questions == by_key
    end

    test "refuses an empty, duplicated or non-question set", %{
      definition: definition,
      questions: [first | _rest] = questions
    } do
      for empty <- [[], %{}, nil, "questions"] do
        assert {:error, [questions: {"must be a non-empty list of questions", []}]} =
                 Draft.new(%{definition: definition, questions: empty, ttl: {:hours, 1}})
      end

      assert {:error, [questions: {"must all be an %{struct}", [struct: Question]}]} =
               Draft.new(%{definition: definition, questions: [:not_a_question], ttl: {:hours, 1}})

      assert {:error, [questions: {"holds %{key} twice", [key: "has_allergies"]}]} =
               Draft.new(%{
                 definition: definition,
                 questions: questions ++ [first],
                 ttl: {:hours, 1}
               })
    end

    test "records opaque host references and interprets none", %{
      definition: definition,
      questions: questions
    } do
      {:ok, draft} =
        Draft.new(%{
          definition: definition,
          questions: questions,
          ttl: {:hours, 1},
          id: "draft_9f3a",
          subject_ref: "u_8f3a",
          operator_ref: "staff_7",
          device_ref: "device_2",
          scope: %{tenant: "one"}
        })

      assert draft.id == "draft_9f3a"
      assert draft.subject_ref == "u_8f3a"
      assert draft.operator_ref == "staff_7"
      assert draft.device_ref == "device_2"
      assert draft.scope == %{tenant: "one"}
    end

    test "refuses a reference that is not an opaque string", %{
      definition: definition,
      questions: questions
    } do
      for ref <- [:subject_ref, :operator_ref, :device_ref] do
        attrs =
          Map.put(%{definition: definition, questions: questions, ttl: {:hours, 1}}, ref, "")

        assert {:error, [{^ref, {"must be an opaque reference, or absent", []}}]} =
                 Draft.new(attrs)
      end

      assert {:error, [scope: {"must be a map, or absent", []}]} =
               Draft.new(%{
                 definition: definition,
                 questions: questions,
                 ttl: {:hours, 1},
                 scope: "tenant"
               })
    end
  end

  describe "the time to live" do
    test "is a field beside the state, not a key inside it", %{draft: draft} do
      assert Map.has_key?(draft, :expires_at)
      assert %DateTime{} = draft.expires_at

      # `answers` and `outcomes` are what `drafts.state` holds. A sweep queries
      # the column; it must never have to decode the document to find the
      # stale rows.
      refute Map.has_key?(draft.answers, "expires_at")
      refute Map.has_key?(draft.outcomes, "expires_at")
    end

    test "is required, with no default", %{definition: definition, questions: questions} do
      assert {:error, [expires_at: {"needs %{options}", [options: ":ttl or :expires_at"]}]} =
               Draft.new(%{definition: definition, questions: questions})
    end

    test "is computed from a ttl, in minutes, hours or days", %{
      definition: definition,
      questions: questions
    } do
      started_at = ~U[2026-09-07 09:00:00Z]

      for {ttl, expected} <- [
            {{:minutes, 30}, ~U[2026-09-07 09:30:00Z]},
            {{:hours, 2}, ~U[2026-09-07 11:00:00Z]},
            {{:days, 1}, ~U[2026-09-08 09:00:00Z]}
          ] do
        {:ok, draft} =
          Draft.new(%{
            definition: definition,
            questions: questions,
            ttl: ttl,
            started_at: started_at
          })

        assert draft.expires_at == expected
      end
    end

    test "refuses a malformed ttl, a past expiry, and both at once", %{
      definition: definition,
      questions: questions
    } do
      base = %{definition: definition, questions: questions, started_at: ~U[2026-09-07 09:00:00Z]}

      for ttl <- [{:hours, 0}, {:fortnights, 1}, {:hours, "2"}, 7200] do
        assert {:error, [ttl: {"must be %{shape}", _opts}]} = Draft.new(Map.put(base, :ttl, ttl))
      end

      assert {:error, [expires_at: {"is not after the draft started", []}]} =
               Draft.new(Map.put(base, :expires_at, ~U[2026-09-07 08:00:00Z]))

      assert {:error, [expires_at: {"is not after the draft started", []}]} =
               Draft.new(Map.put(base, :expires_at, ~U[2026-09-07 09:00:00Z]))

      assert {:error, [expires_at: {"is already set by %{options}", [options: ":ttl"]}]} =
               Draft.new(
                 base
                 |> Map.put(:ttl, {:hours, 1})
                 |> Map.put(:expires_at, ~U[2026-09-09 09:00:00Z])
               )
    end

    test "expired?/2 is inclusive of the expiry moment itself", %{
      definition: definition,
      questions: questions
    } do
      {:ok, draft} =
        Draft.new(%{
          definition: definition,
          questions: questions,
          started_at: ~U[2026-09-07 09:00:00Z],
          expires_at: ~U[2026-09-07 11:00:00Z]
        })

      refute Draft.expired?(draft, ~U[2026-09-07 10:59:59Z])
      assert Draft.expired?(draft, ~U[2026-09-07 11:00:00Z])
      assert Draft.expired?(draft, ~U[2026-09-07 11:00:01Z])
    end

    test "refuses writes to an expired draft, and extend/3 is how a host continues", %{
      draft: draft
    } do
      late = DateTime.add(draft.expires_at, 60, :second)

      assert {:error, [expires_at: {"the draft expired at %{at}", [at: expires_at]}]} =
               Draft.put_answer(draft, "has_allergies", true, now: late)

      assert expires_at == draft.expires_at

      assert {:error, [expires_at: {"the draft expired at %{at}", _}]} =
               Draft.put_outcome(draft, "has_allergies", :skipped, now: late)

      {:ok, extended} = Draft.extend(draft, {:hours, 1}, now: late)

      assert extended.expires_at == DateTime.add(late, 3600, :second)
      assert extended.updated_at == late
      refute Draft.expired?(extended, late)

      assert {:ok, _draft} = Draft.put_answer(extended, "has_allergies", true, now: late)
    end

    test "extend/3 refuses a malformed ttl", %{draft: draft} do
      assert {:error, [ttl: {"must be %{shape}", _opts}]} = Draft.extend(draft, {:hours, -1})
    end

    test "defaults its clock to now", %{draft: draft} do
      refute Draft.expired?(draft)
      assert {:ok, extended} = Draft.extend(draft, {:minutes, 5})
      assert DateTime.diff(extended.expires_at, DateTime.utc_now(), :second) in 290..300
    end
  end

  describe "attributes nobody validated" do
    # Every finding here is the same shape: an attribute fed straight into a
    # DateTime function or copied into the struct, in a function whose contract
    # is {:ok, t} | {:error, [error]}. Uniform validation, or a uniform lie.

    test "a started_at that is not a DateTime is an error, not a crash", %{
      definition: definition,
      questions: questions
    } do
      for started_at <- ["2026-09-07", 0, ~D[2026-09-07]] do
        assert {:error, [started_at: {"must be a %{struct}, or absent", [struct: DateTime]}]} =
                 Draft.new(%{
                   definition: definition,
                   questions: questions,
                   ttl: {:hours, 1},
                   started_at: started_at
                 }),
               "#{inspect(started_at)} was accepted or raised"
      end

      # And with :expires_at instead of :ttl, which reaches DateTime.compare/2.
      assert {:error, [started_at: _error]} =
               Draft.new(%{
                 definition: definition,
                 questions: questions,
                 expires_at: ~U[2027-01-01 00:00:00Z],
                 started_at: "2026-09-07"
               })
    end

    test "an expires_at of the wrong type says so, rather than inventing a conflict", %{
      definition: definition,
      questions: questions
    } do
      # Regression: this fell through to the both-given clause and reported
      # "is already set by :ttl" — a conflict with an option nobody passed.
      assert Draft.new(%{
               definition: definition,
               questions: questions,
               expires_at: "2026-09-08"
             }) == {:error, [expires_at: {"must be a %{struct}", [struct: DateTime]}]}

      assert {:error, [expires_at: {"is already set by %{options}", [options: ":ttl"]}]} =
               Draft.new(%{
                 definition: definition,
                 questions: questions,
                 ttl: {:hours, 1},
                 expires_at: ~U[2027-01-01 00:00:00Z]
               })
    end

    test "a falsy reference is validated, not mistaken for an absent one", %{
      definition: definition,
      questions: questions
    } do
      # Regression: the check was a comprehension truthiness filter, so `false`
      # read as "absent", skipped validation, and was then copied into the
      # struct — where the declared type is String.t() | nil.
      for ref <- [:subject_ref, :operator_ref, :device_ref] do
        attrs =
          Map.put(%{definition: definition, questions: questions, ttl: {:hours, 1}}, ref, false)

        assert {:error, [{^ref, {"must be an opaque reference, or absent", []}}]} =
                 Draft.new(attrs)
      end

      # An explicit nil still means absent, which is what the filter got right.
      assert {:ok, draft} =
               Draft.new(%{
                 definition: definition,
                 questions: questions,
                 ttl: {:hours, 1},
                 subject_ref: nil
               })

      assert draft.subject_ref == nil
    end
  end

  describe "put_answer/4" do
    test "casts and validates through the field-type protocol", %{draft: draft} do
      {:ok, draft} = Draft.put_answer(draft, "has_allergies", "true")

      assert draft.answers == %{"has_allergies" => true}
      assert draft.outcomes == %{"has_allergies" => :answered}

      assert Draft.put_answer(draft, "has_allergies", "yes") ==
               {:error, [{"has_allergies", {"is not true or false", []}}]}
    end

    test "enforces the type's own configuration", %{definition: definition} do
      {:ok, text} = FieldType.Text.from_config(%{"max_length" => 4})

      {:ok, question} =
        Question.new(%{key: "code", label: "Code", gate: :optional, type: text})

      {:ok, draft} =
        Draft.new(%{definition: definition, questions: [question], ttl: {:hours, 1}})

      assert {:ok, _draft} = Draft.put_answer(draft, "code", "abcd")

      assert Draft.put_answer(draft, "code", "abcde") ==
               {:error, [{"code", {"is longer than %{max} characters", [max: 4]}}]}
    end

    test "refuses a key the draft does not carry, naming the version", %{draft: draft} do
      assert {:error, [{"weight", {"is not a question in %{slug} v%{version}", opts}}]} =
               Draft.put_answer(draft, "weight", 70)

      assert opts == [slug: "intake", version: 1]
    end

    test "refuses a type that solicits no answer", %{draft: draft} do
      assert Draft.put_answer(draft, "terms", "read it") ==
               {:error, [{"terms", {"%{type} solicits no answer", [type: "statement"]}}]}
    end

    test "moves updated_at, and leaves started_at alone", %{draft: draft} do
      at = DateTime.add(draft.started_at, 30, :second)

      {:ok, answered} = Draft.put_answer(draft, "has_allergies", true, now: at)

      assert answered.updated_at == at
      assert answered.started_at == draft.started_at
    end

    test "the error field is the question key, not an atom made from data", %{draft: draft} do
      assert {:error, [{key, {_message, _opts}}]} = Draft.put_answer(draft, "has_allergies", 1)

      assert key == "has_allergies"
      assert is_binary(key)
    end
  end

  describe "answers on an abandoned branch" do
    test "survive a change to the gating answer, and are there when it changes back", %{
      draft: draft
    } do
      {:ok, draft} = Draft.put_answer(draft, "has_allergies", true)
      {:ok, draft} = Draft.put_answer(draft, "allergy_details", "penicillin")

      assert draft.answers["allergy_details"] == "penicillin"

      # The branch is abandoned: a traversal would no longer present the detail
      # question at all.
      {:ok, draft} = Draft.put_answer(draft, "has_allergies", false)

      assert draft.answers["allergy_details"] == "penicillin",
             "the respondent changed one answer; they did not withdraw the other"

      # And back again. This is the sequence flow-v1 §6.4.1 exists for.
      {:ok, draft} = Draft.put_answer(draft, "has_allergies", true)

      assert draft.answers == %{
               "has_allergies" => true,
               "allergy_details" => "penicillin"
             }
    end

    test "are the draft's business, and pruning them is completion's", %{draft: draft} do
      {:ok, draft} = Draft.put_answer(draft, "has_allergies", false)
      {:ok, draft} = Draft.put_answer(draft, "allergy_details", "penicillin")

      # Nothing in this module prunes: there is no function that could, which is
      # the point. §6.4.2 prunes at completion, in M11.
      assert map_size(draft.answers) == 2
      refute function_exported?(Draft, :prune, 1)
      refute function_exported?(Draft, :complete, 1)
      refute function_exported?(Draft, :complete, 2)
    end
  end

  describe "put_outcome/4" do
    test "records that a question was shown and passed over, or declined", %{draft: draft} do
      {:ok, skipped} = Draft.put_outcome(draft, "has_allergies", :skipped)
      assert skipped.outcomes == %{"has_allergies" => :skipped}
      assert skipped.answers == %{}

      {:ok, refused} = Draft.put_outcome(draft, "has_allergies", :refused)
      assert refused.outcomes == %{"has_allergies" => :refused}
    end

    test "clears a value already held, because §6.4.3 forbids one beside it", %{draft: draft} do
      {:ok, draft} = Draft.put_answer(draft, "has_allergies", true)
      assert draft.answers == %{"has_allergies" => true}

      {:ok, draft} = Draft.put_outcome(draft, "has_allergies", :refused)

      assert draft.answers == %{}
      assert draft.outcomes == %{"has_allergies" => :refused}
    end

    test "will not record :answered, because an answer comes with a value", %{draft: draft} do
      assert {:error, [{"has_allergies", {message, [function: "put_answer/4"]}}]} =
               Draft.put_outcome(draft, "has_allergies", :answered)

      assert message =~ "comes with a value"
    end

    test "a blocking question cannot be skipped or refused, per flow-v1 §6.2.3", %{draft: draft} do
      for outcome <- [:skipped, :refused] do
        assert {:error, [{"consent_given", {"is %{gate} and cannot be %{outcome}", opts}}]} =
                 Draft.put_outcome(draft, "consent_given", outcome)

        assert opts == [gate: :blocking, outcome: outcome]
      end

      # It can still be answered — that is the only way past it.
      assert {:ok, draft} = Draft.put_answer(draft, "consent_given", true)
      assert draft.outcomes == %{"consent_given" => :answered}
    end

    test "a required question records a refusal rather than losing it", %{draft: draft} do
      assert {:ok, draft} = Draft.put_outcome(draft, "has_allergies", :refused)
      assert draft.outcomes["has_allergies"] == :refused
    end

    test ":presented belongs to a statement, and a statement carries nothing else", %{
      draft: draft
    } do
      assert {:ok, presented} = Draft.put_outcome(draft, "terms", :presented)
      assert presented.outcomes == %{"terms" => :presented}

      for outcome <- [:skipped, :refused] do
        assert {:error, [{"terms", {"a %{type} carries only %{outcome}", opts}}]} =
                 Draft.put_outcome(draft, "terms", outcome)

        assert opts == [type: "statement", outcome: :presented]
      end

      assert {:error, [{"allergy_details", {"only a %{type} is recorded as presented", opts}}]} =
               Draft.put_outcome(draft, "allergy_details", :presented)

      assert opts == [type: "statement"]
    end

    test "refuses an outcome outside the four", %{draft: draft} do
      assert {:error, [{"has_allergies", {"must be one of %{outcomes}", [outcomes: outcomes]}}]} =
               Draft.put_outcome(draft, "has_allergies", :abandoned)

      assert outcomes == EhSurveys.Outcome.outcomes()
    end

    test "refuses a key the draft does not carry", %{draft: draft} do
      assert {:error, [{"weight", {"is not a question in %{slug} v%{version}", _opts}}]} =
               Draft.put_outcome(draft, "weight", :skipped)
    end

    test "moves updated_at", %{draft: draft} do
      at = DateTime.add(draft.started_at, 45, :second)
      {:ok, draft} = Draft.put_outcome(draft, "has_allergies", :skipped, now: at)
      assert draft.updated_at == at
    end

    test "defaults its clock to now", %{draft: draft} do
      {:ok, draft} = Draft.put_outcome(draft, "has_allergies", :skipped)
      assert DateTime.diff(DateTime.utc_now(), draft.updated_at, :second) <= 5
    end
  end

  describe "progress/1" do
    test "counts what is recorded against every question the draft carries", %{draft: draft} do
      assert Draft.progress(draft) == %{
               questions: 4,
               recorded: 0,
               answered: 0,
               fraction: 0.0
             }

      {:ok, draft} = Draft.put_answer(draft, "has_allergies", true)
      {:ok, draft} = Draft.put_outcome(draft, "terms", :presented)

      assert Draft.progress(draft) == %{
               questions: 4,
               recorded: 2,
               answered: 1,
               fraction: 0.5
             }
    end

    test "is an estimate, and the estimate is documented as one" do
      {:docs_v1, _line, _lang, _format, _moduledoc, _meta, docs} = Code.fetch_docs(Draft)

      {_kind, _anno, _sig, %{"en" => doc}, _meta} =
        Enum.find(docs, fn
          {{:function, :progress, 1}, _anno, _sig, _doc, _meta} -> true
          _other -> false
        end)

      assert doc =~ "estimate"
      assert doc =~ "no fixed length"
    end

    test "is zero, not an ArithmeticError, when there are no questions" do
      # `new/1` refuses an empty question set, but the struct is public and a
      # store rebuilding a draft from a row holds one before its questions are
      # loaded. `recorded / questions` used to raise.
      draft =
        struct!(Draft,
          definition_slug: "intake",
          definition_version: 1,
          questions: %{},
          expires_at: ~U[2027-01-01 00:00:00Z]
        )

      assert Draft.progress(draft) == %{
               questions: 0,
               recorded: 0,
               answered: 0,
               fraction: 0.0
             }
    end

    test "an answer that becomes a refusal stays counted as recorded", %{draft: draft} do
      {:ok, draft} = Draft.put_answer(draft, "has_allergies", true)
      {:ok, draft} = Draft.put_outcome(draft, "has_allergies", :refused)

      assert Draft.progress(draft) == %{
               questions: 4,
               recorded: 1,
               answered: 0,
               fraction: 0.25
             }
    end
  end

  describe "inspect" do
    test "redacts the answers, because the likeliest leak is an error tracker", %{draft: draft} do
      {:ok, draft} = Draft.put_answer(draft, "allergy_details", "penicillin, severe")

      printed = inspect(draft)

      refute printed =~ "penicillin"
      assert printed =~ "1 redacted"
      assert printed =~ "intake v1"
    end

    test "survives being printed inside another structure", %{draft: draft} do
      {:ok, draft} = Draft.put_answer(draft, "allergy_details", "penicillin")

      printed = inspect(%{drafts: [draft]}, pretty: true)

      refute printed =~ "penicillin"
      assert printed =~ "EhSurveys.Draft"
    end
  end

  describe "signature geometry" do
    setup %{draft: draft} do
      {:ok, question} =
        Question.new(%{
          key: "sign",
          label: "Sign here",
          gate: :optional,
          type: %FieldType.Signature{}
        })

      %{draft: %{draft | questions: Map.put(draft.questions, "sign", question)}, sign: question}
    end

    test "records the outcome beside the capture, because §6.6.4 makes them one fact",
         %{draft: draft} do
      {:ok, ink} = EhSurveys.Ink.new(%{strokes: [[[0.0, 0.0], [1.0, 1.0]]], w: 400, h: 200})

      assert {:ok, signed} = Draft.put_ink(draft, "sign", ink)
      assert signed.ink == %{"sign" => EhSurveys.Ink.to_payload(ink)}
      assert signed.outcomes["sign"] == :answered
    end

    test "takes the payload shape as well as the struct", %{draft: draft} do
      payload = %{"h" => 200, "strokes" => [[[0.0, 0.5]]], "w" => 400}

      assert {:ok, signed} = Draft.put_ink(draft, "sign", payload)
      assert signed.ink == %{"sign" => payload}
    end

    test "refuses geometry that is neither", %{draft: draft} do
      assert {:error, [{"sign", {message, opts}}]} = Draft.put_ink(draft, "sign", "a scribble")
      assert message =~ "must be an"
      assert opts[:struct] == EhSurveys.Ink

      assert {:error, [{"sign", {message, _opts}}]} = Draft.put_ink(draft, "sign", %{"w" => 400})
      assert message =~ "is not the"
    end

    test "refuses coordinates outside the range §6.7.1 sets", %{draft: draft} do
      bad = %{"h" => 200, "strokes" => [[[0.0, 1.5]]], "w" => 400}

      assert {:error, [{"sign", {message, opts}}]} = Draft.put_ink(draft, "sign", bad)
      assert message =~ "coordinate outside"
      assert opts[:range] == "0..1"
    end

    test "refuses a question that is not a signature", %{draft: draft} do
      {:ok, ink} = EhSurveys.Ink.new(%{strokes: [[[0.0, 0.0]]], w: 1, h: 1})

      assert {:error, [{"has_allergies", {message, opts}}]} =
               Draft.put_ink(draft, "has_allergies", ink)

      assert message =~ "only a"
      assert opts[:signature] == "signature"
    end

    test "refuses an expired draft and a question that is not there", %{draft: draft} do
      {:ok, ink} = EhSurveys.Ink.new(%{strokes: [[[0.0, 0.0]]], w: 1, h: 1})

      assert {:error, [{"invented", _reason}]} = Draft.put_ink(draft, "invented", ink)

      assert {:error, [expires_at: _reason]} =
               Draft.put_ink(draft, "sign", ink, now: DateTime.add(draft.expires_at, 1, :second))
    end

    test "a non-answer outcome clears it", %{draft: draft} do
      {:ok, ink} = EhSurveys.Ink.new(%{strokes: [[[0.0, 0.0]]], w: 1, h: 1})
      {:ok, signed} = Draft.put_ink(draft, "sign", ink)

      assert {:ok, declined} = Draft.put_outcome(signed, "sign", :refused)
      assert declined.ink == %{}
      assert declined.outcomes["sign"] == :refused
    end

    test "is redacted by Inspect, like every other answer", %{draft: draft} do
      {:ok, ink} = EhSurveys.Ink.new(%{strokes: [[[0.0, 0.0]]], w: 1, h: 1})
      {:ok, signed} = Draft.put_ink(draft, "sign", ink)

      printed = inspect(signed)

      assert printed =~ "ink: \"1 redacted\""
      refute printed =~ "strokes"
    end
  end
end
