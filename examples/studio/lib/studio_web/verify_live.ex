defmodule StudioWeb.VerifyLive do
  @moduledoc """
  What somebody checking a record afterwards can see, and how they check it.

  This screen exists because the question `M37` was written to answer is not
  *can I build a form* — it is *here is a signature, and here is how you check
  that it works*. So the answer is shown rather than described: the stored
  bytes are re-hashed against the stored digest, the signature is redrawn at
  two sizes neither of which is the one it was captured at, and the attachment
  is a reference this host resolves rather than bytes the library kept.

  ## It is a third party, and that is enforced rather than assumed

  The context here is `Studio.Access.verifier/0`. The author who wrote the
  definition cannot reach this screen's reads and neither can the respondent
  who made the record — `Studio.Access` says so in a `case`, and `M37`'s tenth
  criterion exercises both refusals.
  """

  use Phoenix.LiveView, layout: false

  alias EhSurveys.Ink
  alias EhSurveys.Submission

  @doc false
  @impl Phoenix.LiveView
  def mount(%{"id" => id}, _session, socket) do
    context = Studio.Access.verifier()

    case EhSurveys.Results.submission(id, Studio.Options.store(context)) do
      {:ok, record} ->
        {:ok, assign(socket, id: id, record: record, verdict: Submission.verify(record))}

      {:error, reason} ->
        {:ok, assign(socket, id: id, record: nil, verdict: {:error, reason})}
    end
  end

  @doc false
  @impl Phoenix.LiveView
  def render(%{record: nil} = assigns) do
    ~H"""
    <main>
      <h1>No such record</h1>
      <p class="error">{inspect(@verdict)}</p>
    </main>
    """
  end

  def render(assigns) do
    ~H"""
    <main>
      <h1>Record</h1>

      <h2>Does it still hash to what it says?</h2>
      <p class={if @verdict == :ok, do: "hint", else: "error"}>
        {inspect(@verdict)} — <code>{Submission.digest(@record)}</code>
      </p>
      <p class="hint">
        This is the check, and it is the whole of it: the stored bytes are canonicalised
        again and compared with the digest stored beside them. One byte different and
        this says so.
      </p>

      <h2>What was asked, and what happened</h2>
      <table>
        <tr :for={step <- Submission.path(@record)}>
          <th>{step.question}</th>
          <td>{step.outcome}</td>
        </tr>
      </table>

      <h2>The signature, redrawn</h2>
      <p class="hint">
        Normalised coordinates, so it is drawn at whatever size a reader needs. Neither
        of these is the size it was captured at, which is the point.
      </p>
      <div :if={@ink}>
        <svg viewBox="0 0 120 40" width="120" height="40">
          <path d={Ink.to_svg_path(@ink, 120, 40)} fill="none" stroke="#222" />
        </svg>
        <svg viewBox="0 0 480 160" width="480" height="160">
          <path d={Ink.to_svg_path(@ink, 480, 160)} fill="none" stroke="#222" />
        </svg>
      </div>
      <p :if={is_nil(@ink)} class="hint">This record carries no signature.</p>
    </main>
    """
  end

  @doc false
  @impl Phoenix.LiveView
  def handle_params(_params, _uri, socket), do: {:noreply, assign_ink(socket)}

  defp assign_ink(%{assigns: %{record: nil}} = socket), do: assign(socket, ink: nil)

  # `Submission.ink/1` answers the stored payload, not geometry: the record
  # keeps what was recorded, and turning it back into something drawable is
  # `Ink.from_payload/2`. Reduction happened once, on the way in, and does not
  # happen again here — encoding one set of points and storing another
  # invalidates the record (`canon-v1` §6.7.6).
  defp assign_ink(socket) do
    # Keyed by question key: a definition may ask for more than one signature,
    # and `%{}` is a record that carries none (`canon-v1` §6.7.5).
    case Submission.ink(socket.assigns.record)["signature"] do
      nil ->
        assign(socket, ink: nil)

      payload ->
        case Ink.from_payload(payload, Studio.Pad.method()) do
          {:ok, geometry} -> assign(socket, ink: geometry)
          {:error, _reason} -> assign(socket, ink: nil)
        end
    end
  end
end
