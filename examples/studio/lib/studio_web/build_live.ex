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
    |> assign(live: live, next: next, sent: nil, posted: nil, read_back: nil)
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
        Fifteen field types, authored over the JSON API and filled in a LiveView.
      </p>

      <p :if={@live} class="hint">
        <code>{@live["slug"]}</code>
        is published at version {@live["version"]}. A published definition is immutable,
        so this builds version {@next}.
      </p>
      <p :if={is_nil(@live)} class="hint">
        Nothing is published yet, so this builds version {@next}.
      </p>

      <fieldset>
        <legend>1. Post the definition</legend>
        <button phx-click="create">Create version {@next}</button>
        <p :if={@posted} class="hint">
          Created <code>{@posted["slug"]}</code> version {@posted["version"]},
          {length(@posted["questions"] || [])} questions across
          {length(@posted["sections"] || [])} pages.
        </p>
      </fieldset>

      <fieldset>
        <legend>2. Read it back</legend>
        <button phx-click="read_back" disabled={is_nil(@posted)}>Read back</button>
        <p :if={is_nil(@posted)} class="hint">Post it first.</p>
        <p :if={@read_back} class="hint">
          What a <code>GET</code> returned
          <strong>{if same?(@sent, @read_back), do: "matches", else: "differs from"}</strong>
          what the <code>POST</code> sent — questions and sections both.
        </p>
      </fieldset>

      <fieldset>
        <legend>3. Publish</legend>
        <button phx-click="publish" disabled={is_nil(@posted)}>Publish</button>
        <p :if={@published} class="hint">
          Published version {@published["version"]}.
        </p>
        <p :for={warning <- @warnings} class="warn">
          {warning["message"]} {inspect(warning["params"])}
        </p>
        <p :if={@published} class="hint">
          These warned and did not block, which is what `:required` without `:blocking` means.
        </p>
      </fieldset>

      <fieldset :if={@live || @published}>
        <legend>4. Fill it in</legend>
        <button phx-click="fill">Open a fill</button>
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
