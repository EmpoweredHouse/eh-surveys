defmodule KioskWeb.FillLive do
  @moduledoc """
  The reference LiveView: a screen drawn from `EhSurveys.Descriptor` and from
  nothing else.

  ADR 0016 retired this as a package. Published, it would have bought a Phoenix
  and LiveView version matrix, a compatibility promise across both and an issue
  tracker, in exchange for components `docs/design.md` §6 already says a host is
  expected to replace. As an example it buys none of that and teaches the same
  thing, which is why it lives here and why you should copy it rather than
  depend on it.

  ## What it reads, and what it does not

  It reads the descriptor: each field's key, type, label, hint, gate, options,
  current value and validation errors, plus the page's section text, a progress
  estimate, and the list of actions that are legitimate next. That is the whole
  contract (`docs/design.md` §4), and it is data — **no markup, no CSS classes
  and no framework assumptions** come from the library, which is why every one
  of those in this file is this example's own opinion about a form.

  It never reads the definition, and it holds no cursor. Which question is
  being asked is derived from the graph and the answers every time, so a
  respondent who goes back and changes a branching answer reroutes with nothing
  to invalidate.

  ## The loop is four `handle_event/3` clauses

  Receive, call `Kiosk.Session`, redraw. That is what ADR 0005 means by
  delivery being a loop around pure functions rather than an interface to
  implement, and it is why adding a medium is writing a file like this one.

  A reprompt is its own clause on purpose. It is neither an answer nor an
  error: nothing was written, the draft did not move, and the right response is
  to draw the same question again with the reason on it.

  ## The signature is the one part CI does not execute

  `handle_event("sign", ...)` is exercised headlessly by
  `test/fill_live_test.exs`, which pushes the strokes a pad would send. What is
  **not** executed anywhere is `priv/static/pad.js` — the canvas that collects
  them — because executing that needs a browser, and a browser in the build is
  the runtime outside the BEAM this repository declines to acquire. The
  example's README says so rather than letting it look tested.
  """

  use Phoenix.LiveView, layout: false

  alias EhSurveys.Descriptor

  @doc false
  @impl Phoenix.LiveView
  def mount(%{"device_ref" => device_ref}, _session, socket) do
    context = %{operator: "counter_staff", subject: "patient_ref_from_the_host"}

    case Kiosk.Sessions.attach(device_ref, context) do
      {:ok, _pid} -> {:ok, drawn(socket, device_ref)}
      {:error, {:already_started, _pid}} -> {:ok, drawn(socket, device_ref)}
      {:error, reason} -> {:ok, assign(socket, device_ref: device_ref, unavailable: reason)}
    end
  end

  @doc false
  @impl Phoenix.LiveView
  # The value arrives from the button's own `value` attribute and **not** from
  # `phx-value-value`. LiveView's `extractMeta` collects every `phx-value-*`
  # into the payload and then does `meta.value = el.value` for any element with
  # a `value` property — so on a `<button>`, which has `value === ""` when the
  # attribute is absent, `phx-value-value` is always overwritten with the empty
  # string. The screen sent `""`, the channel answered "needs to be yes or no",
  # and every boolean, consent and select_one question in this example was
  # unanswerable in a browser. Trap 110. Do not "tidy" these back into
  # `phx-value-value`.
  # Choosing an answer **selects** it. It used to record and therefore move, so
  # a mis-tap was in the consent before the respondent's finger had left the
  # glass and the only way back was a button that did not exist until `M49`.
  # Now the screen holds it, shows it chosen, and `"next"` is what records.
  def handle_event("hold", %{"question" => key, "value" => value}, socket) do
    {:noreply,
     assign(socket, held: Map.put(socket.assigns.held, key, {:answer, value}), errors: %{})}
  end

  # Records everything held for the question on screen, in one move, and lets
  # the graph decide what comes next. The text field carries its value in the
  # submit; every other type has already put its choice in `held`.
  def handle_event("next", params, socket) do
    # Matching `[field | _rest]` would raise when the page has nothing on it,
    # and this event can arrive when it has: a page left open while the same
    # device re-attaches elsewhere, a double submit whose first click recorded
    # the last question, or anything typed into a console. The comment below
    # refuses exactly that shape for an outcome; a crash here would be the same
    # defect with a different cause.
    case asking(socket.assigns.descriptor, socket.assigns.viewing) do
      [] ->
        {:noreply, socket}

      [field | _rest] ->
        typed = get_in(params, ["answers", field.key])
        result = record(socket, field, typed)

        # Cleared only when the move was accepted. A refused move leaves what
        # the respondent was holding exactly where it was, or the screen would
        # show a reason to fix something it had already thrown away.
        #
        # No test covers this, and the reason is worth writing down rather than
        # leaving for somebody to find: a refused move **while something is
        # held** is not reachable through this example's form. Everything that
        # lands in `held` from a button belongs to a `:blocking` question, which
        # draws no decline, and the one question that does draw one is never
        # refused. The guard is for the form this example is copied into.
        {:noreply,
         socket |> moved(result) |> remember(field.key, typed, result) |> clear(field.key, result)}
    end
  end

  # The three outcomes this screen can send, mapped by hand. Never
  # `String.to_existing_atom/1` on what a client sends: it **raises** for a
  # string that is not already an atom, so a stale page kept open across a
  # deploy, or anything at all typed into a console, would kill the LiveView
  # mid-fill rather than be refused.
  # Held like an answer, and for the same reason: a screen where one control
  # writes on click and the rest wait is the shape `M49` exists to remove.
  def handle_event("outcome", %{"question" => key, "outcome" => "refused"}, socket) do
    held = socket.assigns.held

    toggled =
      if Map.get(held, key) == :refused,
        do: Map.delete(held, key),
        else: Map.put(held, key, :refused)

    {:noreply, assign(socket, held: toggled, errors: %{})}
  end

  def handle_event("outcome", %{"question" => key, "outcome" => outcome}, socket) do
    case outcome do
      "presented" -> {:noreply, recorded(socket, key, :presented)}
      "skipped" -> {:noreply, recorded(socket, key, :skipped)}
      _unknown -> {:noreply, assign(socket, errors: %{key => [{"is not an outcome", []}]})}
    end
  end

  # The pad pushes on **every** pointer-up, so recording here ended a signature
  # at the first lift of the finger: a name written in two strokes, a crossed
  # `t`, a dotted `i` — the first gap submitted and the screen moved on, with no
  # way to see or redo what had been captured. Measured on 2026-09-13. The ink
  # is held and recorded by `"next"`, which is what `examples/studio` has always
  # done and says so in the same words.
  def handle_event("sign", %{"question" => key} = payload, socket) do
    case Kiosk.Pad.capture(payload) do
      {:ok, ink} ->
        {:noreply, assign(socket, ink: Map.put(socket.assigns.ink, key, ink), errors: %{})}

      # `EhSurveys.Descriptor.keyed/1` turns the library's error shape —
      # `[{key, {message, opts}}]`, the one a changeset uses — into the map this
      # screen draws from, so a refusal from the pad renders exactly like a
      # refusal from a field type.
      {:error, errors} ->
        {:noreply, assign(socket, errors: Descriptor.keyed([{key, error(errors)}]))}
    end
  end

  # Back is a **read**: `EhSurveys.Fill.page_at/3` recomputes which question to
  # draw and writes nothing, so the fill stays where it was (`docs/adr/0038`).
  # It asks the session, the way every other call on this screen does, because
  # the session owns this device's draft id and its options — and `descriptor/1`
  # is a read that goes through it too.
  def handle_event("back", _params, socket) do
    case previous(socket.assigns.descriptor) do
      nil ->
        {:noreply, socket}

      key ->
        case Kiosk.Session.page_at(socket.assigns.device_ref, key) do
          {:ok, descriptor} ->
            {:noreply, assign(socket, descriptor: descriptor, viewing: key, errors: %{})}

          {:error, reason} ->
            {:noreply, assign(socket, errors: %{"_" => [{inspect(reason), []}]})}
        end
    end
  end

  def handle_event("complete", _params, socket) do
    case Kiosk.Session.complete(socket.assigns.device_ref, "subject") do
      {:ok, record} -> {:noreply, assign(socket, done: EhSurveys.Submission.digest(record))}
      {:error, reason} -> {:noreply, assign(socket, errors: %{"_" => [{inspect(reason), []}]})}
    end
  end

  @doc false
  @impl Phoenix.LiveView
  # The guards matter: `assigns` carries both keys on every render, so a clause
  # matching `%{unavailable: reason}` alone would match when it is `nil` and
  # this screen would never draw a question.
  def render(%{unavailable: reason} = assigns) when not is_nil(reason) do
    assigns = assign(assigns, :reason, inspect(reason))

    ~H"""
    <main>
      <h1>This device is not ready</h1>
      <p class="error">{@reason}</p>
    </main>
    """
  end

  def render(%{done: digest} = assigns) when not is_nil(digest) do
    assigns = assign(assigns, :digest, digest)

    ~H"""
    <main>
      <h1>Thank you</h1>
      <p>Your consent has been recorded.</p>
      <p class="hint"><code>{@digest}</code></p>
    </main>
    """
  end

  def render(assigns) do
    ~H"""
    <main>
      <h1>Consent</h1>
      <p class="hint">
        {@descriptor.progress.recorded} of about {@descriptor.progress.questions}
      </p>

      <section :if={@descriptor.section}>
        <h2>{@descriptor.section.title}</h2>
        <p class="hint">{@descriptor.section.description}</p>
      </section>

      <form :if={asking(@descriptor, @viewing) != []} id="question" phx-submit="next">
        <.field
          :for={field <- asking(@descriptor, @viewing)}
          field={field}
          errors={Map.get(@errors, field.key, [])}
          held={@held}
          captured={@ink}
          typed={@typed}
        />

      </form>

      <%!-- One row, and Back first. A `<form>` is a block element, so a Back
      left beside it broke the line and drew the two stacked, with the way
      onward above the way back — `examples/studio` has carried them side by
      side in this order since `M37`.

      The row sits **outside** the form because the form is only rendered while
      a question is being asked, and Back and Submit both have to survive the
      graph reaching a terminal. `form="question"` is what lets Next submit a
      form it does not sit inside; the other two are `type="button"` and submit
      nothing, which is trap 113 read the other way round. --%>
      <p class="actions">
        <button :if={previous(@descriptor)} type="button" phx-click="back">Back</button>
        <button
          :if={not statement?(@descriptor, @viewing) and asking(@descriptor, @viewing) != []}
          type="submit"
          form="question"
        >
          Next
        </button>
        <button
          :if={Descriptor.permits?(@descriptor, %{action: :complete})}
          type="button"
          phx-click="complete"
        >
          Submit
        </button>
      </p>
    </main>
    """
  end

  # One clause per field type this medium presents. A host adds a type by
  # adding a clause — there is nothing to register and nothing to tell the
  # library, because the descriptor carries the type's *name* and the options
  # it offered rather than a component to render.
  defp field(%{field: %{type: "statement"}} = assigns) do
    ~H"""
    <fieldset>
      <p>{@field.label}</p>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <button
        type="button"
        phx-click="outcome"
        phx-value-question={@field.key}
        phx-value-outcome="presented"
      >
        I have read this
      </button>
    </fieldset>
    """
  end

  defp field(%{field: %{type: type}} = assigns) when type in ["boolean", "consent"] do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <button
        type="button"
        aria-pressed={to_string(chosen?(@held, @field, "true"))}
        phx-click="hold"
        phx-value-question={@field.key}
        value="true"
      >
        Yes
      </button>
      <button
        type="button"
        aria-pressed={to_string(chosen?(@held, @field, "false"))}
        phx-click="hold"
        phx-value-question={@field.key}
        value="false"
      >
        No
      </button>
      <.decline field={@field} held={@held} />
    </fieldset>
    """
  end

  defp field(%{field: %{type: "select_one"}} = assigns) do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <button
        :for={option <- @field.options}
        type="button"
        aria-pressed={to_string(chosen?(@held, @field, option.value))}
        phx-click="hold"
        phx-value-question={@field.key}
        value={option.value}
      >
        {option.label}
      </button>
      <.decline field={@field} held={@held} />
    </fieldset>
    """
  end

  defp field(%{field: %{type: "signature"}} = assigns) do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <.errors errors={@errors} />
      <canvas id={"pad-#{@field.key}"} phx-hook="SignaturePad" data-question={@field.key} phx-update="ignore">
      </canvas>
      <p class="hint">
        Sign with a finger or a stylus. Nothing but the shape is recorded: no pressure,
        no timing, no speed.
      </p>
      <p :if={Map.has_key?(@captured, @field.key)} class="hint">
        Captured. Sign again to replace it, or press Next to record it.
      </p>
    </fieldset>
    """
  end

  defp field(assigns) do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <input type="text" name={"answers[#{@field.key}]"} value={@typed[@field.key] || @field.value} />
      <.decline field={@field} held={@held} />
    </fieldset>
    """
  end

  # A blocking question may carry neither `skipped` nor `refused`, so the
  # button is not drawn — the gate travels in the descriptor precisely so a
  # screen does not have to guess.
  defp decline(%{field: %{gate: :blocking}} = assigns) do
    ~H"""
    """
  end

  defp decline(assigns) do
    ~H"""
    <button
      type="button"
      aria-pressed={to_string(declined?(@held, @field))}
      phx-click="outcome"
      phx-value-question={@field.key}
      phx-value-outcome="refused"
    >
      I would rather not say
    </button>
    """
  end

  defp errors(assigns) do
    ~H"""
    <p :for={{message, opts} <- @errors} class="error">{interpolate(message, opts)}</p>
    """
  end

  # Errors are `{message, opts}` — exactly the shape a changeset uses — so a
  # host translates them in its own domain rather than learning ours. This is
  # the untranslated form.
  defp interpolate(message, opts) do
    Enum.reduce(opts, message, fn {key, value}, text ->
      String.replace(text, "%{#{key}}", to_string(inspect(value)))
    end)
  end

  defp recorded(socket, key, outcome) do
    moved(socket, Kiosk.Session.outcome(socket.assigns.device_ref, key, outcome))
  end

  defp error([{_key, message_and_opts} | _rest]), do: message_and_opts

  # What the screen is holding for one question, recorded as a single move. A
  # decline beats a typed value for the reason `examples/studio` gives: the
  # control is visibly chosen, and a chosen control that silently lost to a
  # stray character would be worse than either rule.
  defp record(socket, field, typed) do
    device = socket.assigns.device_ref

    case {Map.get(socket.assigns.held, field.key), Map.get(socket.assigns.ink, field.key), typed} do
      {:refused, _ink, _typed} ->
        Kiosk.Session.outcome(device, field.key, :refused)

      {{:answer, value}, _ink, _typed} ->
        Kiosk.Session.answer(device, field.key, value)

      {nil, ink, _typed} when not is_nil(ink) ->
        Kiosk.Session.sign(device, field.key, ink)

      {nil, nil, typed} when is_binary(typed) and typed != "" ->
        Kiosk.Session.answer(device, field.key, typed)

      # Nothing chosen and nothing typed. The graph is asked to record the
      # empty answer anyway, so a `:blocking` question refuses with its own
      # message rather than this screen inventing one.
      {nil, nil, _typed} ->
        Kiosk.Session.answer(device, field.key, "")
    end
  end

  # A refused move redraws the question, and the input would otherwise redraw
  # from `field.value` — what the **path** holds, not what the respondent just
  # typed. So the submitted text is kept for exactly as long as the error it
  # caused is on screen.
  #
  # Kept here rather than on every keystroke: a `phx-change` would put a round
  # trip behind each character, which is the chattiness this screen spent `M49`
  # removing. Nothing is sent that the submit did not already send.
  defp remember(socket, _key, _typed, {:ok, _descriptor}),
    do: assign(socket, typed: %{})

  defp remember(socket, _key, nil, _refused), do: socket

  defp remember(socket, key, typed, _refused),
    do: assign(socket, typed: Map.put(socket.assigns.typed, key, typed))

  # What was held belonged to the question that has just been recorded — so it
  # goes only when the recording happened.
  defp clear(socket, key, {:ok, _descriptor}) do
    assign(socket,
      held: Map.delete(socket.assigns.held, key),
      ink: Map.delete(socket.assigns.ink, key)
    )
  end

  defp clear(socket, _key, _refused), do: socket

  # Held first, then the path — the same two sources `declined?/2` reads, and
  # for the same reason. `clear/3` empties `held` once a move is accepted, so a
  # question reached again with Back has nothing held and would otherwise draw
  # as though the respondent had chosen nothing.
  defp chosen?(held, field, value) do
    case Map.get(held, field.key) do
      {:answer, ^value} -> true
      nil -> not is_nil(field.value) and to_string(field.value) == value
      _other -> false
    end
  end

  defp declined?(held, field),
    do: Map.get(held, field.key) == :refused or field.outcome == :refused

  # This medium draws **one** question: the next one the graph has not recorded.
  # That filter is why it had no Back button until `M49` — going back lands on
  # a question that *is* recorded, and rejecting it drew an empty screen.
  #
  # So when the respondent is looking at an earlier question, `viewing` names
  # it and it is drawn whatever the path says. Answering it clears `viewing`
  # through `moved/2`, and the graph reroutes from there — `flow-v1` §6.4.1 is
  # what keeps the later answers while it does.
  defp asking(descriptor, nil) do
    recorded = MapSet.new(descriptor.path, & &1.question)
    Enum.reject(descriptor.questions, &MapSet.member?(recorded, &1.key))
  end

  defp asking(descriptor, viewing) do
    Enum.filter(descriptor.questions, &(&1.key == viewing))
  end

  # A move clears `viewing`: the respondent answered the question they had gone
  # back to, so the screen returns to wherever the graph now asks.
  defp moved(socket, {:ok, descriptor}),
    do: assign(socket, descriptor: descriptor, errors: %{}, viewing: nil)

  defp moved(socket, {:reprompt, errors, descriptor}) do
    assign(socket, descriptor: descriptor, errors: Descriptor.keyed(errors))
  end

  defp moved(socket, {:error, reason}),
    do: assign(socket, errors: %{"_" => [{inspect(reason), []}]})

  # A statement's own button is its Next: it means "I have read this" and there
  # is nothing to choose beside it, so a second button would ask the respondent
  # to say the same thing twice.
  defp statement?(descriptor, viewing) do
    case asking(descriptor, viewing) do
      [%{type: "statement"} | _rest] -> true
      _other -> false
    end
  end

  # The question to go back to: the last step recorded before the one on the
  # screen. This medium shows one question at a time, so "the page" is that
  # question and nothing else.
  defp previous(nil), do: nil

  defp previous(descriptor) do
    on_screen = MapSet.new(descriptor.questions, & &1.key)

    descriptor.path
    |> Enum.take_while(&(not MapSet.member?(on_screen, &1.question)))
    |> List.last()
    |> then(fn
      nil -> nil
      step -> step.question
    end)
  end

  defp drawn(socket, device_ref) do
    {:ok, descriptor} = Kiosk.Session.descriptor(device_ref)

    assign(socket,
      device_ref: device_ref,
      descriptor: descriptor,
      errors: %{},
      done: nil,
      viewing: nil,
      held: %{},
      ink: %{},
      typed: %{},
      unavailable: nil
    )
  end
end
