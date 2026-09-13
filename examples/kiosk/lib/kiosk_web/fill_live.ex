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
  def handle_event("answer", %{"question" => key, "value" => value}, socket) do
    {:noreply, moved(socket, Kiosk.Session.answer(socket.assigns.device_ref, key, value))}
  end

  # The three outcomes this screen can send, mapped by hand. Never
  # `String.to_existing_atom/1` on what a client sends: it **raises** for a
  # string that is not already an atom, so a stale page kept open across a
  # deploy, or anything at all typed into a console, would kill the LiveView
  # mid-fill rather than be refused.
  def handle_event("outcome", %{"question" => key, "outcome" => outcome}, socket) do
    case outcome do
      "presented" -> {:noreply, recorded(socket, key, :presented)}
      "skipped" -> {:noreply, recorded(socket, key, :skipped)}
      "refused" -> {:noreply, recorded(socket, key, :refused)}
      _unknown -> {:noreply, assign(socket, errors: %{key => [{"is not an outcome", []}]})}
    end
  end

  def handle_event("sign", %{"question" => key} = payload, socket) do
    case Kiosk.Pad.capture(payload) do
      {:ok, ink} ->
        {:noreply, moved(socket, Kiosk.Session.sign(socket.assigns.device_ref, key, ink))}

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

      <.field
        :for={field <- asking(@descriptor, @viewing)}
        field={field}
        errors={Map.get(@errors, field.key, [])}
      />

      <button :if={previous(@descriptor)} type="button" phx-click="back">Back</button>

      <button
        :if={Descriptor.permits?(@descriptor, %{action: :complete})}
        type="button"
        phx-click="complete"
      >
        Submit
      </button>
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
      <button phx-click="outcome" phx-value-question={@field.key} phx-value-outcome="presented">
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
      <button phx-click="answer" phx-value-question={@field.key} value="true">Yes</button>
      <button phx-click="answer" phx-value-question={@field.key} value="false">No</button>
      <.decline field={@field} />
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
        phx-click="answer"
        phx-value-question={@field.key}
        value={option.value}
      >
        {option.label}
      </button>
      <.decline field={@field} />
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
    </fieldset>
    """
  end

  defp field(assigns) do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <form phx-submit="answer">
        <input type="hidden" name="question" value={@field.key} />
        <input type="text" name="value" value={@field.value} />
        <button type="submit">Next</button>
      </form>
      <.decline field={@field} />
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
    <button phx-click="outcome" phx-value-question={@field.key} phx-value-outcome="refused">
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
      unavailable: nil
    )
  end
end
