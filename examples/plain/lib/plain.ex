defmodule Plain do
  @moduledoc """
  The smallest loop there is: author, publish, fill, complete, verify, render.

  No database, no store, no process, no supervision tree, and one dependency.
  `EhSurveys.Runner` is pure functions over a state term, so a fill that lives
  entirely inside one function call is a legitimate fill — it just happens to
  be the shortest-lived host imaginable.

  ## What this example is for

  The same content is published twice, once at `:plain` and once at `:sealed`,
  and filled identically. Then the two records are compared. That is the whole
  argument for the ladder being *a ladder*: the difference between the bottom
  two rungs is not a label on a form, it is whether the record carries bytes
  you can hand to somebody who does not have this library.

  ## The clock is pinned, and that is not a testing trick

  Every moment is supplied. A record's `submitted_at` is in the payload
  (`canon-v1` §6.8.1), so two runs of an unpinned demo produce two different
  digests, and a demo whose central claim is about digests should not print a
  different one every time. A real host passes the real clock; the option
  exists because a caller that wants a deterministic one should not have to
  fake time.

  ## Reading order

  `Plain.Form` is the definition. `Plain.Render` is the record as HTML.
  `run/0` is below and is the loop.
  """

  alias EhSurveys.Descriptor
  alias EhSurveys.Evidence
  alias EhSurveys.Grant
  alias EhSurveys.Runner
  alias EhSurveys.Submission

  @answers [
    {"reason", "walk_in"},
    {"would_return", true},
    {"comments", "The waiting room could use better signage."}
  ]

  @at ~U[2026-03-04 09:15:00Z]

  @doc """
  Runs the example, narrating as it goes, and returns the checks it made.

  Each check is a sentence describing something this example claims. A check
  that does not hold raises, so the one command a reader is told to type exits
  non-zero rather than printing a story with a hole in it.
  """
  @spec run() :: [String.t()]
  def run do
    {plain, plain_warnings} = Plain.Form.published(:plain)
    {sealed, _warnings} = Plain.Form.published(:sealed)

    say("Published #{plain.slug} v#{plain.version} at :plain and at :sealed.")
    say("  checksum at :plain   #{plain.checksum}")
    say("  checksum at :sealed  #{sealed.checksum}")

    checks =
      []
      # `:plain` is not a warned-about level. Publishing warns when the form
      # asks somebody to consent or to sign at a level that proves nothing
      # about the answer — and a satisfaction survey asks neither, so this one
      # publishes quietly. `examples/kiosk` is where that warning is worth
      # seeing, because that form does ask.
      |> check(
        "a satisfaction survey at :plain publishes with nothing to warn about",
        plain_warnings,
        []
      )
      |> check(
        "the same content at two levels checksums differently",
        plain.checksum == sealed.checksum,
        false
      )

    {plain_record, checks} = fill(plain, checks)
    {sealed_record, checks} = fill(sealed, checks)

    checks = compare(plain_record, sealed_record, checks)
    render(sealed_record, plain_record, checks)
  end

  # The loop. Three answers, three transitions, one completion — and the
  # descriptor after each move says what to ask next, which is the only thing a
  # delivery mechanism ever needs from this library.
  defp fill(definition, checks) do
    {:ok, grant} = Grant.new(identity_method: "anonymous_link")

    {:ok, descriptor, state} =
      Runner.start(definition, grant, channel: "web", ttl: {:hours, 1}, started_at: @at)

    say("")
    say("Filling #{definition.slug} at #{inspect(definition.assurance)}.")

    checks =
      check(
        checks,
        "a fill at #{inspect(definition.assurance)} opens on the first question",
        Descriptor.asking(descriptor).key,
        "reason"
      )

    {descriptor, state} =
      Enum.reduce(@answers, {descriptor, state}, fn {key, value}, {_descriptor, state} ->
        say("  #{Descriptor.asking(Runner.descriptor(state)).label}")
        say("    -> #{inspect(value)}")
        {:ok, descriptor, state} = Runner.answer(state, key, value, now: @at)
        {descriptor, state}
      end)

    checks =
      check(
        checks,
        "answering the last question reaches the terminal",
        {descriptor.status, descriptor.terminal},
        {:complete, "thanks"}
      )

    # A terminal reached is not consent to seal (ADR 0020). `complete/2` is a
    # separate call because a review screen before submitting is the ordinary
    # shape of a form, and because the record's `submitted_at` is the moment of
    # completion rather than of the last answer.
    {:ok, record} =
      Runner.complete(state,
        id: "record_#{definition.assurance}",
        submitted_at: @at,
        received_at: @at
      )

    {record, checks}
  end

  defp compare(plain_record, sealed_record, checks) do
    say("")
    say("What the second rung bought:")
    say("  :plain  bytes #{inspect(Submission.bytes(plain_record))}")
    say("  :sealed bytes #{byte_size(Submission.bytes(sealed_record))} bytes")
    say("  :sealed digest #{Submission.digest(sealed_record)}")

    checks
    |> check(
      "a :plain record stores the answer and claims nothing about it",
      {Submission.sealed?(plain_record), Submission.verify(plain_record)},
      {false, {:error, :not_sealed}}
    )
    |> check(
      "a :sealed record's stored bytes still hash to its stored digest",
      Submission.verify(sealed_record),
      :ok
    )
    |> check(
      "the two records answered the same three questions",
      Submission.answers(plain_record),
      Submission.answers(sealed_record)
    )
  end

  # `Evidence.of/1` is pure over a record the caller already holds, so this
  # needs no store and asks nobody: getting the record was the authorisation.
  defp render(sealed_record, plain_record, checks) do
    sealed_html = Plain.Render.html(Evidence.of(sealed_record))
    plain_html = Plain.Render.html(Evidence.of(plain_record))

    say("")
    say("The sealed record, rendered from its own bytes and nothing else:")
    say("")
    say(sealed_html)

    checks
    |> check(
      "the rendered record carries the question text the respondent saw",
      String.contains?(sealed_html, "What brought you here today?"),
      true
    )
    |> check(
      "it shows the option's label, not the value that was stored",
      String.contains?(sealed_html, "I walked in") and
        not String.contains?(sealed_html, "walk_in"),
      true
    )
    |> check(
      "an optional question that was answered is not marked skipped",
      String.contains?(sealed_html, "better signage"),
      true
    )
    |> check(
      "the same renderer says a :plain record has no proof to show",
      String.contains?(plain_html, "Not sealed"),
      true
    )
  end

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

  defp say(line), do: IO.puts(line)
end
