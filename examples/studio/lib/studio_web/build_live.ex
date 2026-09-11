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
    {:ok, assign(reset(socket), refusal: nil)}
  end

  @doc false
  @impl Phoenix.LiveView
  def handle_event("create", _params, socket) do
    body = Map.put(Studio.Catalogue.create(), "version", socket.assigns.next)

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
        <button phx-click="fill" disabled={is_nil(@live)}>Open a fill</button>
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
        the three steps below send that file's contents through the JSON API. They are
        here because a host builds forms over that API and nothing else in this
        repository does.
      </p>

      <fieldset>
        <legend>1. Post a definition</legend>
        <p class="hint">
          Sends the questions from <code>lib/studio/catalogue.ex</code> as JSON to
          <code>POST /definitions</code>, which stores them as a <strong>draft</strong>.
          A draft can be changed and cannot yet be answered.
        </p>
        <p :if={@live} class="hint">
          It goes in as version {@next} rather than {@live["version"]}, because a
          published version can never be edited — a change is always a new version.
        </p>
        <button phx-click="create">Create version {@next}</button>
        <p :if={@posted} class="hint">
          Stored <code>{@posted["slug"]}</code> version {@posted["version"]} as a draft:
          {length(@posted["questions"] || [])} questions across
          {length(@posted["sections"] || [])} pages.
        </p>
      </fieldset>

      <fieldset>
        <legend>2. Read it back</legend>
        <p class="hint">
          Asks <code>GET /definitions/{@slug}/{@next}</code> for the definition just
          posted and compares the two documents. <strong>It changes nothing</strong> —
          it answers one question: does the API hand back exactly what it was given, or
          did storing it lose or reshape something? A form builder needs the answer to
          be yes, because it loads a definition, edits one question and posts it back.
        </p>
        <button phx-click="read_back" disabled={is_nil(@posted)}>Read back</button>
        <p :if={is_nil(@posted)} class="hint">
          Post something in step 1 first — there is nothing to compare against yet.
          You do not need this to fill the form.
        </p>
        <p :if={@read_back} class="hint">
          What came back
          <strong>{if same?(@sent, @read_back), do: "matches", else: "differs from"}</strong>
          what was sent, questions and sections both.
        </p>
      </fieldset>

      <fieldset>
        <legend>3. Publish it</legend>
        <p class="hint">
          Turns the draft into <strong>the version people answer</strong>. Three things
          happen: no fill can be opened against a draft, so until this runs the form
          does not exist for a respondent; the version is frozen from here on; and the
          library checks what the assurance level promises — this form is
          <code>signed</code>, so it is refused unless it declares a signature nobody
          can skip.
        </p>
        <button phx-click="publish" disabled={is_nil(@posted)}>Publish</button>
        <p :if={is_nil(@posted)} class="hint">Post something in step 1 first.</p>
        <p :if={@published} class="hint">
          Published version {@published["version"]}. It is now the one
          <strong>Open a fill</strong> answers.
        </p>
        <p :for={warning <- @warnings} class="warn">
          {warning["message"]} {inspect(warning["params"])}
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

  # The round trip compares what a builder would edit: the questions and the
  # sections, which is the pair `Authoring.Params` singles out.
  defp same?(nil, _read_back), do: false

  defp same?(sent, read_back) do
    Map.take(sent, ["questions", "sections"]) == Map.take(read_back, ["questions", "sections"])
  end
end
