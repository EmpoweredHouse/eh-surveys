defmodule StudioWeb.BuildLive do
  @moduledoc """
  The builder, and it posts over HTTP on purpose.

  `EhSurveys.Authoring.Params`' moduledoc makes a claim nothing in this
  repository executed:

  > A definition posted and then read back carries the same two members, so a
  > builder edits what it was given.

  That is a claim about a **decoded body** — about the decoder, the encoder and
  the store agreeing — so a builder holding structs would cover the same
  screens and prove nothing. This one posts to `EhSurveys.Web.Router`, reads
  the definition back through the same router, and shows the two side by side.

  It is also where publication's refusals are **caused** rather than described:
  `:signed` without a blocking signature, a guard naming a question that is not
  there, and a warning that comes back without blocking.
  """

  use Phoenix.LiveView, layout: false

  @doc false
  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(reset(socket), refusal: nil, assurance: "signed")}
  end

  @doc false
  @impl Phoenix.LiveView
  # `phx-value-level` and not `phx-value-value`: LiveView overwrites the `value`
  # key of the payload with the element's own, so on a `<button>` that name is
  # always the empty string. Trap 110, and `examples/kiosk` shipped it for two
  # milestones.
  def handle_event("level", %{"level" => level}, socket) do
    if Studio.Catalogue.level?(level) do
      {:noreply, assign(socket, assurance: level, refusal: nil)}
    else
      {:noreply, assign(socket, refusal: %{"error" => "not a level", "given" => level})}
    end
  end

  def handle_event("create", _params, socket) do
    body =
      socket.assigns.assurance
      |> Studio.Catalogue.create()
      |> Map.put("version", socket.assigns.next)

    case Studio.Client.post("/definitions", body) do
      {201, created} ->
        {:noreply, assign(socket, sent: body, posted: created, read_back: nil, refusal: nil)}

      {_status, refusal} ->
        {:noreply, assign(socket, refusal: refusal)}
    end
  end

  def handle_event("read_back", _params, socket) do
    slug = Studio.Catalogue.slug()

    case Studio.Client.get("/definitions/#{slug}/#{socket.assigns.next}") do
      {200, definition} -> {:noreply, assign(socket, read_back: definition, refusal: nil)}
      {_status, refusal} -> {:noreply, assign(socket, refusal: refusal)}
    end
  end

  def handle_event("publish", _params, socket) do
    slug = Studio.Catalogue.slug()

    case Studio.Client.post("/definitions/#{slug}/#{socket.assigns.next}/publish", %{}) do
      {200, answered} ->
        socket =
          socket
          |> assign(published: answered["definition"], warnings: answered["warnings"] || [])
          |> assign(refusal: nil)

        {:noreply, reset(socket, keep: true)}

      {_status, refusal} ->
        {:noreply, assign(socket, refusal: refusal)}
    end
  end

  def handle_event("fill", _params, socket) do
    id = Studio.Ids.mint()
    opts = Studio.Options.for(Studio.Access.respondent("subject_from_the_host"))

    case EhSurveys.Fill.open(
           Studio.Catalogue.slug(),
           Keyword.merge(opts, id: id, ttl: {:hours, 4})
         ) do
      {:ok, _descriptor} -> {:noreply, push_navigate(socket, to: "/fill/" <> id)}
      {:error, reason} -> {:noreply, assign(socket, refusal: reason)}
    end
  end

  # Which version this screen is working on: the one after whatever is
  # published, because **a published definition is immutable** and a change is
  # a new version. A builder that always posted version 1 would work once, on
  # an empty database, and conflict for ever after — which is the library
  # telling the truth and the screen not listening.
  defp reset(socket, opts \\ []) do
    slug = Studio.Catalogue.slug()

    {live, next} =
      case Studio.Client.get("/definitions/#{slug}") do
        {200, definition} -> {definition, definition["version"] + 1}
        {_status, _body} -> {nil, 1}
      end

    socket
    |> assign(slug: slug, live: live, next: next, sent: nil, posted: nil, read_back: nil)
    |> assign_new(:published, fn -> nil end)
    |> assign_new(:warnings, fn -> [] end)
    |> then(fn socket ->
      if opts[:keep], do: socket, else: assign(socket, published: nil, warnings: [])
    end)
  end

  @doc false
  @impl Phoenix.LiveView
  def render(assigns) do
    assigns = assign(assigns, :profile, profile(assigns.assurance))

    ~H"""
    <main>
      <h1>Studio</h1>
      <p class="hint">
        A form with every field type this library ships: fill one in, sign it, and check
        the record afterwards.
      </p>

      <fieldset>
        <legend>Fill in the form</legend>
        <p :if={@live}>
          <code>{@live["slug"]}</code>
          is published at version {@live["version"]} and ready to answer.
        </p>
        <button type="button" phx-click="fill" disabled={is_nil(@live)}>Open a fill</button>
        <p :if={is_nil(@live)} class="hint">
          Nothing is published yet. Post and publish a definition below first.
        </p>
        <p :if={@live} class="hint">
          Fifteen questions over four pages — text, dates, a scale, a grid, a ranking, a
          file and a signature. At the end the record is sealed, and the next screen
          re-hashes its stored bytes and redraws the signature at two sizes.
        </p>
      </fieldset>

      <h2>Where the form comes from</h2>
      <p class="hint">
        <strong>This is not a form builder</strong> — there is nowhere here to add a
        question or choose a type. The fifteen questions are written by hand in
        <code>lib/studio/catalogue.ex</code>, one per field type the library ships, and
        the four steps below send that file's contents through the JSON API. They are
        here because a host builds forms over that API and nothing else in this
        repository does.
      </p>

      <fieldset>
        <legend>1. Choose the level</legend>
        <p class="hint">
          Five rungs, and the form's own promises move with them. What each costs is
          <code>EhSurveys.Assurance.cost_profile/1</code> — read from the library rather
          than listed here, because a second copy of <code>docs/design.md</code> §1 is a
          copy that drifts.
        </p>

        <p class="hint">
          This is the level <strong>step 2</strong> posts the definition at. The level
          is a member of the definition, so it is chosen before the draft exists rather
          than at publication — which is why this step comes first and why the buttons
          close once a draft is posted.
        </p>

        <%!-- `aria-pressed` says which level is chosen and `disabled` says the
        choice is closed, which used to be one attribute doing both: the
        selected button was disabled, so "this is your choice" and "you may not
        change it" looked identical. One of these is pressed at all times —
        there is no unchosen level — so pressing the pressed one does nothing,
        which is what a one-of group means. --%>
        <p class="actions">
          <button
            :for={{level, _profile} <- Studio.Catalogue.levels()}
            type="button"
            aria-pressed={to_string(level == @assurance)}
            phx-click="level"
            phx-value-level={level}
            disabled={not is_nil(@posted)}
          >
            {level}
          </button>
        </p>

        <p :if={@posted} class="hint">
          The level is fixed once a draft is posted: step 2 sent this body at
          <code>{@assurance}</code>, and the buttons would otherwise let this screen name
          a level the draft does not carry. Publish it, and the choice opens again for
          the next version.
        </p>

        <p class="hint">
          <strong>{@assurance}</strong> — external service:
          <code>{inspect(@profile.external_service)}</code>, per document:
          <code>{inspect(@profile.cost_per_document)}</code>, needs configured:
          <code>{inspect(@profile.config_keys)}</code>.
        </p>

        <p :if={@profile.config_keys != []} class="warn">
          Publishing at this level is refused until a host configures
          {Enum.map_join(@profile.config_keys, ", ", &inspect/1)}. The studio configures
          neither a timestamp client nor a qualified signer, so publishing here is a
          refusal rather than a broken button.
        </p>

        <p :if={@assurance == "qualified"} class="warn">
          And this one is refused <strong>whatever you configure</strong>. The seal is
          not produced: <code>:qualified_signer</code> names no behaviour, so until
          <code>docs/adr/0039</code> any module at all satisfied it — after which the
          definition published and every record sealed
          <strong>claiming <code>qualified</code></strong> with nothing qualified behind
          it, inside the signed bytes where <code>canon-v1</code> freezes it.
          <code>docs/design.md</code> §6's "seam only" is now enforced rather than
          intended.
        </p>

        <p :if={@assurance in ["plain", "sealed"]} class="hint">
          This form asks for a signature, and below <code>signed</code> a record cannot
          prove one — so its <code>signature_required</code> drops to <code>none</code>
          and the question stays. Lowering the level is not a setting, it is a different
          promise.
        </p>
      </fieldset>

      <fieldset>
        <legend>2. Post a definition</legend>
        <p class="hint">
          Sends the questions from <code>lib/studio/catalogue.ex</code> as JSON to
          <code>POST /definitions</code>, which stores them as a <strong>draft</strong>.
          A draft can be changed and cannot yet be answered.
        </p>
        <p :if={@live} class="hint">
          It goes in as version {@next} rather than {@live["version"]}, because a
          published version can never be edited — a change is always a new version.
        </p>
        <button type="button" phx-click="create">Create version {@next}</button>
        <p :if={@posted} class="hint">
          Stored <code>{@posted["slug"]}</code> version {@posted["version"]} as a draft:
          {length(@posted["questions"] || [])} questions across
          {length(@posted["sections"] || [])} pages.
        </p>
      </fieldset>

      <fieldset>
        <legend>3. Read it back</legend>
        <p class="hint">
          Asks <code>GET /definitions/{@slug}/{@next}</code> for the definition just
          posted and compares the two documents. <strong>It changes nothing</strong> —
          it answers one question: does the API hand back exactly what it was given, or
          did storing it lose or reshape something? A form builder needs the answer to
          be yes, because it loads a definition, edits one question and posts it back.
        </p>
        <button type="button" phx-click="read_back" disabled={is_nil(@posted)}>Read back</button>
        <p :if={is_nil(@posted)} class="hint">
          Post something in step 2 first — there is nothing to compare against yet.
          You do not need this to fill the form.
        </p>
        <p :if={@read_back} class="hint">
          What came back
          <strong>{if same?(@sent, @read_back), do: "matches", else: "differs from"}</strong>
          what was sent, questions and sections both.
        </p>
      </fieldset>

      <fieldset>
        <legend>4. Publish it</legend>
        <p class="hint">
          Turns the draft into <strong>the version people answer</strong>. Three things
          happen: no fill can be opened against a draft, so until this runs the form
          does not exist for a respondent; the version is frozen from here on; and the
          library checks what the assurance level promises — this form is
          <code>{@assurance}</code>, and what that costs is above.
        </p>
        <button type="button" phx-click="publish" disabled={is_nil(@posted)}>Publish</button>
        <p :if={is_nil(@posted)} class="hint">Post something in step 2 first.</p>
        <p :if={@published} class="hint">
          Published version {@published["version"]}. It is now the one
          <strong>Open a fill</strong> answers.
        </p>
        <p :for={warning <- @warnings} class="warn">
          {interpolate(warning["message"], warning["params"])}
        </p>
        <p :if={@published && @warnings != []} class="hint">
          Those are warnings, not refusals: the form published anyway. Each says a
          question can be left unanswered on some route through the form — which is
          allowed, and the record will say it happened.
        </p>
      </fieldset>

      <p :if={@refusal} class="error">{inspect(@refusal)}</p>
    </main>
    """
  end

  # The library hands back a message with `%{placeholders}` and the values
  # separately, so that a host can translate the sentence in the host's own
  # domain. This screen was printing both halves raw — the template, then the
  # params map inspected after it — which is how a reader ends up looking at
  # `%{level} is lower than version %{version} %{"level" => "plain", ...}` and
  # reasonably concluding the page is broken.
  #
  # The values arrive over JSON, so what were atoms server-side are strings
  # here. They are rendered bare rather than inspected: `signed` reads as the
  # level it names, and `"signed"` reads as a quirk of the screen.
  defp interpolate(message, params) do
    Enum.reduce(params || %{}, message || "", fn {key, value}, text ->
      String.replace(text, "%{#{key}}", value(value))
    end)
  end

  defp value(given) when is_binary(given), do: given
  defp value(given) when is_list(given), do: Enum.map_join(given, ", ", &value/1)
  defp value(given), do: to_string(given)

  # The library's own answer about a level, never this screen's opinion of it.
  # Total rather than a match: `handle_event/3` refuses a level the catalogue
  # does not know, and a `render/1` that could still raise would move the crash
  # from the event to the draw, where it is harder to see and takes the page
  # with it.
  defp profile(assurance) do
    case Enum.find(Studio.Catalogue.levels(), fn {level, _} -> level == assurance end) do
      {_level, profile} -> profile
      nil -> %{external_service: :unknown, cost_per_document: :unknown, config_keys: []}
    end
  end

  # The round trip compares what a builder would edit: the questions and the
  # sections, which is the pair `Authoring.Params` singles out.
  defp same?(nil, _read_back), do: false

  defp same?(sent, read_back) do
    Map.take(sent, ["questions", "sections"]) == Map.take(read_back, ["questions", "sections"])
  end
end
