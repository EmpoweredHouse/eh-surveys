defmodule Kiosk do
  @moduledoc """
  A supervised device: the session, the signature and the screen.

  Three retirements live in this directory, and each was retired with an
  argument about what the library must not own.

  * `M28` — a session `GenServer` under a `DynamicSupervisor`, registered by
    device. `Kiosk.Session`. Delivery is a loop around pure functions (ADR
    0005), and the loop is the host's.
  * `M06` — the signature pad and its point reduction. `Kiosk.Pad` and
    `priv/static/pad.js`. Both are UI, and the frontend contract is data.
  * `M25` — the reference LiveView. `KioskWeb.FillLive`. Published it would
    have bought a version matrix and a compatibility promise in exchange for
    components a host is expected to replace.

  ## What the run walks through

  1. **Publishing at `:signed`**, which refuses a definition that does not
     declare a signature a route cannot pass.
  2. **A device attaches**, and a session opens a fill on it.
  3. **A reprompt**, which writes nothing: the number pad sends `"forty"`, the
     channel asks again, and the draft's version token does not move.
  4. **The session is killed mid-fill**, and a new one attaches to the same
     device. The respondent is where they were — because the answers were
     never in the process.
  5. **A signature**, normalised and reduced once before the digest.
  6. **Completion at `:signed`**, which needs `subject_ref` on the grant and
     `signer_role` at completion, arriving from two different places.
  7. **The record read back** from PostgreSQL, verified against its own stored
     bytes, with the signature redrawn at a size nobody captured it at.

  ## What is in the process, and what is in the database

  This is the whole argument, and step 4 is the check. In the process: a device
  reference, an operator, a subject and a draft identifier. In the database: the
  fill. A crash costing the respondent nothing is a property of **where the
  draft lives**, not of a process the library supplies.
  """

  alias EhSurveys.Descriptor
  alias EhSurveys.Evidence
  alias EhSurveys.Ink
  alias EhSurveys.Results
  alias EhSurveys.Submission
  alias Kiosk.Session
  alias Kiosk.Sessions

  @device "tablet_by_the_door"

  @context %{operator: "counter_staff_4", subject: "patient_ref_from_the_host"}

  @doc """
  Runs the example against the running application, and returns its checks.
  """
  @spec run() :: [String.t()]
  def run do
    Kiosk.Schema.install()
    checks = publish([])
    {checks, draft_id} = attach(checks)
    checks = reprompt(checks, draft_id)
    checks = survive_a_crash(checks, draft_id)
    {checks, record} = sign_and_complete(checks)
    read_back(checks, record)
  end

  # ── 1 ──────────────────────────────────────────────────────────────────────
  defp publish(checks) do
    {definition, warnings} = Kiosk.Form.publish(store_opts())

    say(
      "Published #{definition.slug} v#{definition.version} at #{inspect(definition.assurance)}."
    )

    Enum.each(warnings, fn {key, {message, opts}} ->
      say("  warning (#{key}): #{fill(message, opts)}")
    end)

    checks
    |> check(
      "a form that asks somebody to consent publishes at the top of the free ladder",
      {definition.assurance, definition.signature_required},
      {:signed, :handwritten}
    )
    # `:signed` promises a captured signature, and only a `:blocking` node is
    # one a route cannot pass unanswered. So the level's own promise is checked
    # at authoring time, not discovered at the counter.
    |> check(
      "a :signed definition that declares no blocking signature is refused at publication",
      lowered(),
      :refused
    )
    # The form says nothing about the respondent's identity, and `:either` is
    # what saying nothing means. It does not need to say anything: `:signed`
    # already refuses an anonymous grant, which is the rule this consent
    # depends on.
    |> check(
      "a form that declares nothing about identity carries the default",
      definition.subject_required,
      :either
    )
    # And the combination that contradicts itself: a consent at `:signed`
    # cannot also promise anonymity, because the level demands a signatory
    # this library can name. Refused while somebody is still authoring it,
    # rather than at the counter with a patient waiting.
    |> check(
      "a form demanding anonymity at :signed is refused at publication",
      anonymous_consent(),
      :refused
    )
  end

  # ── 2 ──────────────────────────────────────────────────────────────────────
  defp attach(checks) do
    say("")
    say("2. A device attaches.")
    {:ok, _pid} = Sessions.attach(@device, @context)
    {:ok, draft_id} = Session.draft_id(@device)
    {:ok, descriptor} = Session.descriptor(@device)

    say("  #{@device} -> draft #{String.slice(draft_id, 0, 8)}..., asking #{asking(descriptor)}")

    checks =
      checks
      # Membership, not equality: the registry is process-global and another
      # device with a session open is none of this check's business.
      |> check(
        "one session per device, addressed by device_ref",
        @device in Kiosk.Registry.devices(),
        true
      )
      |> check("the fill opens on the statement", asking(descriptor), "leaflet")
      |> check(
        "a second attach to the same device does not open a second fill",
        Sessions.attach(@device, @context) |> elem(0),
        :error
      )

    {:ok, descriptor} = Session.outcome(@device, "leaflet", :presented)
    say("  leaflet -> presented")

    checks =
      checks
      |> check(
        "a statement solicits nothing and is recorded as presented",
        Enum.map(descriptor.path, &{&1.question, &1.outcome}),
        [{"leaflet", :presented}]
      )
      |> check("and the next question is asked", asking(descriptor), "understood")

    {:ok, _descriptor} = Session.answer(@device, "understood", "false")
    say("  understood -> \"false\"")

    {checks, draft_id}
  end

  # ── 3 ──────────────────────────────────────────────────────────────────────
  defp reprompt(checks, draft_id) do
    say("")
    say("3. The screen sends a reply that is neither yes nor no.")
    before = lock_version(draft_id)

    {:reprompt, errors, descriptor} = Session.answer(@device, "understood", "maybe")
    say("  understood -> \"maybe\"")
    Enum.each(errors, fn {key, {message, opts}} -> say("    #{key}: #{fill(message, opts)}") end)

    checks =
      checks
      # Nothing moved. Not the draft, not its version token, not the path —
      # which is what makes any number of reprompts leave the record identical.
      |> check(
        "a reprompt writes nothing: the draft's version token is where it was",
        lock_version(draft_id),
        before
      )
      |> check(
        "and the same question is being asked, with the reason on it",
        asking(descriptor),
        "concerns"
      )

    {:ok, _descriptor} = Session.answer(@device, "concerns", "The leaflet mentions a scar.")
    say("  concerns -> \"The leaflet mentions a scar.\"")

    check(
      checks,
      "saying you still have questions asks what they are, and then carries on",
      asking(elem(Session.descriptor(@device), 1)),
      "consent"
    )
  end

  # ── 4 ──────────────────────────────────────────────────────────────────────
  defp survive_a_crash(checks, draft_id) do
    say("")
    say("4. The session is killed mid-fill.")
    pid = Kiosk.Registry.whereis(@device)
    reference = Process.monitor(pid)
    Process.exit(pid, :kill)
    receive do: ({:DOWN, ^reference, :process, ^pid, _reason} -> :ok)

    # A device stops having a session slightly after its process dies: a
    # `Registry` unregisters on the monitor message it gets once the process is
    # gone. `Kiosk.Registry.await_gone/2` is that gap, and a loop that
    # re-attaches without waiting is told the device is still busy.
    :ok = Kiosk.Registry.await_gone(@device)

    checks =
      checks
      |> check("the process is gone", Kiosk.Registry.whereis(@device), nil)
      |> check(
        "and nothing answers for that device",
        Session.descriptor(@device),
        {:error, :no_session}
      )

    say("  ... and the same device attaches again.")
    {:ok, _pid} = Sessions.reattach(@device, draft_id, @context)
    {:ok, descriptor} = Session.descriptor(@device)

    say(
      "  asking #{asking(descriptor)}, with #{length(descriptor.path)} answers already recorded"
    )

    checks
    |> check(
      "the fill is where it was, because the answers were never in the process",
      Enum.map(descriptor.path, & &1.question),
      ["leaflet", "understood", "concerns"]
    )
    |> check("and the next question is the one it was asking", asking(descriptor), "consent")
  end

  # ── 5 and 6 ────────────────────────────────────────────────────────────────
  defp sign_and_complete(checks) do
    say("")
    say("5. The signature.")
    {:ok, _descriptor} = Session.answer(@device, "consent", "true")
    say("  consent -> \"true\"")

    {:ok, captured} = Ink.new(%{strokes: [strokes()], w: 640, h: 200, captured_with: "kiosk_pad"})
    {:ok, reduced} = Kiosk.Pad.capture(%{"strokes" => [strokes()], "w" => 640, "h" => 200})
    measured = Kiosk.Pad.reduction(captured, reduced)

    say(
      "  #{measured.before} points captured, #{measured.after} stored, " <>
        "largest discarded point #{Float.round(measured.deviation, 5)} from the line that replaced it"
    )

    {:ok, descriptor} = Session.sign(@device, "signature", reduced)

    checks =
      checks
      |> check(
        "reduction happens once, on the way in, before the digest",
        measured.after < measured.before,
        true
      )
      |> check("and the fill is then completable", descriptor.status, :complete)
      |> check(
        "a signature in pixels is refused, because pixels bind it to one device",
        Kiosk.Pad.capture(%{"strokes" => [[[0, 0], [10, 10]]], "w" => 640, "h" => 200})
        |> elem(0),
        :error
      )

    say("")
    say("6. Completion.")
    {:ok, record} = Session.complete(@device, "subject")
    say("  record #{String.slice(Submission.id(record), 0, 8)}..., #{Submission.digest(record)}")

    checks =
      checks
      |> check(
        ":signed needs two things at once, and they arrive from different places",
        {Submission.context(record).subject_ref, record.signer_role},
        {"patient_ref_from_the_host", "subject"}
      )
      |> check("the record says which medium it was presented through", record.channel, "kiosk")
      |> check("and which device", record.device_ref, @device)
      |> check(
        "completing stops the session",
        Kiosk.Registry.await_gone(@device) == :ok and is_nil(Kiosk.Registry.whereis(@device)),
        true
      )

    {checks, record}
  end

  # ── 7 ──────────────────────────────────────────────────────────────────────
  defp read_back(checks, record) do
    say("")
    say("7. Read back out of PostgreSQL.")
    {:ok, stored} = Results.submission(Submission.id(record), read_opts())
    bundle = Evidence.of(stored)
    ink = stored.ink["signature"]

    {:ok, geometry} = Ink.from_payload(ink, "kiosk_pad")
    small = Ink.to_svg_path(geometry, 120, 40)
    large = Ink.to_svg_path(geometry, 960, 320)

    say("  verified: #{inspect(Submission.verify(stored))}")
    say("  redrawn at 120x40:  #{String.slice(small, 0, 44)}...")
    say("  redrawn at 960x320: #{String.slice(large, 0, 44)}...")

    checks
    |> check("the stored bytes still hash to the stored digest", Submission.verify(stored), :ok)
    |> check(
      "the row that came back is the record that went in",
      Submission.digest(stored),
      Submission.digest(record)
    )
    |> check("the bundle carries the signature geometry, not an image", is_map(ink), true)
    |> check(
      "normalised coordinates redraw at any size, which is why they are not pixels",
      small != large,
      true
    )
    |> check(
      "and the leaflet is in the record as something that was presented",
      Enum.map(bundle.payload.steps, &{&1.question, &1.outcome}) |> List.first(),
      {"leaflet", :presented}
    )
  end

  # ── plumbing ───────────────────────────────────────────────────────────────

  # Two rounded strokes with far more samples than the shape needs, which is
  # what a pen at sixty hertz produces.
  defp strokes do
    for step <- 0..300 do
      t = step / 300
      [t, 0.5 + 0.25 * :math.sin(t * 6.0)]
    end
  end

  defp lowered do
    {:ok, draft} =
      EhSurveys.Definition.new(
        slug: "treatment_consent_lowered",
        kind: :consent,
        assurance: :signed,
        signature_required: :handwritten
      )

    without_signature = Enum.reject(Kiosk.Form.questions(), &(&1.key == "signature"))

    edges =
      Kiosk.Form.edges()
      |> Map.delete("signature")
      |> Map.put("consent", [%{target: {:terminal, "consented"}}])

    case EhSurveys.Definition.publish(%{
           draft
           | questions: without_signature,
             entry: "leaflet",
             edges: edges
         }) do
      {:error, _errors} -> :refused
      {:ok, _published, _warnings} -> :published
    end
  end

  # The same form, asking to be anonymous. Everything else about it is legal
  # and it is refused for the one thing that is not: `:signed` needs a
  # signatory this library can name, so a promise of anonymity contradicts the
  # level rather than merely being unenforceable.
  defp anonymous_consent do
    {:ok, draft} =
      EhSurveys.Definition.new(
        slug: "treatment_consent_anonymous",
        kind: :consent,
        assurance: :signed,
        signature_required: :handwritten,
        subject_required: :forbidden
      )

    case EhSurveys.Definition.publish(%{
           draft
           | questions: Kiosk.Form.questions(),
             entry: "leaflet",
             edges: Kiosk.Form.edges()
         }) do
      {:error, _errors} -> :refused
      {:ok, _published, _warnings} -> :published
    end
  end

  defp lock_version(draft_id) do
    {:ok, draft} = EhSurveys.Fill.draft(draft_id, [{:context, @context} | store_opts()])
    draft.lock_version
  end

  defp asking(descriptor) do
    case Descriptor.asking(descriptor) do
      nil -> nil
      field -> field.key
    end
  end

  defp store_opts do
    [
      store: EhSurveys.Postgres.Store,
      draft_store: EhSurveys.Postgres.Store,
      channel: Kiosk.Channel,
      context: @context,
      repo: Kiosk.Repo,
      prefix: Kiosk.Schema.prefix()
    ]
  end

  defp read_opts do
    [
      store: EhSurveys.Postgres.Store,
      context: Kiosk.Access.clerk(),
      repo: Kiosk.Repo,
      prefix: Kiosk.Schema.prefix()
    ]
  end

  defp fill(message, opts) do
    Enum.reduce(opts, message, fn {key, value}, text ->
      String.replace(text, "%{#{key}}", to_string(inspect(value)))
    end)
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
