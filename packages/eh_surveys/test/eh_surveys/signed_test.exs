defmodule EhSurveys.SignedTest do
  @moduledoc """
  The `:signed` tier and the category gate.

  Three requirements and two checkpoints. What the **form** must be able to
  honour is checked at publication, because that is the last moment the author
  can fix it; what the **fill** must carry is checked at completion. The last
  describe is the proof that requiring them moved no bytes.
  """

  use ExUnit.Case, async: true

  alias EhSurveys.Config
  alias EhSurveys.Definition
  alias EhSurveys.FieldType
  alias EhSurveys.Grant
  alias EhSurveys.Question
  alias EhSurveys.Runner
  alias EhSurveys.Submission

  # A client that satisfies the behaviour and is never called: `publish/2`
  # checks that the configured module *is* a client (`EhSurveys.Config.usable?/2`),
  # so an empty module no longer passes the gate — which is the point of it.
  defmodule FakeTimestampClient do
    @moduledoc false
    @behaviour EhSurveys.Timestamp.Client

    @impl EhSurveys.Timestamp.Client
    def request(_der, _opts), do: {:error, :not_this_test}
  end

  describe "publish/2 and what the level promises" do
    # `:qualified` is not in the list, and its absence is the point: `M45` made
    # publication refuse it before any question of the form is reached, because
    # the level promises a seal this library does not produce. What that level
    # does now is `EhSurveys.DefinitionTest`'s, beside the rest of the ladder.
    test "refuses a level that promises a signature over a form that declares none" do
      for level <- [:signed, :timestamped] do
        draft = draft!(assurance: level, questions: [consent("agree")])

        assert {:error, errors} = Definition.publish(draft, config: configured())

        assert {"%{level} promises a captured signature and this definition declares " <>
                  "no %{type} question", opts} = errors[:assurance]

        assert opts == [level: level, type: "signature"]
      end
    end

    test "refuses a signature question a route may pass unanswered, naming the gates" do
      for gate <- [:optional, :required] do
        draft = draft!(assurance: :signed, questions: [signature("sign", gate)])

        assert {:error, errors} = Definition.publish(draft)
        assert {message, opts} = errors[:assurance]
        assert message =~ "a route may pass any of them unanswered"
        assert opts == [level: :signed, type: "signature", gates: [gate], gate: :blocking]
      end
    end

    test "one blocking signature is enough, beside a passable one" do
      # A witness signature a route may legitimately pass over is a real form.
      # What `:signed` needs is that the promise rests on a node the respondent
      # cannot walk past, not that every signature is compulsory.
      draft =
        draft!(
          assurance: :signed,
          questions: [signature("sign", :blocking), signature("witness", :optional)]
        )

      assert {:ok, published, []} = Definition.publish(draft)
      assert published.assurance == :signed
    end

    test "says nothing about a form below :signed, whatever its signatures are" do
      for level <- [:plain, :sealed] do
        draft = draft!(assurance: level, questions: [signature("sign", :optional)])

        assert {:ok, published, _warnings} = Definition.publish(draft)
        assert published.assurance == level
      end
    end

    test "the level rule and the legal gate are two questions, and both are answered" do
      # `:wet_ink` is refused at every level and the level rule is refused by
      # this form; a definition failing both is told both, keyed separately.
      draft =
        draft!(
          assurance: :signed,
          signature_required: :wet_ink,
          questions: [consent("agree")]
        )

      assert {:error, errors} = Definition.publish(draft)
      assert {_message, [rule: :wet_ink]} = errors[:signature_required]
      assert {_other, [level: :signed, type: "signature"]} = errors[:assurance]
    end

    test "the error carries interpolation values rather than a formatted sentence" do
      draft = draft!(assurance: :signed, questions: [signature("sign", :optional)])

      assert {:error, [assurance: {message, opts}]} = Definition.publish(draft)

      formatted =
        Enum.reduce(opts, message, fn {key, value}, acc ->
          rendered = if is_list(value), do: inspect(value), else: to_string(value)
          String.replace(acc, "%{#{key}}", rendered)
        end)

      assert formatted ==
               "signed promises a captured signature, and the signature questions here " <>
                 "have only the gates [:optional]; a route may pass any of them " <>
                 "unanswered, so at least one needs blocking"
    end
  end

  describe "publish/2 and the case nobody declared" do
    test "a first publication warns when a :plain form asks somebody to consent" do
      draft = draft!(assurance: :plain, questions: [consent("agree"), text("notes")])

      assert {:ok, published, [assurance: {message, opts}]} = Definition.publish(draft)

      # It warns; it never refuses.
      assert published.status == :published
      assert message =~ "proves nothing about it"
      assert message =~ "can be changed and erased"
      assert opts == [level: :plain, keys: ["agree"], seals: :sealed]
    end

    test "a signature question is the same signal, and the keys name every one" do
      draft =
        draft!(assurance: :plain, questions: [consent("agree"), signature("sign", :optional)])

      assert {:ok, _published, [assurance: {_message, opts}]} = Definition.publish(draft)
      assert opts[:keys] == ["agree", "sign"]
    end

    test "it says nothing from :sealed up, because :sealed proves the content is unchanged" do
      sealed = draft!(assurance: :sealed, questions: [consent("agree")])
      assert {:ok, _published, []} = Definition.publish(sealed)

      signed =
        draft!(assurance: :signed, questions: [consent("agree"), signature("sign", :blocking)])

      assert {:ok, _published, []} = Definition.publish(signed)
    end

    test "it reads the questions, never kind" do
      # A host's classification is a string this library does not interpret, so
      # a form named `:consent` that asks for none is silent, and one named
      # `:survey` that asks for one is not.
      quiet = draft!(assurance: :plain, kind: :consent, questions: [text("mood")])
      assert {:ok, _published, []} = Definition.publish(quiet)

      loud = draft!(assurance: :plain, kind: :survey, questions: [consent("agree")])
      assert {:ok, _published, [assurance: _]} = Definition.publish(loud)
    end

    test "a declared statutory retention does not silence it, and is not called erasable" do
      # Retention decides whether the record is kept; the level decides whether
      # it means anything. So the warning still fires — but it stops claiming
      # the record can be erased, because `EhSurveys.Erasure` refuses one a
      # statutory retention still covers, and refuses it with a date.
      draft =
        draft!(assurance: :plain, retention: {:statutory, 7}, questions: [consent("agree")])

      assert {:ok, _published, [assurance: {message, opts}]} = Definition.publish(draft)
      assert message =~ "proves nothing about it"
      assert message =~ "cannot be raised to"
      refute message =~ "erased"
      assert opts == [level: :plain, keys: ["agree"], seals: :sealed]
    end

    test "it composes with the lowering warning rather than replacing it" do
      {:ok, previous, []} =
        Definition.publish(draft!(assurance: :sealed, questions: [consent("agree")]))

      next = draft!(assurance: :plain, version: 2, questions: [consent("agree")])

      assert {:ok, _published, warnings} = Definition.publish(next, previous: previous)

      messages = for {:assurance, {message, _opts}} <- warnings, do: message
      assert length(messages) == 2
      assert Enum.any?(messages, &(&1 =~ "is lower than version"))
      assert Enum.any?(messages, &(&1 =~ "proves nothing about it"))
    end
  end

  describe "complete/2 at :signed" do
    test "the record must name the capacity somebody acted in" do
      state = fill(published_signed())

      assert {:error, errors} = Runner.complete(state, id: "record-1")
      assert {message, [level: :signed]} = errors[:signer_role]
      assert message =~ "is required from"

      assert {:ok, record} = Runner.complete(state, id: "record-1", signer_role: "patient")
      assert Submission.sealed?(record)
    end

    test "a value given wrongly is not a value forgotten" do
      state = fill(published_signed())

      assert {:error, errors} = Runner.complete(state, id: "record-1", signer_role: "")

      assert {"must be text: %{level} records the capacity somebody acted in", [level: :signed]} =
               errors[:signer_role]
    end

    test "below :signed it stays optional, and a value given is still checked" do
      state = fill(published_at(:sealed))

      assert {:ok, _record} = Runner.complete(state, id: "record-1")
      assert {:error, errors} = Runner.complete(state, id: "record-1", signer_role: "")
      assert {"must be text, or absent", []} = errors[:signer_role]
    end

    test "a declination completes, and it is the record a dispute turns on" do
      # The blocking consent routes `false` straight to a terminal, so the
      # signature is never reached. A rule demanding ink of every `:signed`
      # record would refuse exactly this fill.
      {:ok, grant} = Grant.new(identity_method: "kiosk_operator", subject_ref: "u_1")

      {:ok, _descriptor, state} =
        Runner.start(published_signed(), grant, channel: "kiosk", ttl: {:hours, 1})

      {:ok, _descriptor, state} = Runner.answer(state, "agree", false)

      assert {:ok, record} = Runner.complete(state, id: "record-1", signer_role: "guardian")
      assert Submission.sealed?(record)

      payload = decode(record)
      assert payload["ink"] == %{}
      assert payload["signer_role"] == "guardian"
      assert payload["answers"] == %{"agree" => false}
    end
  end

  describe "the record did not change meaning" do
    test "raising to :signed adds a requirement, not a payload member" do
      # Two definitions identical but for their level — same slug and version,
      # so the same `template` — filled identically. If M21 had added anything
      # to the record, the two payloads would differ in more than `assurance`.
      sealed = decode(signed_fill(:sealed))
      signed = decode(signed_fill(:signed))

      assert Map.keys(sealed) == Map.keys(signed)
      assert Map.delete(sealed, "assurance") == Map.delete(signed, "assurance")
      assert {sealed["assurance"], signed["assurance"]} == {"sealed", "signed"}
    end

    test "signer_role was already in a :sealed record's bytes" do
      # Which is what makes requiring it at `:signed` a validation: the member
      # is `canon-v1` §6.1's and has been carried since M11.
      assert decode(signed_fill(:sealed))["signer_role"] == "patient"
    end
  end

  # --- helpers ---------------------------------------------------------------

  defp configured do
    Config.resolve(timestamp_client: FakeTimestampClient, qualified_signer: __MODULE__)
  end

  defp consent(key), do: question(key, :blocking, %FieldType.Consent{})
  defp text(key), do: question(key, :optional, %FieldType.Text{})
  defp signature(key, gate), do: question(key, gate, %FieldType.Signature{})

  defp question(key, gate, type) do
    %Question{key: key, label: "Question #{key}", gate: gate, type: type}
  end

  # A linear chain over the questions given, ending in one terminal.
  defp draft!(opts) do
    questions = Keyword.fetch!(opts, :questions)
    keys = Enum.map(questions, & &1.key)

    edges =
      keys
      |> Enum.zip(tl(keys) ++ [nil])
      |> Map.new(fn
        {key, nil} -> {key, [%{target: {:terminal, "done"}}]}
        {key, next} -> {key, [%{target: {:node, next}}]}
      end)

    {:ok, draft} =
      Definition.new(
        slug: Keyword.get(opts, :slug, "intake"),
        version: Keyword.get(opts, :version, 1),
        kind: Keyword.get(opts, :kind, :consent),
        assurance: Keyword.fetch!(opts, :assurance),
        signature_required: Keyword.get(opts, :signature_required, :none),
        retention: Keyword.get(opts, :retention),
        questions: questions,
        entry: hd(keys),
        edges: edges
      )

    draft
  end

  # One form, published at whichever level the test is about: a blocking
  # consent that routes a declination past the signature, then the signature.
  defp published_at(level) do
    questions = [consent("agree"), signature("sign", :blocking)]

    draft =
      %{
        draft!(assurance: level, questions: questions)
        | edges: %{
            "agree" => [
              %{guard: ["eq", "agree", false], target: {:terminal, "declined"}},
              %{target: {:node, "sign"}}
            ],
            "sign" => [%{target: {:terminal, "done"}}]
          }
      }

    {:ok, published, _warnings} = Definition.publish(draft)
    published
  end

  defp published_signed, do: published_at(:signed)

  defp fill(definition) do
    {:ok, grant} = Grant.new(identity_method: "kiosk_operator", subject_ref: "u_1")

    {:ok, _descriptor, state} =
      Runner.start(definition, grant,
        channel: "kiosk",
        ttl: {:hours, 1},
        started_at: ~U[2026-09-07 08:00:00.000000Z]
      )

    {:ok, _descriptor, state} = Runner.answer(state, "agree", true, now: ~U[2026-09-07 08:05:00Z])
    {:ok, _descriptor, state} = Runner.sign(state, "sign", ink(), now: ~U[2026-09-07 08:06:00Z])

    state
  end

  defp signed_fill(level) do
    {:ok, record} =
      level
      |> published_at()
      |> fill()
      |> Runner.complete(
        id: "record-1",
        signer_role: "patient",
        submitted_at: ~U[2026-09-07 08:30:00.123456Z],
        received_at: ~U[2026-09-07 08:30:01.000000Z]
      )

    record
  end

  defp ink do
    %{"strokes" => [[[0.0, 0.0], [1.0, 1.0]]], "w" => 300, "h" => 100}
  end

  defp decode(record) do
    record |> Submission.bytes() |> Jason.decode!()
  end
end
