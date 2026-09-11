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
        record_id: nil,
        unavailable: nil
      )
      |> allow_upload(:attachment, accept: :any, max_entries: 1, auto_upload: false)

    case EhSurveys.Fill.descriptor(id, Studio.Options.for(context)) do
      {:ok, descriptor} -> {:ok, assign(socket, descriptor: descriptor)}
      {:error, reason} -> {:ok, assign(socket, descriptor: nil, unavailable: inspect(reason))}
    end
  end

  @doc false
  @impl Phoenix.LiveView
  def handle_event("answer", %{"question" => key} = params, socket) do
    {:noreply, moved(socket, answer(socket, key, Map.get(params, "value", "")))}
  end

  # The three outcomes this screen can send, mapped by hand. Never
  # `String.to_existing_atom/1` on what a client sends: it **raises** for a
  # string that is not already an atom, so a stale page kept open across a
  # deploy would kill this process mid-fill rather than be refused. Trap 90.
  def handle_event("outcome", %{"question" => key, "outcome" => outcome}, socket) do
    case outcome do
      "presented" -> {:noreply, recorded(socket, key, :presented)}
      "skipped" -> {:noreply, recorded(socket, key, :skipped)}
      "refused" -> {:noreply, recorded(socket, key, :refused)}
      _unknown -> {:noreply, assign(socket, errors: %{key => [{"is not an outcome", []}]})}
    end
  end

  def handle_event("sign", %{"question" => key} = payload, socket) do
    case Studio.Pad.capture(payload) do
      {:ok, ink} ->
        opts = Studio.Options.for(socket.assigns.context)
        {:noreply, moved(socket, EhSurveys.Fill.sign(socket.assigns.id, key, ink, opts))}

      {:error, errors} ->
        {:noreply, assign(socket, errors: Descriptor.keyed([{key, error(errors)}]))}
    end
  end

  # The file goes to the host's own store and the **reference** becomes the
  # answer. Nothing in `eh_surveys` opens, reads, moves or deletes it, and
  # ADR 0035 is why there is no behaviour here to implement.
  def handle_event("attach", %{"question" => key}, socket) do
    stored =
      consume_uploaded_entries(socket, :attachment, fn %{path: path}, entry ->
        {:ok, bytes} = File.read(path)
        {:ok, Studio.Attachments.put(bytes, entry.client_name)}
      end)

    case stored do
      [{:ok, reference}] -> {:noreply, moved(socket, answer(socket, key, reference))}
      [] -> {:noreply, assign(socket, errors: %{key => [{"choose a file first", []}]})}
      [{:error, reason}] -> {:noreply, assign(socket, errors: %{key => [{inspect(reason), []}]})}
    end
  end

  def handle_event("validate", _params, socket), do: {:noreply, socket}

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
        {:noreply, assign(socket, errors: %{"_" => [{inspect(reason), []}]})}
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

      <.field
        :for={field <- asking(@descriptor)}
        field={field}
        errors={Map.get(@errors, field.key, [])}
        uploads={@uploads}
      />

      <p :for={{message, opts} <- Map.get(@errors, "_", [])} class="error">
        {interpolate(message, opts)}
      </p>

      <button :if={Descriptor.permits?(@descriptor, %{action: :complete})} phx-click="complete">
        Submit
      </button>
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
      <button phx-click="outcome" phx-value-question={@field.key} phx-value-outcome="presented">
        I have read this
      </button>
    </fieldset>
    """
  end

  defp field(%{field: %{type: "text"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors}>
      <input type="text" name="value" value={@field.value} maxlength={@field.config["max_length"]} />
      <button type="submit">Next</button>
    </.box>
    """
  end

  defp field(%{field: %{type: "long_text"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors}>
      <textarea name="value" rows="4" maxlength={@field.config["max_length"]}>{@field.value}</textarea>
      <button type="submit">Next</button>
    </.box>
    """
  end

  defp field(%{field: %{type: "number"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors}>
      <input
        type="number"
        name="value"
        value={@field.value}
        min={@field.config["min"]}
        max={@field.config["max"]}
      />
      <button type="submit">Next</button>
    </.box>
    """
  end

  defp field(%{field: %{type: "date"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors}>
      <input
        type="date"
        name="value"
        value={@field.value}
        min={@field.config["min"]}
        max={@field.config["max"]}
      />
      <button type="submit">Next</button>
    </.box>
    """
  end

  defp field(%{field: %{type: "time"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors}>
      <input type="time" name="value" value={@field.value} />
      <button type="submit">Next</button>
    </.box>
    """
  end

  defp field(%{field: %{type: type}} = assigns) when type in ["boolean", "consent"] do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <button phx-click="answer" phx-value-question={@field.key} phx-value-value="true">Yes</button>
      <button phx-click="answer" phx-value-question={@field.key} phx-value-value="false">No</button>
      <.decline field={@field} />
    </fieldset>
    """
  end

  defp field(%{field: %{type: "select_one"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors}>
      <label :for={option <- @field.options}>
        <input type="radio" name="value" value={option.value} checked={@field.value == option.value} />
        {option.label}
      </label>
      <button type="submit">Next</button>
    </.box>
    """
  end

  defp field(%{field: %{type: "select_many"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors}>
      <label :for={option <- @field.options}>
        <input
          type="checkbox"
          name="value[]"
          value={option.value}
          checked={option.value in (@field.value || [])}
        />
        {option.label}
      </label>
      <p :if={@field.config["min_selected"]} class="hint">
        At least {@field.config["min_selected"]}.
      </p>
      <button type="submit">Next</button>
    </.box>
    """
  end

  # The range is the author's and reaches here only through `config` — a screen
  # hardcoding 1..5 would be wrong for this definition, which is 0..10.
  defp field(%{field: %{type: "scale"}} = assigns) do
    assigns = assign(assigns, :points, assigns.field.config["min"]..assigns.field.config["max"])

    ~H"""
    <.box field={@field} errors={@errors}>
      <span class="hint">{@field.config["min_label"]}</span>
      <label :for={point <- @points}>
        <input type="radio" name="value" value={point} checked={@field.value == point} />
        {point}
      </label>
      <span class="hint">{@field.config["max_label"]}</span>
      <button type="submit">Next</button>
    </.box>
    """
  end

  # The rows are what was asked and the columns are what may be chosen. Only
  # the columns are in `options`; the rows are in `config`, which is the whole
  # of why `M39` happened.
  defp field(%{field: %{type: "grid"}} = assigns) do
    ~H"""
    <.box field={@field} errors={@errors}>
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
                name={"value[#{row["value"]}]"}
                value={column.value}
                checked={get_in(@field.value || %{}, [row["value"]]) == column.value}
              />
            </td>
          </tr>
        </tbody>
      </table>
      <button type="submit">Next</button>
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
    <.box field={@field} errors={@errors}>
      <ol class="ranking">
        <li :for={place <- @places}>
          <select name="value[]">
            <option value="">—</option>
            <option :for={option <- @field.options} value={option.value}>{option.label}</option>
          </select>
        </li>
      </ol>
      <button type="submit">Next</button>
    </.box>
    """
  end

  defp field(%{field: %{type: "attachment"}} = assigns) do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <form id={"attach-#{@field.key}"} phx-submit="attach" phx-change="validate">
        <input type="hidden" name="question" value={@field.key} />
        <.live_file_input upload={@uploads.attachment} />
        <button type="submit">Attach</button>
      </form>
      <.decline field={@field} />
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
    </fieldset>
    """
  end

  # ── The shared chrome, which is markup and not contract ────────────────────

  defp box(assigns) do
    ~H"""
    <fieldset>
      <legend>{@field.label}</legend>
      <p :if={@field.hint} class="hint">{@field.hint}</p>
      <.errors errors={@errors} />
      <form id={"answer-#{@field.key}"} phx-submit="answer">
        <input type="hidden" name="question" value={@field.key} />
        {render_slot(@inner_block)}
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
  # host translates them in its own domain rather than learning ours.
  defp interpolate(message, opts) do
    Enum.reduce(opts, message, fn {key, value}, text ->
      String.replace(text, "%{#{key}}", to_string(inspect(value)))
    end)
  end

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

  defp asking(descriptor) do
    recorded = MapSet.new(descriptor.path, & &1.question)
    Enum.reject(descriptor.questions, &MapSet.member?(recorded, &1.key))
  end

  defp moved(socket, {:ok, descriptor}), do: assign(socket, descriptor: descriptor, errors: %{})

  defp moved(socket, {:error, {:reprompt, errors}}),
    do: assign(socket, errors: Descriptor.keyed(errors))

  defp moved(socket, {:error, reason}),
    do: assign(socket, errors: %{"_" => [{inspect(reason), []}]})
end
