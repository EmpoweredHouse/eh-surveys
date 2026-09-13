defmodule Kiosk.Session do
  @moduledoc """
  One fill on one device: a `GenServer` under a `DynamicSupervisor`, registered
  by `device_ref`, with an idle timeout.

  This is the milestone ADR 0016 retired. It is a real thing a kiosk needs and
  it is **not** the library's, for the reason ADR 0005 gave first: delivery is a
  loop *around* pure functions, not a surface the library owns. Shipping this
  would make the library own supervision, a registry keyed on `device_ref` and
  an idle-timeout policy — for exactly one medium, while the third consumer's
  medium is a web request whose process lifetime Phoenix already manages.

  So here it is, in about a hundred lines, in a file you copy.

  ## What is in the process, and what is in the database

  **In the process: nothing that matters.** The device reference, the operator,
  the subject, and the identifier of a draft. That is the whole state.

  **In the database: the fill.** Every move goes through `EhSurveys.Fill`,
  which loads the draft, rebuilds the runner, makes one move, writes the draft
  back and returns the descriptor. So the answers, the outcomes and the
  signature geometry are a row before the reply reaches the screen.

  That is the claim `M28`'s retirement rests on, and it is checked rather than
  argued: **kill this process mid-fill, start another for the same device, and
  the respondent is where they were.** A crash discarding in-memory state costs
  them nothing — which is a property of *where the draft lives*, not of a
  process the library supplies. `Kiosk.demo/0` kills one on purpose.

  ## The idle timeout is a policy, and it is this example's

  A tablet left alone in a waiting room should not hold somebody's
  half-answered consent form on screen indefinitely. After `@idle` with no
  message the process stops, and the draft is left to expire on its own TTL —
  which is `EhSurveys.Draft`'s `expires_at`, a column, swept by
  `EhSurveys.Fill.sweep/2` from whatever the host runs sweeps with. The library
  has no timer and no scheduler.

  Stopping is `:normal`, so the `DynamicSupervisor` does not restart it: a
  session that timed out should not come back holding a form nobody is standing
  at.

  ## Two devices, one fill, and what this does not do

  `EhSurveys.Fill` writes conditionally on the draft's `lock_version`, so two
  concurrent moves make the second `{:conflict, :stale}` and the caller
  reloads. This example does not merge them, and `EhSurveys.DraftStore` says
  why the library will not either: choosing between two devices' answers to one
  question is a product decision, and not one to make on a respondent's behalf.
  """

  use GenServer, restart: :temporary

  alias EhSurveys.Descriptor
  alias EhSurveys.Fill

  # Five minutes, which is a guess about a waiting room and is a host's to make.
  # `mix demo` does **not** exercise it — waiting five minutes for a demo is not
  # a demo — so the timeout is covered by `test/kiosk_test.exs`, which starts a
  # session with `idle: 20` and waits for it to stop.
  @idle :timer.minutes(5)

  @typedoc "What a session holds, which is deliberately almost nothing."
  @type t :: %__MODULE__{
          device_ref: String.t(),
          draft_id: String.t(),
          context: map(),
          idle: timeout()
        }

  @enforce_keys [:device_ref, :draft_id, :context, :idle]

  defstruct [:device_ref, :draft_id, :context, :idle]

  @doc """
  Starts a session for one device, opening a fill as it does.

  Registered by `device_ref` through `Kiosk.Registry`, so a second start for
  the same device is `{:error, {:already_started, pid}}` rather than two
  sessions writing to one counter.
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts) do
    device_ref = Keyword.fetch!(opts, :device_ref)
    GenServer.start_link(__MODULE__, opts, name: Kiosk.Registry.via(device_ref))
  end

  @doc "The descriptor the screen draws from, for the device's current fill."
  @spec descriptor(String.t()) :: {:ok, Descriptor.t()} | {:error, term()}
  def descriptor(device_ref), do: call(device_ref, :descriptor)

  @doc """
  The descriptor for a question already on the path, so a screen can draw an
  earlier one.

  A **read**: `EhSurveys.Fill.page_at/3` recomputes which question to draw and
  writes nothing, so the fill stays exactly where the session left it
  (`docs/adr/0038`). It goes through the session for the reason `descriptor/1`
  does — the session owns this device's options and its draft id, and a screen
  holding its own copy of either could draw one fill while the session held
  another after a re-attach.
  """
  @spec page_at(String.t(), String.t()) :: {:ok, Descriptor.t()} | {:error, term()}
  def page_at(device_ref, key), do: call(device_ref, {:page_at, key})

  @doc "Records an answer, or asks again."
  @spec answer(String.t(), String.t(), term()) ::
          {:ok, Descriptor.t()} | {:reprompt, [term()], Descriptor.t()} | {:error, term()}
  def answer(device_ref, key, value), do: call(device_ref, {:answer, key, value})

  @doc "Records an outcome that is not an answer: skipped, refused or presented."
  @spec outcome(String.t(), String.t(), EhSurveys.Outcome.t()) ::
          {:ok, Descriptor.t()} | {:error, term()}
  def outcome(device_ref, key, outcome), do: call(device_ref, {:outcome, key, outcome})

  @doc """
  Records the signature geometry.

  A signature is answered this way and not with `answer/3` because it solicits
  no answer: its geometry belongs in `ink` (`canon-v1` §6.4.2), and the
  reduction has already happened in `Kiosk.Pad` — once, before the digest.
  """
  @spec sign(String.t(), String.t(), map()) :: {:ok, Descriptor.t()} | {:error, term()}
  def sign(device_ref, key, ink), do: call(device_ref, {:sign, key, ink})

  @doc """
  Completes the fill into a record and stops the session.

  `signer_role` is supplied here, not at the grant, because it is the capacity
  the person acted in and that is not known until they have signed. A `:signed`
  record without one is refused.
  """
  @spec complete(String.t(), String.t()) :: {:ok, EhSurveys.Submission.t()} | {:error, term()}
  def complete(device_ref, signer_role), do: call(device_ref, {:complete, signer_role})

  @doc "Which draft this device is filling, so a test can look at the row."
  @spec draft_id(String.t()) :: {:ok, String.t()} | {:error, term()}
  def draft_id(device_ref), do: call(device_ref, :draft_id)

  @impl GenServer
  def init(opts) do
    context = Keyword.fetch!(opts, :context)
    device_ref = Keyword.fetch!(opts, :device_ref)
    idle = Keyword.get(opts, :idle, @idle)

    # Resuming is the same call as opening, because a draft is a row: a device
    # that was restarted hands back the draft it was given, and `EhSurveys.Fill`
    # rebuilds the runner around it.
    case Keyword.get(opts, :draft_id) do
      nil -> open(device_ref, context, idle)
      draft_id -> resume(device_ref, draft_id, context, idle)
    end
  end

  @impl GenServer
  def handle_call(:descriptor, _from, state) do
    answered(state, Fill.descriptor(state.draft_id, opts(state)))
  end

  # A read, so the reply carries the earlier page and `state` is untouched —
  # `answered/2` is for the calls that move the fill.
  def handle_call({:page_at, key}, _from, state) do
    {:reply, Fill.page_at(state.draft_id, key, opts(state)), state, state.idle}
  end

  def handle_call(:draft_id, _from, state), do: {:reply, {:ok, state.draft_id}, state, state.idle}

  def handle_call({:answer, key, value}, _from, state) do
    answered(state, Fill.answer(state.draft_id, key, value, opts(state)))
  end

  def handle_call({:outcome, key, outcome}, _from, state) do
    answered(state, Fill.outcome(state.draft_id, key, outcome, opts(state)))
  end

  def handle_call({:sign, key, ink}, _from, state) do
    answered(state, Fill.sign(state.draft_id, key, ink, opts(state)))
  end

  def handle_call({:complete, signer_role}, _from, state) do
    case Fill.complete(state.draft_id, [
           {:id, Kiosk.Ids.mint()},
           {:signer_role, signer_role} | opts(state)
         ]) do
      {:ok, record} -> {:stop, :normal, {:ok, record}, state}
      {:error, reason} -> {:reply, {:error, reason}, state, state.idle}
    end
  end

  @impl GenServer
  def handle_info(:timeout, state), do: {:stop, :normal, state}

  defp open(device_ref, context, idle) do
    draft_id = Kiosk.Ids.mint()

    case Fill.open(Kiosk.Form.slug(), [{:id, draft_id}, {:device_ref, device_ref} | base(context)]) do
      {:ok, _descriptor} ->
        {:ok,
         %__MODULE__{device_ref: device_ref, draft_id: draft_id, context: context, idle: idle},
         idle}

      {:error, reason} ->
        {:stop, reason}
    end
  end

  defp resume(device_ref, draft_id, context, idle) do
    state = %__MODULE__{device_ref: device_ref, draft_id: draft_id, context: context, idle: idle}

    case Fill.descriptor(draft_id, opts(state)) do
      {:ok, _descriptor} -> {:ok, state, idle}
      {:error, reason} -> {:stop, reason}
    end
  end

  # A reprompt is its own outcome and not an error, so it is passed out
  # unchanged: nothing was written, the draft's `lock_version` did not move,
  # and the screen redraws with the reason on it.
  defp answered(state, {:reprompt, errors}) do
    {:ok, descriptor} = Fill.descriptor(state.draft_id, opts(state))
    {:reply, {:reprompt, errors, descriptor}, state, state.idle}
  end

  defp answered(state, {:error, {:reprompt, errors}}), do: answered(state, {:reprompt, errors})
  defp answered(state, answer), do: {:reply, answer, state, state.idle}

  defp opts(state), do: [{:device_ref, state.device_ref} | base(state.context)]

  defp base(context) do
    [
      store: EhSurveys.Postgres.Store,
      draft_store: EhSurveys.Postgres.Store,
      channel: Kiosk.Channel,
      ttl: {:hours, 2},
      context: context,
      repo: Kiosk.Repo,
      prefix: Kiosk.Schema.prefix()
    ]
  end

  defp call(device_ref, message) do
    case Kiosk.Registry.whereis(device_ref) do
      nil -> {:error, :no_session}
      pid -> GenServer.call(pid, message)
    end
  end
end
