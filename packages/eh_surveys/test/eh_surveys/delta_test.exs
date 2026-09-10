defmodule EhSurveys.DeltaTest do
  @moduledoc """
  Delta-fill: what a returning respondent may reuse, and what the record would
  be lying about if they did.

  The two gates are independent and the suite keeps them apart. The first
  describe moves the `canon-v1` §6.5 members and the answer stays valid; the
  second leaves those five alone and moves the field type's `config`, which is
  in no payload. The last two describes are the ones a regression would fail:
  a delta-seeded fill produces byte-identical bytes to one filled from scratch,
  and the route is still the graph's.
  """

  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Delta
  alias EhSurveys.FieldType
  alias EhSurveys.Grant
  alias EhSurveys.Question
  alias EhSurveys.Runner
  alias EhSurveys.Submission

  doctest Delta
  doctest Delta.Decision

  describe "the first gate: may the record say this was answered" do
    test "an unchanged question with a still-valid answer is carried" do
      {previous, definition} = filled_then(&published/1)

      {:ok, delta} = Delta.between(previous, definition)

      assert {delta.slug, delta.from_version, delta.to_version} == {"intake", 1, 1}
      assert Delta.decision(delta, "name").outcome == :carried
      assert Delta.decision(delta, "name").value == "Ada Lovelace"
      assert Delta.decision(delta, "name").was == :answered
      assert Delta.decision(delta, "name").previous == nil
    end

    test "a delta onto the same version carries everything that was answered" do
      {previous, definition} = filled_then(&published/1)

      {:ok, delta} = Delta.between(previous, definition)

      assert delta.from_version == delta.to_version
      assert Delta.answers(delta) == Submission.answers(previous)
    end

    test "answers/1 holds a value for every carried key and for no other" do
      {previous, definition} = filled_then(&relabelled/1)

      {:ok, delta} = Delta.between(previous, definition)
      answers = Delta.answers(delta)

      assert {delta.from_version, delta.to_version} == {1, 2}

      assert Map.keys(answers) |> Enum.sort() == Enum.sort(Delta.keys(delta, :carried))

      for decision <- delta.decisions, decision.outcome != :carried do
        refute Map.has_key?(answers, decision.key),
               "#{decision.key} is #{decision.outcome} and is in the seed"
      end

      for decision <- delta.decisions, decision.outcome == :carried do
        assert answers[decision.key] == decision.value
      end
    end

    test "each of the five §6.5 members changing makes the question :changed" do
      # `canon-v1` §6.5 is exhaustive about what a record holds for a question,
      # so each member is a way the record would misstate what was seen. The
      # gate and the option label are the two a naive comparison misses: one
      # moves no words at all, and the other leaves the stored `value` still
      # resolving.
      moves = [
        label: &%{&1 | label: "What is your name?"},
        hint: &%{&1 | hint: "As it appears on your card."},
        gate: &%{&1 | gate: :blocking},
        type: &%{&1 | type: %FieldType.LongText{}}
      ]

      for {member, move} <- moves do
        {previous, definition} =
          filled_then(fn base -> published_next(alter(base, "name", move)) end)

        {:ok, delta} = Delta.between(previous, definition)
        decision = Delta.decision(delta, "name")

        assert decision.outcome == :changed, "moving #{member} did not change the question"
        assert decision.previous == "Ada Lovelace"
        assert decision.value == nil
        refute Map.has_key?(Delta.answers(delta), "name")
      end
    end

    test "an option whose label moved is a changed question, at an unchanged value" do
      # The stored answer still resolves — `"red"` is still an option — and the
      # respondent chose it under different words. §6.5.2 is why that matters:
      # option text can be load-bearing in a dispute.
      recoloured = fn base ->
        published_next(alter(base, "colour", fn question -> select(question, "Crimson") end))
      end

      {previous, definition} = filled_then(recoloured)

      {:ok, delta} = Delta.between(previous, definition)

      assert Delta.decision(delta, "colour").outcome == :changed
      assert Delta.decision(delta, "colour").previous == "red"
    end

    test "the comparison uses the projection the record was written with" do
      # One §6.5 projection, or the delta's notion of *unchanged* and the
      # record's notion of *what the respondent saw* become two readings of one
      # clause. This asserts they are the same map for the same question, in
      # all three places that hold one: the record a fill wrote, the projection
      # a delta compares by, and the one a store rebuilds to check its rows
      # against (`EhSurveys.Submission.load/1`). A copy that drifted would make
      # every one of those answers wrong while every test still passed, because
      # they would have to be wrong together to be noticed.
      {previous, definition} = filled_then(&published/1)
      question = Enum.find(definition.questions, &(&1.key == "name"))

      assert Submission.questions(previous)["name"] == Question.snapshot(question)

      assert EhSurveys.Store.Submission.snapshot(definition, Submission.path(previous)) ==
               Submission.questions(previous)
    end
  end

  describe "the second gate: is the answer still acceptable" do
    test "a tightened min_length leaves the snapshot alone and refuses the answer" do
      {previous, definition} =
        filled_then(fn base -> published_next(retyped(base, "name", 20, nil)) end)

      {:ok, delta} = Delta.between(previous, definition)
      decision = Delta.decision(delta, "name")

      assert decision.outcome == :unacceptable
      assert decision.previous == "Ada Lovelace"
      assert decision.value == nil

      # The five members did not move; only the configuration did, and
      # configuration is in no payload.
      question = Enum.find(definition.questions, &(&1.key == "name"))
      assert Submission.questions(previous)["name"] == Question.snapshot(question)
    end

    test "a lowered max on a number does the same" do
      {previous, definition} = filled_then(fn base -> published_next(bounded(base, 30)) end)

      assert Delta.decision(Delta.between(previous, definition) |> ok(), "age").outcome ==
               :unacceptable
    end

    test "a lowered max_selected does the same" do
      {previous, definition} = filled_then(fn base -> published_next(narrowed(base, 1)) end)

      assert Delta.decision(Delta.between(previous, definition) |> ok(), "symptoms").outcome ==
               :unacceptable
    end

    test "the gates are ordered, so a reworded question is :changed whatever its rules say" do
      # Both gates would close. The record's truthfulness is the question that
      # was asked first, so the author is told the wording moved rather than
      # being sent to look at a validation rule they did not touch.
      both = fn base ->
        base
        |> alter("name", &%{&1 | label: "What is your name?"})
        |> retyped("name", 20, nil)
        |> published_next()
      end

      {previous, definition} = filled_then(both)

      assert Delta.decision(Delta.between(previous, definition) |> ok(), "name").outcome ==
               :changed
    end
  end

  describe ":unanswered and :gone" do
    test "a key this version adds has no previous answer and was never on the path" do
      {previous, definition} = filled_then(fn base -> published_next(with_extra(base)) end)

      decision = Delta.decision(Delta.between(previous, definition) |> ok(), "extra")

      assert decision.outcome == :unanswered
      assert decision.was == nil
      assert decision.value == nil
      assert decision.previous == nil
    end

    test "a skipped and a refused node carry no value, and say what they were" do
      {previous, definition} = filled_then(&published/1)

      delta = Delta.between(previous, definition) |> ok()

      assert Delta.decision(delta, "notes").outcome == :unanswered
      assert Delta.decision(delta, "notes").was == :skipped
      assert Delta.decision(delta, "notes").value == nil

      assert Delta.decision(delta, "extras").outcome == :unanswered
      assert Delta.decision(delta, "extras").was == :refused
      assert Delta.decision(delta, "extras").value == nil
    end

    test "a statement and a signature are :unanswered on every delta" do
      {previous, definition} = filled_then(&published/1)

      delta = Delta.between(previous, definition) |> ok()

      assert Delta.decision(delta, "terms").outcome == :unanswered
      assert Delta.decision(delta, "terms").was == :presented
      assert Delta.decision(delta, "sign").outcome == :unanswered
      assert Delta.decision(delta, "sign").was == :answered
      assert Delta.decision(delta, "sign").value == nil

      # No geometry travels, at any level, ever.
      refute Map.has_key?(Delta.answers(delta), "sign")
      refute Enum.any?(delta.decisions, &(&1.previous == Submission.ink(previous)["sign"]))
    end

    test "a key this version drops is :gone, and says what is being dropped" do
      {previous, definition} = filled_then(fn base -> published_next(without(base, "age")) end)

      delta = Delta.between(previous, definition) |> ok()
      decision = Delta.decision(delta, "age")

      assert decision.outcome == :gone
      assert decision.previous == 37
      assert decision.was == :answered
      refute Map.has_key?(Delta.answers(delta), "age")
    end

    test "reports one decision per declared key, in author order, with :gone after" do
      {previous, definition} = filled_then(fn base -> published_next(without(base, "age")) end)

      delta = Delta.between(previous, definition) |> ok()
      declared = Enum.map(definition.questions, & &1.key)

      assert Enum.map(delta.decisions, & &1.key) == declared ++ ["age"]
      assert length(delta.decisions) == length(declared) + 1

      for decision <- delta.decisions do
        assert decision.outcome in Delta.Decision.outcomes()
      end
    end
  end

  describe "what it refuses" do
    test "a definition nobody published" do
      {previous, _definition} = filled_then(&published/1)

      assert Delta.between(previous, base()) ==
               {:error, [definition: {"must be published before a delta is taken against it", []}]}
    end

    test "a record of another document" do
      {previous, _definition} = filled_then(&published/1)
      other = published(%{base() | slug: "other"})

      assert {:error, [previous: {message, opts}]} = Delta.between(previous, other)
      assert message =~ "is a record of"
      assert opts == [slug: "intake", other: "other"]
    end
  end

  describe "a delta-seeded fill is not a second way to make a record" do
    test "the bytes are identical to a fill made from scratch" do
      # This is the assertion the milestone rests on. A seeded draft is a draft
      # holding answers, so the record it completes into has to be the record
      # the same answers would have produced with nobody's help.
      {previous, definition} = filled_then(&published/1)
      {:ok, delta} = Delta.between(previous, definition)

      seeded = complete(definition, answers: Delta.answers(delta), id: "record-2")
      scratch = complete(definition, id: "record-3")

      assert Submission.bytes(seeded) == Submission.bytes(scratch)
      assert Submission.digest(seeded) == Submission.digest(scratch)
      assert Submission.verify(seeded) == :ok
      assert Submission.questions(seeded) == Submission.questions(scratch)
      assert Submission.path(seeded) == Submission.path(scratch)
    end

    test "a seed this version will not accept is an error, not a draft nobody can finish" do
      definition = published(base())
      {:ok, grant} = Grant.new(identity_method: "kiosk_operator", subject_ref: "u_1")

      assert {:error, [{"age", {message, _opts}}]} =
               Runner.start(definition, grant, opening(answers: %{"age" => 500}))

      assert message =~ "is above"

      assert {:error, [{"nobody", {absent, _opts}}]} =
               Runner.start(definition, grant, opening(answers: %{"nobody" => 1}))

      assert absent =~ "is not a question"
    end

    test "a seed that is not a map is refused" do
      definition = published(base())
      {:ok, grant} = Grant.new(identity_method: "kiosk_operator", subject_ref: "u_1")

      assert {:error, [answers: {message, _opts}]} =
               Runner.start(definition, grant, opening(answers: [{"age", 1}]))

      assert message =~ "a map keyed by question key"
    end

    test "a seeded answer is stamped when the draft opened, not later" do
      definition = published(base())
      {:ok, grant} = Grant.new(identity_method: "kiosk_operator", subject_ref: "u_1")

      {:ok, _descriptor, state} =
        Runner.start(definition, grant, opening(answers: %{"age" => 37}))

      draft = Runner.draft(state)
      assert DateTime.compare(draft.updated_at, draft.started_at) == :eq
    end
  end

  describe "the route is the graph's, not the delta's" do
    test "a carried branching answer routes the new fill" do
      # `consent` guards the whole form. Carried as `false`, the fill reaches
      # the declining terminal without anybody answering anything.
      definition = published(base())

      {:ok, descriptor, _state} =
        Runner.start(definition, grant(), opening(answers: %{"consent" => false}))

      assert descriptor.status == :complete
      assert descriptor.terminal == "declined"
    end

    test "an answer to a node the new route does not reach is pruned at completion" do
      # Seeded, valid, and off the path the seeded consent produces. `flow-v1`
      # §6.4.1 permits the draft to hold it and §6.4.2 requires completion to
      # drop it, so the delta needs no reachability analysis of its own — and
      # one would be wrong, because what is reachable depends on the answers
      # being seeded.
      definition = published(base())

      {:ok, _descriptor, state} =
        Runner.start(
          definition,
          grant(),
          opening(answers: %{"consent" => false, "name" => "Ada Lovelace"})
        )

      {:ok, record} = Runner.complete(state, completing(id: "declined-1"))

      assert Map.keys(Submission.answers(record)) == ["consent"]
      refute Map.has_key?(Submission.questions(record), "name")
      assert Enum.map(Submission.path(record), & &1.question) == ["consent"]
    end

    test "a node the old route never reached is asked when the new route reaches it" do
      # The previous fill declined, so nothing past `consent` was ever
      # presented; a delta onto the same version reports every one of those as
      # `:unanswered` with no previous outcome at all.
      definition = published(base())

      {:ok, _descriptor, state} =
        Runner.start(definition, grant(), opening(answers: %{"consent" => false}))

      {:ok, declined} = Runner.complete(state, completing(id: "declined-2"))

      {:ok, delta} = Delta.between(declined, definition)

      assert Delta.keys(delta, :carried) == ["consent"]

      for key <- ["name", "age", "colour", "symptoms", "sign"] do
        assert Delta.decision(delta, key).outcome == :unanswered
        assert Delta.decision(delta, key).was == nil
      end
    end

    test "a returning respondent is still asked for a blocking signature" do
      definition = published(%{base() | assurance: :signed} |> blocking("sign"))
      previous = complete(definition, id: "signed-1")

      {:ok, delta} = Delta.between(previous, definition)

      assert Delta.decision(delta, "sign").outcome == :unanswered
      refute Map.has_key?(Delta.answers(delta), "sign")

      # Seeded with everything a delta will carry, the fill is still not
      # finished: the signature is `:blocking`, so the graph will not walk past
      # it unanswered, and no geometry was carried into it.
      {:ok, descriptor, state} =
        Runner.start(definition, grant(), opening(answers: Delta.answers(delta)))

      assert descriptor.status == :asking
      assert Runner.draft(state).outcomes["sign"] == nil
      assert Runner.draft(state).ink == %{}

      # And walking to the end reaches the signature rather than a terminal.
      state = walked(state)
      assert Runner.descriptor(state).questions |> Enum.map(& &1.key) == ["sign"]
      assert Runner.descriptor(state).status == :asking
    end
  end

  describe "Inspect" do
    test "a delta reveals no answer, and counts its outcomes" do
      {previous, definition} = filled_then(&published/1)
      printed = inspect(Delta.between(previous, definition) |> ok())

      assert printed =~ "#EhSurveys.Delta<"
      assert printed =~ "intake v1 to v1"
      assert Delta.between(previous, relabelled(base())) |> ok() |> inspect() =~ "v1 to v2"
      assert printed =~ "carried:"
      refute printed =~ "Ada Lovelace"
    end

    test "one decision reveals neither its value nor the answer it is offering" do
      {previous, definition} = filled_then(&relabelled/1)
      delta = Delta.between(previous, definition) |> ok()

      assert inspect(Delta.decision(delta, "age")) =~ "value: \"redacted\""
      refute inspect(Delta.decision(delta, "age")) =~ "37"
      assert inspect(Delta.decision(delta, "name")) =~ "previous: \"redacted\""
      refute inspect(Delta.decision(delta, "name")) =~ "Ada Lovelace"
      assert inspect(Delta.decision(delta, "terms")) =~ "value: nil"
    end

    test "a partially built delta still prints, because Inspect must not raise" do
      delta = %Delta{slug: "intake", from_version: 1, to_version: 2, decisions: nil}

      assert inspect(delta) =~ "#EhSurveys.Delta<"
      assert inspect(delta) =~ "nil"
    end
  end

  # --- fixtures ---------------------------------------------------------------

  defp ok({:ok, value}), do: value

  defp grant do
    {:ok, grant} = Grant.new(identity_method: "kiosk_operator", subject_ref: "u_1")
    grant
  end

  defp opening(extra) do
    Keyword.merge(
      [channel: "kiosk", ttl: {:hours, 1}, started_at: ~U[2026-09-07 08:00:00.000000Z]],
      extra
    )
  end

  defp completing(extra) do
    Keyword.merge(
      [
        signer_role: "patient",
        submitted_at: ~U[2026-09-07 08:30:00.123456Z],
        received_at: ~U[2026-09-07 08:30:01.000000Z]
      ],
      extra
    )
  end

  # One record filled against the published base, then the definition the next
  # fill is taken against — which the caller shapes.
  #
  # A shape that moves anything publishes through `published_next/1`, because a
  # published definition is immutable: two different contents under one version
  # number is a pair that cannot exist, and a fixture building one would be
  # testing the classification against a history the library forbids. A delta
  # onto the *same* version is then the case that asks for `base/0` unshaped.
  defp filled_then(shape) do
    previous = complete(published(base()), id: "record-1")
    {previous, shape.(base())}
  end

  # A whole fill through the Runner: an answered consent, a presented
  # statement, a skipped node, a refused one, three more answers and a
  # signature. Every outcome the path can carry is on it.
  defp complete(definition, opts) do
    at = ~U[2026-09-07 08:05:00Z]
    seed = Keyword.take(opts, [:answers])

    {:ok, _descriptor, state} = Runner.start(definition, grant(), opening(seed))

    state =
      Enum.reduce(steps(), state, fn step, state ->
        {:ok, _descriptor, state} = apply_step(state, step, at)
        state
      end)

    {:ok, record} = Runner.complete(state, completing(Keyword.take(opts, [:id])))
    record
  end

  defp steps do
    [
      {:answer, "consent", true},
      {:outcome, "terms", :presented},
      {:answer, "name", "Ada Lovelace"},
      {:outcome, "notes", :skipped},
      {:answer, "age", 37},
      {:answer, "colour", "red"},
      {:answer, "symptoms", ["cough", "fever"]},
      {:outcome, "extras", :refused},
      {:sign, "sign", ink()}
    ]
  end

  # A step already satisfied by a seed is skipped rather than re-answered: a
  # seeded node is answered, and `answer/4` on one that is not being presented
  # is refused.
  defp apply_step(state, {kind, key, value}, at) do
    if Map.has_key?(Runner.draft(state).answers, key) do
      {:ok, Runner.descriptor(state), state}
    else
      case kind do
        :answer -> Runner.answer(state, key, value, now: at)
        :outcome -> Runner.outcome(state, key, value, now: at)
        :sign -> Runner.sign(state, key, value, now: at)
      end
    end
  end

  # Presents whatever the graph is still asking, until it asks for the
  # signature: everything between a seeded fill and the signature is a
  # statement or an optional node the delta did not carry.
  defp walked(state) do
    case Runner.descriptor(state).questions do
      [%{key: "sign"}] ->
        state

      [%{key: key, type: type} | _rest] ->
        # `:presented` is the only outcome a statement may carry and the only
        # one it may be given; everything else is passed over.
        outcome = if type == "statement", do: :presented, else: :skipped

        {:ok, _descriptor, state} =
          Runner.outcome(state, key, outcome, now: ~U[2026-09-07 08:05:00Z])

        walked(state)
    end
  end

  defp ink, do: %{"h" => 200, "strokes" => [[[0.0, 0.0], [0.5, 0.25], [1.0, 1.0]]], "w" => 400}

  # --- the definition, and the ways the next version differs from it ----------

  defp base do
    {:ok, definition} =
      Definition.new(
        slug: "intake",
        version: 1,
        kind: :consent,
        assurance: :sealed,
        signature_required: :none,
        questions: [
          question("consent", :blocking, %FieldType.Consent{}),
          question("terms", :optional, %FieldType.Statement{}),
          question("name", :optional, text(2, 80)),
          question("notes", :optional, %FieldType.LongText{}),
          question("age", :optional, number(0, 120)),
          question("colour", :optional, colour("Red")),
          question("symptoms", :optional, symptoms(2)),
          question("extras", :required, %FieldType.Text{}),
          question("sign", :optional, %FieldType.Signature{})
        ],
        entry: "consent",
        edges: chain(~w(consent terms name notes age colour symptoms extras sign))
      )

    definition
  end

  defp published(definition) do
    {:ok, published, _warnings} = Definition.publish(definition)
    published
  end

  # A shaped definition is published as the **next** version, so that the pair
  # a test hands to `EhSurveys.Delta` is one the library could have produced.
  defp published_next(definition), do: published(%{definition | version: 2})

  defp relabelled(definition) do
    published_next(alter(definition, "name", &%{&1 | label: "What is your name?"}))
  end

  defp alter(definition, key, move) do
    questions =
      Enum.map(definition.questions, fn question ->
        if question.key == key, do: rebuilt(move.(question)), else: question
      end)

    %{definition | questions: questions}
  end

  defp without(definition, key) do
    keys = Enum.map(definition.questions, & &1.key) -- [key]

    %{
      definition
      | questions: Enum.reject(definition.questions, &(&1.key == key)),
        edges: chain(keys)
    }
  end

  defp with_extra(definition) do
    keys = Enum.map(definition.questions, & &1.key) ++ ["extra"]

    %{
      definition
      | questions: definition.questions ++ [question("extra", :optional, %FieldType.Text{})],
        edges: chain(keys)
    }
  end

  defp blocking(definition, key), do: alter(definition, key, &%{&1 | gate: :blocking})

  defp retyped(definition, key, min, max) do
    alter(definition, key, fn question -> %{question | type: text(min, max)} end)
  end

  defp bounded(definition, max) do
    alter(definition, "age", fn question -> %{question | type: number(0, max)} end)
  end

  defp narrowed(definition, max_selected) do
    alter(definition, "symptoms", fn question -> %{question | type: symptoms(max_selected)} end)
  end

  defp select(question, label), do: %{question | type: colour(label)}

  # A question edited by hand is rebuilt through its own constructor, so that a
  # fixture cannot produce a question the library would have refused.
  defp rebuilt(%Question{} = question) do
    {:ok, question} =
      Question.new(%{
        key: question.key,
        label: question.label,
        hint: question.hint,
        gate: question.gate,
        type: question.type
      })

    question
  end

  defp question(key, gate, type) do
    {:ok, question} =
      Question.new(%{key: key, label: "Question #{key}", hint: nil, gate: gate, type: type})

    question
  end

  defp text(min, max) do
    config = %{"min_length" => min}
    config = if max, do: Map.put(config, "max_length", max), else: config
    {:ok, type} = FieldType.Text.from_config(config)
    type
  end

  defp number(min, max) do
    {:ok, type} = FieldType.Number.from_config(%{"min" => min, "max" => max})
    type
  end

  defp colour(red) do
    {:ok, type} =
      FieldType.SelectOne.from_config(%{
        "options" => [
          %{"value" => "red", "label" => red},
          %{"value" => "blue", "label" => "Blue"}
        ]
      })

    type
  end

  defp symptoms(max_selected) do
    {:ok, type} =
      FieldType.SelectMany.from_config(%{
        "options" => [
          %{"value" => "cough", "label" => "Cough"},
          %{"value" => "fever", "label" => "Fever"}
        ],
        "min_selected" => 0,
        "max_selected" => max_selected
      })

    type
  end

  # A linear chain, with one guarded edge out of the entry so that a declined
  # consent reaches a different terminal — which is what makes a carried
  # branching answer observable.
  defp chain([first | rest] = keys) do
    tail =
      keys
      |> Enum.zip(tl(keys) ++ [nil])
      |> Map.new(fn
        {key, nil} -> {key, [%{target: {:terminal, "done"}}]}
        {key, next} -> {key, [%{target: {:node, next}}]}
      end)

    Map.put(tail, first, [
      %{guard: ["eq", "consent", false], target: {:terminal, "declined"}},
      %{target: {:node, hd(rest)}}
    ])
  end
end
