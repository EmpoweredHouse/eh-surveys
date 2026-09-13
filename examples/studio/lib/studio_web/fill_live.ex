defmodule StudioWeb.FillLive do
  @moduledoc """
  Fifteen field types drawn from `EhSurveys.Descriptor` and from nothing else.

  `examples/kiosk` has four clauses and a fallback to `<input type="text">`,
  which is how six of the library's types stayed unexercised across four
  examples that all appeared to render them. This file has **fifteen clauses
  and no fallback**: a type this screen does not know raises rather than
  quietly appearing as a text box, and `M37`'s third criterion is that absence.
  The second counts the clauses against
  `packages/eh_surveys/lib/eh_surveys/field_type/` at test time, so a
  sixteenth type makes this example red without anybody remembering.

  ## Three of these could not be drawn at all until `M39`

  `grid`, `scale` and — correctly — `ranking` need the type's own declaration,
  and `EhSurveys.Descriptor.Field` carried none: a grid's `options` are its
  **columns**, so its rows reached no renderer; a scale kept its range in
  `config`, so `1..5` and `0..10` described one field; a ranking with `top_n`
  set invited an answer `cast/2` would refuse. Every `@field.config` read below
  is a member `M39` added, and ADR 0036 is why.

  ## It reads the descriptor and never the definition

  Which question is being asked is the graph's answer, recomputed from the
  answers every time, so a respondent who goes back and changes a branching
  answer reroutes with nothing to invalidate. No cursor is held here.

  ## The markup is this example's opinion

  `docs/design.md` §4 promises a contract of data — no markup, no CSS classes,
  no framework assumptions — so every tag, class and `phx-` attribute below is
  this example's and none of it comes from the library. Copy it and change all
  of it.
  """

  use Phoenix.LiveView, layout: false

  alias EhSurveys.Descriptor

  @doc false
  @impl Phoenix.LiveView
  def mount(%{"id" => id}, _session, socket) do
    context = Studio.Access.respondent("subject_from_the_host")

    socket =
      socket
      |> assign(
        id: id,
        context: context,
        errors: %{},
        done: nil,
        ink: %{},
        entered: %{},
        declined: MapSet.new(),
        record_id: nil,
        unavailable: nil,
        viewing: nil
      )
      |> allow_upload(:attachment, accept: :any, max_entries: 1, auto_upload: false)

    case EhSurveys.Fill.descriptor(id, Studio.Options.for(context)) do
      {:ok, descriptor} -> {:ok, assign(socket, descriptor: descriptor)}
      {:error, reason} -> {:ok, assign(socket, descriptor: nil, unavailable: reason(reason))}
    end
  end

  @doc false
  @impl Phoenix.LiveView
  # One page, one submit. A section **is** a page (`EhSurveys.Section`), so the
  # screen records every answer on it in the order the page asks them and then
  # draws whatever the graph asks next.
  #
  # The library still records them one at a time — `EhSurveys.Fill.answer/4` is
  # one move — and that is not a detail this screen hides: a blank field is
  # left unanswered rather than answered with nothing, and the first refusal
  # stops the page so the respondent sees which question was refused.
  def handle_event("page", params, socket) do
    given = Map.get(params, "answers", %{})
    before = asking(socket.assigns.descriptor)
    viewing = socket.assigns.viewing

    result =
      socket.assigns.descriptor
      |> asking()
      |> Enum.reduce_while({:ok, socket.assigns.descriptor}, fn field, {:ok, carried} ->
        case record(socket, field, Map.get(given, field.key)) do
          # A field with nothing to record keeps the descriptor the previous one
          # produced. Putting `socket.assigns.descriptor` back here would throw
          # away every move the page had just made whenever its **last** field
          # was the one left blank — which is exactly what an unsigned page is.
          :skip -> {:cont, {:ok, carried}}
          {:ok, descriptor} -> {:cont, {:ok, descriptor}}
          # The refusal stops the page, and the descriptor the accepted fields
          # already produced travels with it. Those moves are in the store
          # whatever this screen draws next, so redrawing the descriptor the
          # submit started from would show the respondent a page where the
          # answers that *were* recorded look as though they were not.
          {:error, reason} -> {:halt, {:refused, carried, reason}}
        end
      end)

    {:noreply, socket |> moved(result) |> returned(viewing, result) |> nudge(before)}
  end

  # A decline is a **choice on the page**, held here and recorded by the page's
  # submit — which is exactly what `"sign"` below does with ink, for the reason
  # it gives in the same words: the graph is still asking an earlier question,
  # so writing now records out of the order the graph asks.
  #
  # Writing on click cost three defects and they were all this one fact.
  # Pressing it moved the page whenever it completed the page, which nothing
  # else on the page can do. The button could show no state, because the state
  # was in the store rather than here. And a second press could not undo a move
  # that nothing can un-record. Held here, the toggle is free and the page moves
  # only when the respondent presses Continue.
  def handle_event("outcome", %{"question" => key, "outcome" => "refused"}, socket) do
    declined = socket.assigns.declined

    toggled =
      if MapSet.member?(declined, key),
        do: MapSet.delete(declined, key),
        else: MapSet.put(declined, key)

    {:noreply, assign(socket, declined: toggled, errors: %{})}
  end

  # The other two outcomes this screen can send, mapped by hand. Never
  # `String.to_existing_atom/1` on what a client sends: it **raises** for a
  # string that is not already an atom, so a stale page kept open across a
  # deploy would kill this process mid-fill rather than be refused. Trap 90.
  def handle_event("outcome", %{"question" => key, "outcome" => outcome}, socket) do
    case outcome do
      "presented" -> {:noreply, recorded(socket, key, :presented)}
      "skipped" -> {:noreply, recorded(socket, key, :skipped)}
      _unknown -> {:noreply, assign(socket, errors: %{key => [{"is not an outcome", []}]})}
    end
  end

  # The pad pushes on every pointer-up, which is **before** the page it is on
  # has been submitted — so the graph is still asking an earlier question and
  # `Fill.sign/4` would be refused with "has not been presented". The ink is
  # held here and recorded by the page's submit, in the order the graph asks,
  # like every other field.
  #
  # Reduction still happens once, on the way in (`Studio.Pad.capture/1`), and
  # never again: encoding one set of points and storing another invalidates the
  # record (`spec/canon-v1.md` §6.7.6).
  def handle_event("sign", %{"question" => key} = payload, socket) do
    case Studio.Pad.capture(payload) do
      {:ok, ink} ->
        {:noreply, assign(socket, ink: Map.put(socket.assigns.ink, key, ink), errors: %{})}

      {:error, errors} ->
        {:noreply, assign(socket, errors: Descriptor.keyed([{key, error(errors)}]))}
    end
  end

  # The form has sent a change event on every keystroke since `M37` and this
  # threw it away — so any other event redrew the page from `field.value`, which
  # is what the **path** holds, and every box the respondent had typed into went
  # blank. Pressing one decline cleared the whole page.
  #
  # Keeping the params costs no traffic at all: they were already on the wire
  # and were being dropped on arrival.
  def handle_event("validate", params, socket) do
    {:noreply, assign(socket, entered: page_answers(socket, params))}
  end

  # Back is a **read**. `EhSurveys.Fill.page_at/3` recomputes which questions
  # the earlier page holds and writes nothing, so the fill is exactly where it
  # was — which is why this screen has to remember what it is showing rather
  # than ask the library where the respondent is. `docs/adr/0038`.
  def handle_event("back", _params, socket) do
    case previous(socket.assigns.descriptor) do
      nil ->
        {:noreply, socket}

      key ->
        opts = Studio.Options.for(socket.assigns.context)

        case EhSurveys.Fill.page_at(socket.assigns.id, key, opts) do
          {:ok, descriptor} ->
            {:noreply, assign(socket, descriptor: descriptor, viewing: key, errors: %{})}

          {:error, reason} ->
            {:noreply, refused(socket, reason)}
        end
    end
  end

  def handle_event("complete", _params, socket) do
    # The record's identifier is its own and is **not** the draft's: the draft
    # is deleted at completion, so a record identified by it would be a record
    # nobody can find. The library mints neither, which is `Studio.Ids`.
    record_id = Studio.Ids.mint()

    opts =
      socket.assigns.context
      |> Studio.Options.for()
      |> Keyword.put(:id, record_id)
      |> Keyword.put(:signer_role, "subject")

    case EhSurveys.Fill.complete(socket.assigns.id, opts) do
      {:ok, record} ->
        {:noreply,
         assign(socket, record_id: record_id, done: EhSurveys.Submission.digest(record))}

      {:error, reason} ->
        {:noreply, refused(socket, reason)}
    end
  end

  @doc false
  @impl Phoenix.LiveView
  # The guards matter: `assigns` carries every key on every render, so a clause
  # matching `%{unavailable: reason}` alone would match when it is `nil` and
  # this screen would never draw a question. Trap 91.
  def render(%{unavailable: reason} = assigns) when not is_nil(reason) do
    ~H"""
    <main>
      <h1>This fill is not available</h1>
      <p class="error">{@unavailable}</p>
    </main>
    """
  end

  def render(%{done: digest} = assigns) when not is_nil(digest) do
    ~H"""
    <main>
      <h1>Recorded</h1>
      <p>Your answers have been sealed.</p>
      <p class="hint"><code>{@done}</code></p>
      <p><.link navigate={"/records/" <> @record_id}>Check this record</.link></p>
    </main>
    """
  end

  def render(assigns) do
    ~H"""
    <main>
      <h1>{@descriptor.definition.slug}</h1>
      <p class="hint">
        {@descriptor.progress.recorded} of about {@descriptor.progress.questions}
      </p>

      <section :if={@descriptor.section}>
        <h2>{@descriptor.section.title}</h2>
        <p class="hint">{@descriptor.section.description}</p>
      </section>

      <p :if={@viewing} class="hint">
        You are looking at a page you have already answered. Changing something
        here takes you back to where you had got to.
      </p>

      <form id="page" phx-submit="page" phx-change="validate">
        <.field
          :for={field <- asking(@descriptor)}
          field={field}
          errors={Map.get(@errors, field.key, [])}
          uploads={@uploads}
          captured={Map.has_key?(@ink, field.key)}
          declined={@declined}
          value={entered(@entered, field)}
        />

        <p :for={{message, opts} <- Map.get(@errors, "_", [])} class="error">
          {interpolate(message, opts)}
        </p>

        <p :if={complete?(@descriptor)} class="hint">
          Every question has been answered. Nothing is stored as a record until you
          submit — reaching the end of a form is not consent to seal it.
        </p>
        <p class="actions">
          <button :if={previous(@descriptor)} type="button" phx-click="back">Back</button>
          <button :if={not complete?(@descriptor)} type="submit">Continue</button>
          <button :if={complete?(@descriptor)} type="button" phx-click="complete">
            Submit the form
          </button>
        </p>
      </form>
    </main>
    """
  end

  # ── One clause per field type, and no clause for anything else ─────────────
  #
  # There is deliberately no catch-all. A type this screen does not know raises
  # `FunctionClauseError`, which is loud, local and immediately fixable — as
  # against a text box, which is silent and ships.

  defp field(%{field: %{type: "statement"}} = assigns) do
    ~H"""
    <fieldset>
      <p>{@field.label}</p>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <p class="hint">
        Continuing records that this was shown to you — it is a node on the path, not a
        heading.
      </p>
    </fieldset>
    """
  end

  defp field(%{field: %{type: "text"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors} declined={@declined}>
      <input
        type="text"
        name={"answers[#{@field.key}]"}
        value={@value}
        maxlength={@field.config["max_length"]}
      />
    </.box>
    """
  end

  defp field(%{field: %{type: "long_text"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors} declined={@declined}>
      <textarea name={"answers[#{@field.key}]"} rows="4" maxlength={@field.config["max_length"]}>{@value}</textarea>
    </.box>
    """
  end

  defp field(%{field: %{type: "number"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors} declined={@declined}>
      <input
        type="number"
        name={"answers[#{@field.key}]"}
        value={@value}
        min={@field.config["min"]}
        max={@field.config["max"]}
      />
    </.box>
    """
  end

  defp field(%{field: %{type: "date"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors} declined={@declined}>
      <input
        type="date"
        name={"answers[#{@field.key}]"}
        value={@value}
        min={@field.config["min"]}
        max={@field.config["max"]}
      />
    </.box>
    """
  end

  defp field(%{field: %{type: "time"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors} declined={@declined}>
      <input type="time" name={"answers[#{@field.key}]"} value={@value} />
    </.box>
    """
  end

  defp field(%{field: %{type: type}} = assigns) when type in ["boolean", "consent"] do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <label>
        <input type="radio" name={"answers[#{@field.key}]"} value="true" checked={to_string(@value) == "true"} />
        Yes
      </label>
      <label>
        <input type="radio" name={"answers[#{@field.key}]"} value="false" checked={to_string(@value) == "false"} />
        No
      </label>
      <.decline field={@field} declined={@declined} />
    </fieldset>
    """
  end

  defp field(%{field: %{type: "select_one"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors} declined={@declined}>
      <label :for={option <- @field.options}>
        <input
          type="radio"
          name={"answers[#{@field.key}]"}
          value={option.value}
          checked={to_string(@value) == to_string(option.value)}
        />
        {option.label}
      </label>
    </.box>
    """
  end

  defp field(%{field: %{type: "select_many"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors} declined={@declined}>
      <label :for={option <- @field.options}>
        <input
          type="checkbox"
          name={"answers[#{@field.key}][]"}
          value={option.value}
          checked={to_string(option.value) in Enum.map(@value || [], &to_string/1)}
        />
        {option.label}
      </label>
      <p :if={@field.config["min_selected"]} class="hint">
        At least {@field.config["min_selected"]}.
      </p>
    </.box>
    """
  end

  # The range is the author's and reaches here only through `config` — a screen
  # hardcoding 1..5 would be wrong for this definition, which is 0..10.
  defp field(%{field: %{type: "scale"}} = assigns) do
    assigns = assign(assigns, :points, assigns.field.config["min"]..assigns.field.config["max"])

    ~H"""
    <.box field={@field} errors={@errors} declined={@declined}>
      <span class="hint">{@field.config["min_label"]}</span>
      <label :for={point <- @points}>
        <input
          type="radio"
          name={"answers[#{@field.key}]"}
          value={point}
          checked={to_string(@value) == to_string(point)}
        />
        {point}
      </label>
      <span class="hint">{@field.config["max_label"]}</span>
    </.box>
    """
  end

  # The rows are what was asked and the columns are what may be chosen. Only
  # the columns are in `options`; the rows are in `config`, which is the whole
  # of why `M39` happened.
  defp field(%{field: %{type: "grid"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors} declined={@declined}>
      <table>
        <thead>
          <tr>
            <th></th>
            <th :for={column <- @field.options}>{column.label}</th>
          </tr>
        </thead>
        <tbody>
          <tr :for={row <- @field.config["rows"]}>
            <th>{row["label"]}</th>
            <td :for={column <- @field.options}>
              <input
                type="radio"
                name={"answers[#{@field.key}][#{row["value"]}]"}
                value={column.value}
                checked={
                  to_string(get_in(@value || %{}, [row["value"]])) == to_string(column.value)
                }
              />
            </td>
          </tr>
        </tbody>
      </table>
    </.box>
    """
  end

  # `top_n` says how many entries `cast/2` will accept. A screen that asked for
  # all four would collect an answer the library refuses, every time.
  defp field(%{field: %{type: "ranking"}} = assigns) do
    assigns =
      assign(
        assigns,
        :places,
        1..(assigns.field.config["top_n"] || length(assigns.field.options))
      )

    ~H"""
    <.box field={@field} errors={@errors} declined={@declined}>
      <ol class="ranking">
        <li :for={place <- @places}>
          <select name={"answers[#{@field.key}][]"}>
            <option value="">—</option>
            <option :for={option <- @field.options} value={option.value}>{option.label}</option>
          </select>
        </li>
      </ol>
    </.box>
    """
  end

  defp field(%{field: %{type: "attachment"}} = assigns) do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <.live_file_input upload={@uploads.attachment} />
      <p class="hint">
        The file goes to this host's own store on Continue; the record keeps the
        reference it hands back.
      </p>
      <.decline field={@field} declined={@declined} />
    </fieldset>
    """
  end

  defp field(%{field: %{type: "signature"}} = assigns) do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <.errors errors={@errors} />
      <canvas
        id={"pad-#{@field.key}"}
        phx-hook="SignaturePad"
        data-question={@field.key}
        phx-update="ignore"
      >
      </canvas>
      <p class="hint">
        Sign with a finger or a stylus. Nothing but the shape is recorded: no pressure,
        no timing, no speed.
      </p>
      <p :if={@captured} class="hint"><strong>Signature captured.</strong> Continue to record it.</p>
    </fieldset>
    """
  end

  # ── The shared chrome, which is markup and not contract ────────────────────

  # No form and no button of its own: a field belongs to the page it is on, and
  # the page has one submit at the bottom. `examples/kiosk` gives each question
  # its own form because a kiosk asks one question at a time; a page of nine
  # with nine "Next" buttons says something untrue about what they do.
  defp box(assigns) do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      {render_slot(@inner_block)}
      <.decline field={@field} declined={@declined} />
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

  # `type="button"`, and it is not decoration. This renders **inside**
  # `form#page`, and a `<button>` in a form with no `type` is a submit button —
  # so every decline also submitted the page, which moved nothing because the
  # page's other questions were still blank, and `nudge/2` then reported the
  # first unrecorded question. A respondent declining the fourth question saw
  # "needs an answer" appear on the first.
  #
  # `Phoenix.LiveViewTest` does not reproduce it: `render_click/1` sends the
  # `phx-click` event and does not submit the enclosing form, so this file's
  # tests were green while the screen misbehaved. Same family as trap 110, and
  # found the same way — by opening the page.
  defp decline(assigns) do
    ~H"""
    <button
      type="button"
      aria-pressed={to_string(declined?(@declined, @field))}
      phx-click="outcome"
      phx-value-question={@field.key}
      phx-value-outcome="refused"
    >
      I would rather not say
    </button>
    """
  end

  # Pressed means **declined**, from either source: what this page is holding
  # and has not submitted, or what the path already records. Reading only the
  # first would let the button say "not declined" about a question the record
  # says was — reachable by going back to a submitted page and releasing it,
  # which changes nothing because a recorded step cannot be un-recorded. The
  # way to change a recorded refusal is to answer the question, which the field
  # still allows and `record/3` still prefers.
  defp declined?(declined, field),
    do: MapSet.member?(declined, field.key) or field.outcome == :refused

  # A checkbox group with nothing ticked sends **nothing**, so its key is simply
  # missing from the change event — and a missing key falls through to what the
  # path recorded, which would re-tick a selection the respondent had just
  # cleared. Every multi-valued question on the page is therefore given an
  # explicit empty list unless the event named it.
  #
  # Verified in a browser — tick, untick, then any other event, and the box
  # stays clear — and **not** by a test, because `Phoenix.LiveViewTest`'s
  # `form/3` builds its params from the rendered markup and merges the given
  # ones into them. It cannot express a browser omitting a key, which is the
  # whole of what this guards. Trap 110's lesson in a third costume.
  defp page_answers(socket, params) do
    given = Map.get(params, "answers", %{})

    socket.assigns.descriptor
    |> asking()
    |> Enum.filter(&(&1.type == "select_many"))
    |> Enum.reduce(given, fn field, answers ->
      Map.put_new(answers, field.key, [])
    end)
  end

  # What the respondent typed if they have typed, and what the path recorded if
  # they have not. `entered` is emptied by a move, so a page reached again with
  # Back reads from the path as it should.
  #
  # A **present** key wins even when it is empty, which is what lets somebody
  # clear a box and have it stay cleared. A checkbox group sends nothing at all
  # when every box is unticked, so `page_answers/2` puts an empty list there
  # rather than letting it fall through to the recorded selection and re-tick
  # what the respondent had just cleared.
  defp entered(entered, field), do: Map.get(entered, field.key, field.value)

  defp errors(assigns) do
    ~H"""
    <p :for={{message, opts} <- @errors} class="error">{interpolate(message, opts)}</p>
    """
  end

  # Errors are `{message, opts}` — exactly the shape a changeset uses — so a
  # host translates them in its own domain rather than learning ours.
  defp interpolate(message, opts) do
    Enum.reduce(opts, message, fn {key, value}, text ->
      String.replace(text, "%{#{key}}", to_string(inspect(value)))
    end)
  end

  # A statement solicits nothing and is recorded as presented; everything else
  # is answered if the respondent put something in, and left alone if they did
  # not. `signature` and `attachment` have their own controls and are not part
  # of the page's submit.
  # A decline the page is holding wins over anything typed into the same
  # question. The button is visibly pressed, and a pressed button that silently
  # lost to a stray character would be worse than either rule — pressing it
  # again releases it, so giving an answer instead is the same gesture that got
  # the respondent here.
  #
  # It is checked before the type clauses rather than after, because a declined
  # `signature` has no ink and a declined `attachment` has no upload: both would
  # otherwise reach `:skip` and record nothing at all.
  defp record(socket, field, given) do
    if MapSet.member?(socket.assigns.declined, field.key) do
      EhSurveys.Fill.outcome(
        socket.assigns.id,
        field.key,
        :refused,
        Studio.Options.for(socket.assigns.context)
      )
    else
      record_value(socket, field, given)
    end
  end

  defp record_value(socket, %{type: "signature"} = field, _given) do
    case Map.get(socket.assigns.ink, field.key) do
      nil ->
        :skip

      ink ->
        EhSurveys.Fill.sign(
          socket.assigns.id,
          field.key,
          ink,
          Studio.Options.for(socket.assigns.context)
        )
    end
  end

  # The file is the host's and the **reference** is the answer. Nothing in
  # `eh_surveys` opens, reads, moves or deletes it — ADR 0035 — so this is the
  # one field whose value the screen mints rather than reads.
  defp record_value(socket, %{type: "attachment"} = field, _given) do
    stored =
      consume_uploaded_entries(socket, :attachment, fn %{path: path}, entry ->
        {:ok, bytes} = File.read(path)
        {:ok, Studio.Attachments.put(bytes, entry.client_name)}
      end)

    case stored do
      [{:ok, reference}] -> answer(socket, field.key, reference)
      [] -> :skip
      [{:error, reason}] -> {:error, {:validation, [{field.key, {inspect(reason), []}}]}}
    end
  end

  defp record_value(socket, %{type: "statement"} = field, _given) do
    opts = Studio.Options.for(socket.assigns.context)
    EhSurveys.Fill.outcome(socket.assigns.id, field.key, :presented, opts)
  end

  defp record_value(_socket, _field, nil), do: :skip
  defp record_value(_socket, _field, ""), do: :skip
  defp record_value(_socket, _field, []), do: :skip

  defp record_value(socket, field, given), do: answer(socket, field.key, given)

  defp answer(socket, key, value) do
    EhSurveys.Fill.answer(
      socket.assigns.id,
      key,
      value,
      Studio.Options.for(socket.assigns.context)
    )
  end

  defp recorded(socket, key, outcome) do
    opts = Studio.Options.for(socket.assigns.context)
    moved(socket, EhSurveys.Fill.outcome(socket.assigns.id, key, outcome, opts))
  end

  defp error([{_key, message_and_opts} | _rest]), do: message_and_opts

  # A page whose submit moved nothing looks like a dead button. It is not: the
  # graph is still asking a question this page left blank, and an unanswered
  # question is **not** the same as one somebody declined — recording `skipped`
  # on their behalf would put a choice in the record that nobody made. So the
  # screen says which question is holding it, and offers the two ways past.
  defp nudge(%{assigns: %{descriptor: nil}} = socket, _before), do: socket

  defp nudge(socket, before) do
    now = asking(socket.assigns.descriptor)
    keys = fn fields -> Enum.map(fields, & &1.key) end

    still_here? =
      keys.(before) == keys.(now) and map_size(socket.assigns.errors) == 0 and
        not complete?(socket.assigns.descriptor)

    if still_here? do
      recorded = MapSet.new(socket.assigns.descriptor.path, & &1.question)

      case Enum.find(now, &(not MapSet.member?(recorded, &1.key))) do
        nil -> socket
        field -> assign(socket, errors: %{field.key => [{message_for(field), []}]})
      end
    else
      socket
    end
  end

  defp message_for(%{gate: :blocking}), do: "needs an answer before the form can go on"

  defp message_for(_field),
    do: "needs an answer, or choose \"I would rather not say\""

  # Every question on the page, answered or not — `EhSurveys.Descriptor` returns
  # the page rather than the next unanswered question, and hiding the answered
  # ones was this screen's own idea. A respondent may change an answer they have
  # already given: `EhSurveys.Fill.answer/4` accepts a key already on the path
  # and the graph reroutes from it, which is what `flow-v1` §6.4.1 keeps the
  # retained answers for.
  defp asking(descriptor), do: descriptor.questions

  # The node to go back to: the last step recorded **before** the page on the
  # screen. `path` is in traversal order and a page's own members are
  # contiguous in it, so everything up to the first member of this page is what
  # came earlier, and its last step is the page before.
  #
  # It is computed from the descriptor rather than tracked, which is what makes
  # it work the same on a back view as on the live page: a back view carries
  # the fill's real path and the earlier page's questions, so the same
  # `take_while` walks one page further back each time.
  defp previous(descriptor) do
    on_page = MapSet.new(descriptor.questions, & &1.key)

    descriptor.path
    |> Enum.take_while(&(not MapSet.member?(on_page, &1.question)))
    |> List.last()
    |> then(fn
      nil -> nil
      step -> step.question
    end)
  end

  # `declined` is the page's unsubmitted intent, so a move empties it: what the
  # page was holding has just been recorded, and a set that survived would
  # outlive the page it belonged to. `declined?/2` then reads the **path** for
  # anything already recorded, which is what keeps the button from claiming a
  # question was not declined while the record says it was.
  defp moved(socket, {:ok, descriptor}),
    do:
      assign(socket,
        descriptor: descriptor,
        errors: %{},
        viewing: nil,
        declined: MapSet.new(),
        entered: %{}
      )

  # A refused page redraws from what the accepted fields produced, and the
  # error is then shown against the page the store actually holds.
  defp moved(socket, {:refused, carried, reason}),
    do: socket |> assign(descriptor: carried) |> moved({:error, reason})

  defp moved(socket, {:error, {:reprompt, errors}}),
    do: assign(socket, errors: Descriptor.keyed(errors))

  defp moved(socket, {:error, reason}), do: refused(socket, reason)

  # A fill that is gone is **gone**: every control on this page acts on a draft
  # the store no longer holds, so the screen stops drawing them and says what
  # happened instead of showing `:not_found` beside a Submit button that cannot
  # work. A respondent met exactly that after the example's schema was
  # reinstalled under an open page, which is what `Studio.Schema.install/1`
  # does on every `mix demo` and every test run.
  #
  # Anything else is a refusal the page can still be used after, so it stays an
  # error on the page — put through `reason/1`, because an atom is not a
  # sentence and this screen is read by the person answering.
  defp refused(socket, reason) do
    if gone?(reason) do
      assign(socket, descriptor: nil, unavailable: reason(reason))
    else
      assign(socket, errors: %{"_" => [{reason(reason), []}]})
    end
  end

  defp gone?(:not_found), do: true
  defp gone?({:not_found, _what}), do: true
  defp gone?(_reason), do: false

  defp reason(:not_found) do
    "This fill is no longer in the store: it has expired, been completed, or been " <>
      "cleared away. Open a new fill to start again."
  end

  defp reason({:unauthorized, _refusal}) do
    "This fill is not yours to continue."
  end

  defp reason(other), do: inspect(other)

  # Submitting an earlier page takes the respondent back to where the fill is —
  # and the read is unconditional, because a page whose every field was left
  # blank records nothing and the reduce then carries the **back view** out as
  # its result. Trusting that descriptor would leave them on the earlier page
  # with `viewing` already cleared: no notice saying where they are, and no
  # move left that would take them forward.
  #
  # The draft never went anywhere while they were looking, so this is a read of
  # where they always were rather than a correction.
  # A fill that has gone leaves no descriptor, so the rest of the submit
  # pipeline has nothing to read. Both steps after `moved/2` stand down rather
  # than raising on it — which is how the test for the gone fill found them.
  defp returned(%{assigns: %{descriptor: nil}} = socket, _viewing, _result), do: socket

  defp returned(socket, nil, _result), do: socket

  defp returned(socket, viewing, {:ok, _descriptor}) do
    case EhSurveys.Fill.descriptor(socket.assigns.id, Studio.Options.for(socket.assigns.context)) do
      {:ok, descriptor} ->
        assign(socket, descriptor: descriptor, viewing: nil)

      # `moved/2` has already cleared `viewing`, so a read that fails here
      # would leave the screen exactly where the defect above put it: an
      # earlier page that no longer admits it is one. Put it back with the
      # error, and the next submit tries the return again.
      {:error, reason} ->
        assign(socket, errors: %{"_" => [{inspect(reason), []}]}, viewing: viewing)
    end
  end

  # A refusal keeps them where they are, still looking at the earlier page, so
  # that the question that was refused is the one in front of them.
  defp returned(socket, viewing, _refused), do: assign(socket, viewing: viewing)

  defp complete?(descriptor), do: Descriptor.permits?(descriptor, %{action: :complete})
end
