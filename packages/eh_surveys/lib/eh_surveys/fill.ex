defmodule EhSurveys.Fill do
  @moduledoc """
  Filling a definition in, with the fill in a store: authorised, persisted, and
  addressed by the draft's identifier.

  `EhSurveys.Runner` is the pure state machine, and a host holding its state in
  memory — a supervised device, a test, a `mix` task — should use it directly.
  This is the loop around it for the case where the state does **not** survive
  between interactions: a web request, a redelivered message, a device that was
  restarted. Every function here loads the draft, rebuilds the runner, makes
  one move, writes the draft back and returns the descriptor.

  `eh_surveys_web`'s routes are these functions and nothing else, which is what
  keeps a JSON API from acquiring a capability the Elixir API lacks
  (ADR 0019).

  ## It answers with `EhSurveys.Authoring`'s six outcomes, and raises for none
  of them

  The store's four, plus `{:unauthorized, refusal}` and `{:reprompt, errors}`.
  A reprompt is its own outcome for the reason ADR 0005 gives: a reply of
  "maybe" to a yes/no question is neither an answer nor an error, and modelled
  as either one, every adapter reinvents re-prompting or the record is
  corrupted. **A reprompt writes nothing** — the draft is not updated, its
  `lock_version` does not move, and the path gains no step.

  ## Concurrency is the draft's version token, and it is not resolved here

  Two devices on one fill is the ordinary case. Each move is a conditional
  write on the draft's `lock_version`, so the second of two concurrent answers
  is `{:conflict, :stale}` and the caller reloads. Merging two devices' answers
  to one question is a product decision, and `EhSurveys.DraftStore` says why
  this library will not make it on a respondent's behalf.

  ## Completion is one transaction, and the draft is deleted after it

  `complete/2` writes the record through `EhSurveys.Store.put_submission/2`,
  which is one transaction over the rows, the bytes and the digest. Only then
  is the draft deleted, and a failure to delete it does not undo the record: a
  leftover draft is swept by its own TTL, and a record thrown away because a
  cleanup failed is not recoverable. A retry of the same completion is
  idempotent by content, which is `EhSurveys.Store`'s own rule — the same id
  with the same content writes nothing and returns the stored record.

  ## Options

  One keyword list, passed to the store untouched, so an implementation's own
  options travel with it.

    * `:store` and `:draft_store` — the implementations. Required.
    * `:context` — the host's term for `EhSurveys.Access.authorize/2`, never
      inspected.
    * `:config` — an `EhSurveys.Config`.
    * `:channel` — the medium, as `EhSurveys.Runner.start/3` takes it.
      Required.
    * `:loaders` — host field-type loaders.
    * `:now` — the moment, for a caller that wants a deterministic clock.
  """

  alias EhSurveys.Authoring
  alias EhSurveys.Descriptor
  alias EhSurveys.Draft
  alias EhSurveys.Runner
  alias EhSurveys.Store
  alias EhSurveys.Submission

  @typedoc "What a fill operation may answer with instead of success."
  @type error :: Authoring.error()

  @doc """
  Opens a fill against the highest published version of a slug, stores the
  draft, and returns the descriptor.

  Asks `{:open_draft, slug}`. The grant supplies the attribution the draft is
  opened with, which is where attribution is supplied — once (design §3).

  ## Options

    * `:id` — the draft's identifier. **Required**: the library mints none, and
      a host using `EhSurveys.Access.Public` must mint unguessable ones,
      because with no authentication the id is the only thing between one
      respondent and another's answers.
    * `:ttl` or `:expires_at` — required, as a draft requires one.
    * `:device_ref` — which device the fill is on.
    * `:answers` — a **delta-fill** seed, as `EhSurveys.Runner.start/3` takes
      it, and the stored draft holds them. A host reads the previous record
      with `EhSurveys.Results.submission/2` — `{:read, id}`, its own authority
      — asks `EhSurveys.Delta.between/2` which answers may be reused, and
      passes `EhSurveys.Delta.answers/1` here. There is deliberately no route
      that does those three in one request: it would be a read and a draft open
      under one question, and ADR 0028 settled that a route asks one.
  """
  @spec open(String.t(), keyword()) :: {:ok, Descriptor.t()} | {:error, error()}
  def open(slug, opts) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         {:ok, drafts} <- fetch_draft_store(opts),
         {:ok, grant} <- Authoring.authorize({:open_draft, slug}, opts),
         {:ok, definition} <- unwrap(store.fetch_published_definition(slug, opts), store),
         {:ok, _descriptor, state} <- transition(Runner.start(definition, grant, opts)),
         {:ok, stored} <- unwrap(drafts.insert_draft(Runner.draft(state), opts), drafts),
         {:ok, state} <- result(Runner.put_draft(state, stored)) do
      {:ok, Runner.descriptor(state)}
    end
  end

  @doc """
  The descriptor for a stored fill, without moving it.

  Asks `{:continue_draft, id}`: looking at where a fill has got to is
  continuing it, and a host that will not let this actor continue will not let
  it look either.
  """
  @spec descriptor(String.t(), keyword()) :: {:ok, Descriptor.t()} | {:error, error()}
  def descriptor(id, opts) do
    with {:ok, state} <- resume(id, opts) do
      {:ok, Runner.descriptor(state)}
    end
  end

  @doc """
  The descriptor for a page the fill has already passed, without moving it.

  This is what a **Back button** calls. `spec/flow-v1.md` §6.4.1 lets a draft
  keep answers to nodes off the final path "so that a respondent who changes a
  gating answer and returns does not lose work" — and returning is a read:
  `key` names a question on the path, and what comes back is the page that
  question is on, each of its questions carrying the value the draft holds.

  **Nothing is written.** No position is stored, no step is added and no answer
  is touched; `descriptor/2` immediately afterwards answers exactly what it
  answered immediately before. Going back is a way of *looking*, not a way of
  moving, and `docs/adr/0038` records why the alternative — a draft whose
  position is written backwards — would put a record wrong.

  Changing an answer from there needs nothing new. `answer/4` accepts a key
  already on the path and the graph reroutes from it, which is the ordinary
  write path and was always correct.

  Asks `{:continue_draft, id}`, for `descriptor/2`'s reason: a host that will
  not let this actor continue will not let it look either.

  A `key` that is not on the path is `{:error, {:validation, errors}}` — not
  the current page returned silently. The node being asked now is not on the
  path (`descriptor/2` is that page), and neither is one a reroute has
  abandoned; `EhSurveys.Flow.page_at/3` says why each is refused.
  """
  @spec page_at(String.t(), String.t(), keyword()) :: {:ok, Descriptor.t()} | {:error, error()}
  def page_at(id, key, opts) when is_binary(key) do
    with {:ok, state} <- resume(id, opts) do
      case Runner.page_at(state, key) do
        {:ok, descriptor} -> {:ok, descriptor}
        {:error, errors} -> {:error, {:validation, errors}}
      end
    end
  end

  @doc """
  Records an answer and stores the draft.

  A value the channel or the field type refuses is `{:error, {:reprompt,
  errors}}` and **nothing is written**. Everything else is
  `EhSurveys.Runner.answer/4`'s.

  Asks `{:continue_draft, id}`.
  """
  @spec answer(String.t(), String.t(), term(), keyword()) ::
          {:ok, Descriptor.t()} | {:error, error()}
  def answer(id, key, raw, opts) do
    move(id, opts, &Runner.answer(&1, key, raw, now(opts)))
  end

  @doc """
  Records that a question was shown and not answered, and stores the draft.

  Asks `{:continue_draft, id}`. A gate refusing a pass is a reprompt, not an
  error: the respondent tried to move on and cannot.
  """
  @spec outcome(String.t(), String.t(), EhSurveys.Outcome.t(), keyword()) ::
          {:ok, Descriptor.t()} | {:error, error()}
  def outcome(id, key, outcome, opts) do
    move(id, opts, &Runner.outcome(&1, key, outcome, now(opts)))
  end

  @doc """
  Records captured signature geometry, and stores the draft.

  Asks `{:continue_draft, id}`. A signature is answered this way and not with
  `answer/4`, because it solicits no answer and its geometry belongs in `ink`
  (`canon-v1` §6.4.2 and §6.6.4).
  """
  @spec sign(String.t(), String.t(), EhSurveys.Ink.t() | map(), keyword()) ::
          {:ok, Descriptor.t()} | {:error, error()}
  def sign(id, key, ink, opts) do
    move(id, opts, &Runner.sign(&1, key, ink, now(opts)))
  end

  @doc """
  Completes the fill into a record, stores it, and deletes the draft.

  Asks `{:complete, id}` — naming the **draft**, because that is the thing the
  actor is holding and the record does not exist yet to be named.

  Refuses a fill that has not reached a terminal, naming the question still
  being asked. The record is written first and the draft deleted after: see the
  module documentation for why that order, and not the other one.

  ## Options

    * `:id` — the record's identifier. **Required**; the library mints none.
    * `:signer_role`, `:submitted_at`, `:received_at` and everything else
      `EhSurveys.Runner.complete/2` takes.
  """
  @spec complete(String.t(), keyword()) :: {:ok, Submission.t()} | {:error, error()}
  def complete(draft_id, opts) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         {:ok, drafts} <- fetch_draft_store(opts),
         {:ok, grant} <- Authoring.authorize({:complete, draft_id}, opts),
         {:ok, state} <- rebuild(draft_id, grant, store, drafts, opts),
         {:ok, record} <- result(Runner.complete(state, record_opts(opts))) do
      finish(store, drafts, draft_id, record, opts)
    end
  end

  @doc """
  Completes the fill as a **correction** of a record that already exists.

  Asks `{:correct, previous_id}`, which is a different authority from
  `{:complete, id}` and is asked of the record being superseded rather than of
  the draft: correcting is permission over *that record*, and a host deciding
  who may revise a signed answer is deciding it about the answer.

  A correction supersedes rather than edits. The record being corrected is
  read, is not modified, and keeps verifying; the store refuses a correction
  naming a record that is not stored or one that already has a successor.

  ## Options

    * `:reason` — required. A correction whose ground is not recorded is
      indistinguishable from a contradiction.
    * `:id` — the new record's identifier. Required.
  """
  @spec correct(String.t(), String.t(), keyword()) ::
          {:ok, Submission.t()} | {:error, error()}
  def correct(draft_id, previous_id, opts) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         {:ok, drafts} <- fetch_draft_store(opts),
         {:ok, grant} <- Authoring.authorize({:correct, previous_id}, opts),
         {:ok, previous} <- unwrap(store.fetch_submission(previous_id, opts), store),
         {:ok, state} <- rebuild(draft_id, grant, store, drafts, opts),
         {:ok, record} <- result(Runner.correct(state, previous, record_opts(opts))) do
      finish(store, drafts, draft_id, record, opts)
    end
  end

  @doc """
  Deletes every draft that had expired at the moment given, and returns how
  many.

  The sweep a host schedules itself. It asks nothing of `EhSurveys.Access`,
  because it names no fill and no actor: a host calling it from its own worker
  has already decided, and an authorisation question with nothing to
  authorise about would be one the adapter could only answer by guessing.
  """
  @spec sweep(DateTime.t(), keyword()) :: {:ok, non_neg_integer()} | {:error, error()}
  def sweep(%DateTime{} = at, opts) do
    with {:ok, drafts} <- fetch_draft_store(opts) do
      unwrap(drafts.delete_expired_drafts(at, opts), drafts)
    end
  end

  # --- the loop -----------------------------------------------------------------

  defp move(id, opts, move) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         {:ok, drafts} <- fetch_draft_store(opts),
         {:ok, grant} <- Authoring.authorize({:continue_draft, id}, opts),
         {:ok, state} <- rebuild(id, grant, store, drafts, opts),
         {:ok, _descriptor, moved} <- transition(move.(state)),
         {:ok, stored} <- unwrap(drafts.update_draft(Runner.draft(moved), opts), drafts),
         {:ok, moved} <- result(Runner.put_draft(moved, stored)) do
      {:ok, Runner.descriptor(moved)}
    end
  end

  defp resume(id, opts) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         {:ok, drafts} <- fetch_draft_store(opts),
         {:ok, grant} <- Authoring.authorize({:continue_draft, id}, opts) do
      rebuild(id, grant, store, drafts, opts)
    end
  end

  # The definition is read from the store rather than taken from the draft's
  # row: a draft pins a slug and a version, and the questions belong to the
  # published version, which cannot change. That is `EhSurveys.Store.Draft`'s
  # rule and this is the other half of it.
  defp rebuild(id, grant, store, drafts, opts) do
    with {:ok, draft} <- unwrap(drafts.fetch_draft(id, opts), drafts),
         {:ok, definition} <-
           unwrap(
             store.fetch_definition(draft.definition_slug, draft.definition_version, opts),
             store
           ),
         {:ok, _descriptor, state} <- transition(Runner.resume(definition, draft, grant, opts)) do
      {:ok, state}
    end
  end

  # The record is written first and the draft removed after. A draft that
  # outlives its record is swept by its own TTL; a record rolled back because a
  # delete failed is gone. `:not_found` on the delete means somebody else
  # finished the same fill, and the record this call wrote is idempotent by
  # content, so the answer is still the record.
  #
  # The record returned is the **stored** one, not the one that was built:
  # ADR 0014 makes a write return what the next read returns, and a caller that
  # compares the two should be comparing the same thing.
  @spec finish(module(), module(), String.t(), Submission.t(), keyword()) ::
          {:ok, Submission.t()} | {:error, error()}
  defp finish(store, drafts, draft_id, record, opts) do
    with {:ok, %Submission{} = stored} <- unwrap(store.put_submission(record, opts), store) do
      case Authoring.checked(drafts.delete_draft(draft_id, opts), drafts) do
        :ok -> {:ok, stored}
        {:error, :not_found} -> {:ok, stored}
        {:error, error} -> {:error, error}
      end
    end
  end

  # This module's own plumbing, which every call carries and none of which is a
  # member of a record. It is **dropped** rather than refused, because a caller
  # passing `:channel` to a completion has not tried to override anything — it
  # is how the fill was resumed. The five the runner owns — `:definition`,
  # `:path`, `:channel`, `:grant` and `:ink` — are refused there, and `:channel`
  # never reaches that check because it is dropped here.
  @plumbing [
    :store,
    :draft_store,
    :context,
    :config,
    :loaders,
    :ttl,
    :expires_at,
    :device_ref,
    :channel,
    :now
  ]

  defp record_opts(opts), do: Keyword.drop(opts, @plumbing)

  # The runner's answers, turned into this layer's outcomes. A reprompt becomes
  # its own outcome rather than a validation error, because a reply that was
  # not an answer is a thing to ask again for rather than a request to reject
  # (ADR 0005).
  #
  # Two functions because a transition answers with three elements and a
  # completion with two, and one function covering both would make every
  # caller's return type the union of the two.

  @spec transition(term()) :: {:ok, Descriptor.t(), Runner.t()} | {:error, error()}
  defp transition({:ok, %Descriptor{} = descriptor, state}), do: {:ok, descriptor, state}
  defp transition({:reprompt, errors, _descriptor, _state}), do: {:error, {:reprompt, errors}}
  defp transition({:error, errors}), do: {:error, {:validation, errors}}

  @spec result(term()) :: {:ok, term()} | {:error, error()}
  defp result({:ok, value}), do: {:ok, value}
  defp result({:error, errors}), do: {:error, {:validation, errors}}

  defp now(opts) do
    case Keyword.fetch(opts, :now) do
      {:ok, now} -> [now: now]
      :error -> []
    end
  end

  defp fetch_draft_store(opts) do
    module = Keyword.get(opts, :draft_store)

    if is_atom(module) and not is_nil(module) and Code.ensure_loaded?(module) and
         function_exported?(module, :fetch_draft, 2) do
      {:ok, module}
    else
      {:error,
       {:validation,
        [
          draft_store:
            {"must be a module implementing %{behaviour}", [behaviour: EhSurveys.DraftStore]}
        ]}}
    end
  end

  # Specified for the reason `EhSurveys.Authoring`'s is: a store is a module
  # named at runtime, and this is the boundary at which what it answered
  # becomes one of the six outcomes. `Authoring.checked/1` is what refuses an
  # answer that is not one of the store's four.
  @spec unwrap(term(), module()) :: {:ok, term()} | {:error, error()}
  defp unwrap(answer, store) do
    case Authoring.checked(answer, store) do
      {:ok, value} -> {:ok, value}
      {:error, error} -> {:error, error}
    end
  end

  @doc """
  The draft a fill is being recorded in, read without moving it.

  For a host that needs the draft itself — to show what is held for a question
  the fill has moved past, or to hand it to `EhSurveys.Draft.progress/1`.
  Asks `{:continue_draft, id}`.
  """
  @spec draft(String.t(), keyword()) :: {:ok, Draft.t()} | {:error, error()}
  def draft(id, opts) do
    with {:ok, state} <- resume(id, opts) do
      {:ok, Runner.draft(state)}
    end
  end

  @doc """
  Every question of the fill's definition as a descriptor field, with whatever
  the draft holds for each.

  What a review screen needs, and what `t:EhSurveys.Descriptor.t/0`'s
  `questions` deliberately is not: that is the question being asked now, and
  this is the whole form. Asks `{:continue_draft, id}`.
  """
  @spec fields(String.t(), keyword()) ::
          {:ok, [Descriptor.Field.t()]} | {:error, error()}
  def fields(id, opts) do
    with {:ok, state} <- resume(id, opts) do
      {:ok, Descriptor.fields(Runner.draft(state), Runner.definition(state).questions)}
    end
  end

  @doc """
  The four outcomes `EhSurveys.Store` documents, plus this layer's two, as a
  predicate.

  `EhSurveys.Store.outcome?/1` is the store's version and the conformance suite
  asserts it about every store result. This is the same question about a result
  of this module, and it exists for the same reason: an undocumented return
  value cannot be caught by reading.

  ## Examples

      iex> EhSurveys.Fill.outcome?({:error, {:reprompt, [{"age", {"is required", []}}]}})
      true

      iex> EhSurveys.Fill.outcome?({:error, :boom})
      false

  """
  @spec outcome?(term()) :: boolean()
  def outcome?({:error, {:unauthorized, _refusal}}), do: true
  def outcome?({:error, {:reprompt, errors}}) when is_list(errors), do: true
  def outcome?(term), do: Store.outcome?(term)
end
