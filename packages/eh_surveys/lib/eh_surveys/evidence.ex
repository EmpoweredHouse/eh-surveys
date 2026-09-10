defmodule EhSurveys.Evidence do
  @moduledoc """
  Handing out one record so that somebody can check it **without this
  library**: the bytes, the digest, and the projection a renderer draws from.

  `canon-v1` §6.3 and §6.5.1 make a record self-sufficient — the bytes are
  self-describing and carry the text the respondent saw, so a reader holding
  only the bytes and the two specifications can verify and render them with no
  table and no code of ours. That claim is worth nothing if the bytes never
  leave. This module is where they leave.

  `EhSurveys.Evidence.Bundle` is the layout and documents itself.

  ## It is data, and only data

  No archive, no file, no document. ADR 0016 narrowed this to a data structure
  and a documented layout when it retired the HTML and PDF milestones: a
  rendered document is a derived view and a product decision, and
  `docs/design.md` §4 promises a frontend contract with "no markup, no CSS
  classes, no framework assumptions". A renderer over a bundle is about twenty
  lines, and it belongs to whoever is drawing.

  The bytes are handed over as **bytes**. Base64 is a transport's business, and
  this package has no transport: `eh_surveys_web` encodes them for JSON, and a
  caller writing them to a file writes what it was given.

  ## Two functions, and only one of them is a door

  `export/2` reads one record from a store and is authorised. `of/1` is pure
  over a record the caller already holds, and it asks nobody — for the reason
  ADR 0023 gives about `EhSurveys.Submission.verify/1`: a caller holding a
  record already holds every fact a bundle contains, so `of/1` discloses
  nothing new, and getting the record was the authorisation.

  ## `export/2` asks `{:export_evidence, id}`, and nothing else

  Not `{:read, id}` as well. An export is strictly more than a read, so asking
  both looks careful — but ADR 0023 rejected sharing one action between an
  export and an erasure because it "would mean no host could grant one without
  granting the other", and asking both here creates that coupling in the other
  direction. It also widens something real: a `:read` reference is a **slug**
  for a collection and a record id for one record (ADR 0024), so a host writing
  a `{:read, _}` clause to satisfy an export's second question has granted the
  page, the answer page and the tally with it.

  So one route, one question, and an unambiguous refusal.
  `EhSurveys.Access` states what a yes to `:export_evidence` hands out, because
  the gap this leaves is a host granting it while believing it narrower than a
  read. Both shipped adapters refuse it by allow-list, so no shipped
  configuration exports anything.

  **The grant's scope still applies.** A record the scope does not cover is
  `{:error, :not_found}`, exactly as it is for
  `EhSurveys.Results.submission/2`, and through the same function —
  `EhSurveys.Store.Filters.in_scope/2` — rather than a second reading of
  ADR 0024. "It exists, but not for you" is the disclosure isolation exists to
  prevent.

  ## An export releases what a sweep may not

  ADR 0023 constrains `EhSurveys.Verification` so that no answer value, no
  canonical byte and no projection leaves a sweep, and this module hands out
  all three. That is not a contradiction, and the difference is the whole
  reason it is not: **a sweep asks nobody, and an export asks.** A sweep names
  no record and no actor, so an authorisation question would have had nothing
  to authorise about, and what bought that freedom was returning verdicts. An
  export names one record and one actor and goes through the door above before
  the store is read.

  ## What a `:plain` record's bundle says

  It exports. `bytes` and `digest` are `nil` and `verify/1` answers
  `:not_sealed`, which is what `:plain` promises rather than a failure —
  `EhSurveys.Verification.Verdict` documents the five answers and this module
  adds none. The projection is whole either way: a `:plain` record has answers,
  a path and a pinned question snapshot, and all of that is real. What it does
  not have is a proof, and saying so is the honest report.

  ## Options

  `export/2` takes the same keyword list as every other store-backed call, and
  passes it to the store untouched.

    * `:store` — the `EhSurveys.Store` implementation. Required.
    * `:context` — the host's term for `EhSurveys.Access.authorize/2`, never
      inspected.
    * `:config` — an `EhSurveys.Config`.
    * `:loaders` — host field-type loaders, needed to read a record whose
      definition carried a host field type.
    * `:scope` — `:any` or a map, and only an unscoped grant may narrow or
      widen with it. See `EhSurveys.Store.Filters.scope/2`.
  """

  alias EhSurveys.Authoring
  alias EhSurveys.Evidence.Bundle
  alias EhSurveys.Evidence.Payload
  alias EhSurveys.Evidence.Step
  alias EhSurveys.Store.Filters
  alias EhSurveys.Submission
  alias EhSurveys.Verification
  alias EhSurveys.Verification.Verdict

  @typedoc "What an export may answer with instead of success: `EhSurveys.Authoring`'s six."
  @type error :: Authoring.error()

  @doc """
  Exports one stored record's evidence.

  Asks `{:export_evidence, id}` before the store is read, applies the grant's
  scope, and answers `{:ok, bundle}`. A record the scope does not cover, or one
  that is not there, is `{:error, :not_found}`.

  The record is read through `EhSurveys.Store.fetch_submission/2`, so
  `EhSurveys.Submission.load/1` has already rebuilt it from its rows — and,
  from `:sealed` up, compared the re-encoding to the stored bytes. So a bundle
  of a sealed record is a bundle of one whose projection and bytes still agree;
  at `:plain` there is nothing to compare, because there are no bytes. Neither
  is a substitute for the reader's own check (§8.1).

  ## Examples

      iex> EhSurveys.Evidence.export("sub_1", store: NotAModule)
      {:error,
       {:validation,
        [store: {"must be a module implementing %{behaviour}", [behaviour: EhSurveys.Store]}]}}

  """
  @spec export(String.t(), keyword()) :: {:ok, Bundle.t()} | {:error, error()}
  def export(id, opts) when is_binary(id) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         {:ok, grant} <- Authoring.authorize({:export_evidence, id}, opts),
         {:ok, scope} <- scoped(grant, opts),
         {:ok, record} <- fetched(store, id, opts),
         {:ok, record} <- in_scope(record, scope) do
      {:ok, of(record)}
    end
  end

  @doc """
  The bundle of a record the caller already holds.

  Pure, and asks nobody: every fact in a bundle is a fact the caller's record
  already carries, so this reorganises rather than discloses. `export/2` is the
  authorised path from an identifier.

  It reads no definition and no store, because `canon-v1` §8.3 forbids
  consulting the current definition — the question text is the record's own
  pinned snapshot.

  There is deliberately no example here: writing one would mean building a
  record by hand, which `EhSurveys.Submission` says nobody does. See
  `EhSurveys.EvidenceTest`.
  """
  @spec of(Submission.t()) :: Bundle.t()
  def of(record) do
    context = Submission.context(record)
    versions = Submission.versions(record)

    %Bundle{
      id: Submission.id(record),
      state: if(Submission.withdrawn?(record), do: :withdrawn, else: :complete),
      received_at: Submission.received_at(record),
      supersedes: Submission.supersedes(record),
      scope: context.scope,
      bytes: Submission.bytes(record),
      digest: Submission.digest(record),
      payload: %Payload{
        assurance: Submission.assurance(record),
        canon: versions.canon,
        flow: versions.flow,
        channel: context.channel,
        identity_method: context.identity_method,
        signer_role: context.signer_role,
        subject_ref: context.subject_ref,
        operator_ref: context.operator_ref,
        device_ref: context.device_ref,
        submitted_at: Submission.submitted_at(record),
        template: %{
          slug: Submission.definition_slug(record),
          version: Submission.definition_version(record)
        },
        steps: steps(record)
      }
    }
  end

  @doc """
  Checks a bundle the way `canon-v1` §8.1 says a reader should: hash `bytes`,
  compare to `digest`.

  It reads those two members and nothing else. It does not consult `payload`,
  because §8.2 forbids verifying a record against a reconstruction — so a
  bundle whose projection is wrong still answers `:ok` if the bytes hash to the
  digest, which is the correct answer about *the record*.

  This is `EhSurveys.Verification.check/3` over the bundle's own members: the
  same check over the same bytes, with the same five answers, rather than
  verification written a second time. `EhSurveys.Verification.Verdict`
  documents what each one means, including why `:not_sealed` is not a failure.

  It asks the three-argument arity rather than building an
  `EhSurveys.Verification.Seal`, because a seal carries an id and the versions
  for a sweep's report — and a bundle of a record that was never stored has no
  id to put there.

  The verdict is computed rather than carried, because a member holding a
  conclusion is a member that can go stale — and because a reader should be
  pointed at the check rather than handed its result.

  ## Examples

      iex> EhSurveys.Evidence.verify(%EhSurveys.Evidence.Bundle{
      ...>   state: :complete,
      ...>   received_at: ~U[2026-09-07 09:00:00Z],
      ...>   bytes: "{}",
      ...>   digest: EhSurveys.Integrity.digest("{}"),
      ...>   payload: %EhSurveys.Evidence.Payload{
      ...>     assurance: :sealed, canon: "canon-v1", channel: "web",
      ...>     identity_method: "sso", submitted_at: ~U[2026-09-07 09:00:00Z],
      ...>     template: %{slug: "intake", version: 1}, steps: []}})
      :ok

  """
  @spec verify(Bundle.t()) :: Verdict.seal()
  def verify(%Bundle{} = bundle) do
    Verification.check(bundle.payload.assurance, bundle.digest, bundle.bytes)
  end

  # The path is the spine: `answers`, `ink` and `questions` are all keyed by it
  # (`canon-v1` §6.4.2, §6.6.4) and §6.6.5 forbids a repeated key, so one step
  # per path entry carries every fact in the four collections exactly once. A
  # `questions` entry for a key that is not on the path is therefore not a
  # step, and no record this library produced has one.
  @spec steps(Submission.t()) :: [Step.t()]
  defp steps(record) do
    questions = Submission.questions(record)
    answers = Submission.answers(record)
    ink = Submission.ink(record)

    Enum.map(Submission.path(record), fn %{question: key, edge: edge, outcome: outcome} ->
      snapshot = snapshot(questions, key)

      %Step{
        question: key,
        edge: edge,
        outcome: outcome,
        type: Map.get(snapshot, "type"),
        label: Map.get(snapshot, "label"),
        hint: Map.get(snapshot, "hint"),
        gate: Map.get(snapshot, "gate"),
        options: Map.get(snapshot, "options"),
        value: Map.get(answers, key),
        ink: Map.get(ink, key)
      }
    end)
  end

  # `EhSurveys.Submission.load/1` guarantees that every path key has a
  # `questions` entry and that an **answered** step's `type` is a name; it says
  # nothing about the snapshot of a step that was skipped, refused or merely
  # presented. So a snapshot that is not a map yields `nil` members rather than
  # raising out of an export: a malformed row is a report a reader can look at,
  # and an exception is not.
  defp snapshot(questions, key) do
    case Map.get(questions, key) do
      %{} = snapshot -> snapshot
      _absent_or_malformed -> %{}
    end
  end

  defp scoped(grant, opts) do
    case Filters.scope(grant, Keyword.take(opts, [:scope])) do
      {:ok, scope} -> {:ok, scope}
      {:error, errors} -> {:error, {:validation, errors}}
    end
  end

  @spec fetched(module(), String.t(), keyword()) ::
          {:ok, Submission.t()} | {:error, error()}
  defp fetched(store, id, opts) do
    case Authoring.checked(store.fetch_submission(id, opts), store) do
      {:ok, record} -> {:ok, record}
      {:error, error} -> {:error, error}
    end
  end

  @spec in_scope(Submission.t(), Filters.scope()) ::
          {:ok, Submission.t()} | {:error, error()}
  defp in_scope(record, scope) do
    case Filters.in_scope(Submission.context(record).scope, scope) do
      :ok -> {:ok, record}
      :out_of_scope -> {:error, :not_found}
      {:error, errors} -> {:error, {:validation, errors}}
    end
  end
end
