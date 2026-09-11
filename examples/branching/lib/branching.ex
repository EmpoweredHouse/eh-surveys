defmodule Branching do
  @moduledoc """
  Four fills of one branching form, each showing something the graph does that
  a list of questions cannot.

  Still no store, no process and one dependency: a traversal is
  `EhSurveys.Runner`, and `EhSurveys.Runner` is pure functions over a state
  term.

  ## The four

  1. **The short route.** Travelling alone skips two questions, and the record
     says which questions were presented rather than which exist.
  2. **`unknown` is not `false`.** A guard over a question the respondent
     declined evaluates to neither, so it takes neither branch and the
     traversal falls through to the unguarded edge.
  3. **Revising an early answer reroutes, and nothing is invalidated.** There
     is no cursor to fix. The abandoned answer stays in the draft, costs the
     respondent nothing, and is pruned out of the record at completion.
  4. **A year later, against version 2.** `EhSurveys.Delta.between/2` carries
     two answers untouched, refuses one because the question's text moved, and
     refuses another because the question's *configuration* moved — two
     independent gates, for the reason ADR 0029 gives.
  """

  alias EhSurveys.Delta
  alias EhSurveys.Descriptor
  alias EhSurveys.Grant
  alias EhSurveys.Runner
  alias EhSurveys.Submission

  @at ~U[2026-05-19 11:00:00Z]

  @doc """
  Runs the example, narrating as it goes, and returns the checks it made.
  """
  @spec run() :: [String.t()]
  def run do
    {one, warnings} = Branching.Form.version_one()
    say("Published #{one.slug} v#{one.version} at #{inspect(one.assurance)}.")

    Enum.each(warnings, fn {key, {message, opts}} ->
      say("  warning (#{key}): #{fill(message, opts)}")
    end)

    checks =
      []
      |> check(
        "publication warns that a blocking question behind a guard can be bypassed",
        for({:gate, {_message, opts}} <- warnings, do: opts[:node]),
        ["group_contact"]
      )
      # The analyser knows this before anybody fills anything in, and the
      # second fill below is this warning happening.
      |> check(
        "and that a guard reading a declinable question may evaluate to unknown",
        for({:guard, {_message, opts}} <- warnings, do: {opts[:node], opts[:refs]}),
        [{"party_size", ["party_size"]}]
      )

    {alone, checks} = travelling_alone(one, checks)
    checks = declining_the_guarded_question(one, checks)
    checks = changing_an_early_answer(one, checks)
    filling_again(one, alone, checks)
  end

  # ── 1 ──────────────────────────────────────────────────────────────────────
  defp travelling_alone(definition, checks) do
    say("")
    say("1. Travelling alone.")
    {_descriptor, state} = start(definition)

    {descriptor, state} = answer(state, "traveller", "alone")

    checks =
      check(
        checks,
        "answering 'just me' routes straight past the two group questions",
        asking(descriptor),
        "stay_nights"
      )

    {_descriptor, state} = answer(state, "stay_nights", 21)

    # The page. Both questions are being asked, and either may be answered
    # first: the graph advances when both carry an outcome, and the path still
    # records them in traversal order rather than in the order the screen was
    # filled in (`flow-v1` §10.3).
    page = Runner.descriptor(state)

    checks =
      checks
      |> check(
        "a section is a page: two questions are asked at once",
        Enum.map(page.questions, & &1.key),
        ["room_type", "quiet_room"]
      )
      |> check(
        "the page carries the section's text, which the record never will",
        page.section.title,
        "Your room"
      )

    {_descriptor, state} = answer(state, "quiet_room", true)
    {descriptor, state} = answer(state, "room_type", "double")

    checks =
      check(
        checks,
        "the page advances only when both of its questions have an outcome",
        asking(descriptor),
        "newsletter"
      )

    state = outcome(state, "newsletter", :skipped)
    record = complete(state, "record_alone")

    checks =
      checks
      |> check(
        "the path records the page in traversal order, not in answering order",
        keys_on_path(record),
        ["traveller", "stay_nights", "room_type", "quiet_room", "newsletter"]
      )
      |> check(
        "a question the route never reached is absent from the record entirely",
        Map.has_key?(Submission.answers(record), "party_size"),
        false
      )

    {record, checks}
  end

  # ── 2 ──────────────────────────────────────────────────────────────────────
  defp declining_the_guarded_question(definition, checks) do
    say("")
    say("2. Declining the question a guard reads.")
    {_descriptor, state} = start(definition)
    {descriptor, state} = answer(state, "traveller", "with_others")

    checks =
      check(checks, "travelling with others asks how many", asking(descriptor), "party_size")

    descriptor = Runner.descriptor(outcome(state, "party_size", :refused))

    # `["gt", "party_size", 4]` over a question with no answer is `unknown`
    # (`flow-v1` §5.1.3). `unknown` is not `false` and it is not `true`: the
    # edge is not taken, and the traversal falls through to the next one, which
    # carries no guard. An evaluator that collapsed `unknown` to `false` would
    # land in the same place here and in the wrong place elsewhere, which is
    # why this is checked rather than assumed.
    check(
      checks,
      "a guard over a declined answer takes neither branch and falls through",
      asking(descriptor),
      "stay_nights"
    )
  end

  # ── 3 ──────────────────────────────────────────────────────────────────────
  defp changing_an_early_answer(definition, checks) do
    say("")
    say("3. Changing an early answer.")
    {_descriptor, state} = start(definition)
    {_descriptor, state} = answer(state, "traveller", "with_others")
    {descriptor, state} = answer(state, "party_size", 6)

    checks =
      check(
        checks,
        "a party of six is asked for a group contact",
        asking(descriptor),
        "group_contact"
      )

    {_descriptor, state} = answer(state, "group_contact", "Ada, in carriage 4")

    say("  ... and then the party turns out to be two.")
    {descriptor, state} = answer(state, "party_size", 2)

    checks =
      checks
      |> check(
        "revising the branching answer reroutes with nothing to invalidate",
        asking(descriptor),
        "stay_nights"
      )
      |> check(
        "the abandoned answer is still in the draft, costing the respondent nothing",
        Map.get(Runner.draft(state).answers, "group_contact"),
        "Ada, in carriage 4"
      )

    {_descriptor, state} = answer(state, "stay_nights", 2)
    {_descriptor, state} = answer(state, "room_type", "single")
    {_descriptor, state} = answer(state, "quiet_room", false)
    {_descriptor, state} = answer(state, "newsletter", false)
    record = complete(state, "record_revised")

    checks
    |> check(
      "completion prunes the abandoned answer out of the record",
      Map.has_key?(Submission.answers(record), "group_contact"),
      false
    )
    |> check(
      "and out of the path, which is what the record is a record of",
      "group_contact" in keys_on_path(record),
      false
    )
  end

  # ── 4 ──────────────────────────────────────────────────────────────────────
  defp filling_again(one, previous_record, checks) do
    {two, _warnings} = Branching.Form.version_two(one)
    say("")
    say("4. The same guest books again, against v#{two.version}.")

    {:ok, delta} = Delta.between(previous_record, two)

    Enum.each(["traveller", "stay_nights", "room_type", "quiet_room"], fn key ->
      say("  #{key}: #{inspect(Delta.decision(delta, key).outcome)}")
    end)

    checks =
      checks
      |> check(
        "an untouched question's answer carries",
        Enum.sort(Delta.keys(delta, :carried)),
        ["quiet_room", "traveller"]
      )
      # The first gate: `room_type` gained an option, so its `canon-v1` §6.5
      # snapshot moved. Carrying the old answer would put the new option list
      # beside an outcome of `answered` and assert a choice nobody was offered.
      |> check(
        "a question that gained an option does not: its recorded text moved",
        Delta.keys(delta, :changed),
        ["room_type"]
      )
      # The second gate, and the reason ADR 0029 keeps them apart. A field
      # type's `config` reaches no record, so `stay_nights` has five unchanged
      # snapshot members and a previous answer of 21 that this version's
      # `max: 14` will not cast. One gate would have missed it.
      |> check(
        "a question whose configuration tightened does not either",
        Delta.keys(delta, :unacceptable),
        ["stay_nights"]
      )
      |> check(
        "what carries is the answers, not the route",
        Enum.sort(Map.keys(Delta.answers(delta))),
        ["quiet_room", "traveller"]
      )

    # A seeded draft is a draft holding answers, not a partly completed fill.
    # The position is still recomputed from the answers and the graph, so the
    # carried `traveller` routes this fill exactly as it routed the last one.
    {:ok, descriptor, state} =
      Runner.start(two, grant(),
        channel: "web",
        ttl: {:hours, 1},
        started_at: @at,
        answers: Delta.answers(delta)
      )

    checks =
      check(
        checks,
        "the seeded fill asks only what could not carry, in the graph's order",
        asking(descriptor),
        "stay_nights"
      )

    {_descriptor, state} = answer(state, "stay_nights", 10)
    {descriptor, state} = answer(state, "room_type", "suite")

    checks =
      check(
        checks,
        "and it takes the option v1 did not offer",
        {asking(descriptor), descriptor.status},
        {"newsletter", :asking}
      )

    {_descriptor, state} = answer(state, "newsletter", true)
    record = complete(state, "record_returning")

    checks
    |> check(
      "the new record is pinned to v2, and the old one still says v1",
      {Submission.definition_version(record), Submission.definition_version(previous_record)},
      {2, 1}
    )
    |> check(
      "it records every question as presented, carried answers included",
      keys_on_path(record),
      ["traveller", "stay_nights", "room_type", "quiet_room", "newsletter"]
    )
  end

  # ── the loop's plumbing ────────────────────────────────────────────────────

  defp start(definition) do
    {:ok, descriptor, state} =
      Runner.start(definition, grant(), channel: "web", ttl: {:hours, 1}, started_at: @at)

    {descriptor, state}
  end

  defp grant do
    {:ok, grant} = Grant.new(identity_method: "booking_link")
    grant
  end

  defp answer(state, key, value) do
    say("  #{label(key)}")
    say("    -> #{inspect(value)}")
    {:ok, descriptor, state} = Runner.answer(state, key, value, now: @at)
    {descriptor, state}
  end

  # Skipped, refused and presented are the other three outcomes. A gate
  # constrains which of them a question may carry; a blocking one may carry
  # neither of the first two, because recording it as passed over would
  # contradict the reason it is blocking.
  defp outcome(state, key, outcome) do
    say("  #{label(key)}")
    say("    -> #{outcome}")
    {:ok, _descriptor, state} = Runner.outcome(state, key, outcome, now: @at)
    state
  end

  # The descriptor only carries what is being asked now, and a revision reaches
  # back to a question that is not — so the label comes from the form.
  defp label(key) do
    Enum.find_value(Branching.Form.questions(), key, &(&1.key == key && &1.label))
  end

  defp complete(state, id) do
    {:ok, record} = Runner.complete(state, id: id, submitted_at: @at, received_at: @at)
    record
  end

  defp asking(descriptor) do
    case Descriptor.asking(descriptor) do
      nil -> nil
      field -> field.key
    end
  end

  defp keys_on_path(record), do: Enum.map(Submission.path(record), & &1.question)

  defp check(checks, label, actual, expected) do
    if actual == expected do
      [label | checks]
    else
      raise """
      check failed: #{label}
        expected: #{inspect(expected)}
        actual:   #{inspect(actual)}
      """
    end
  end

  # Errors and warnings are `{message, opts}` in the shape a changeset uses, so
  # a host translates them in its own domain. This is the untranslated form.
  defp fill(message, opts) do
    Enum.reduce(opts, message, fn {key, value}, text ->
      String.replace(text, "%{#{key}}", to_string(inspect(value)))
    end)
  end

  defp say(line), do: IO.puts(line)
end
