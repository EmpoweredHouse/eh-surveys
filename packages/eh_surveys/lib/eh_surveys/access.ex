defmodule EhSurveys.Access do
  @moduledoc """
  The one question this library asks the host: **may this actor do this?**

  `docs/design.md` §3 separates three concerns and gives this library exactly
  one of them. Authentication — who is this? — is entirely the host's.
  Attribution — what identity is recorded? — is supplied once, at draft open.
  Authorization is the middle one, and the split is that **the library asks and
  the host answers**. There is no user entity here, no session, no role and no
  permission model, because a library that had one would be a second
  authorisation system for every host that already has one.

  ## Fail closed, and mean it

  With no `Access` implementation configured the answer is `EhSurveys.Access.Deny`
  and every action is refused. That is not a defensive default, it is the only
  one that is safe: a library that shipped a permissive default would grant
  access to every host that had not yet finished reading the documentation.

  The same rule covers the adapter itself. An adapter that returns something
  that is not `{:ok, grant}` or `{:error, reason}`, or a grant that is not one
  `EhSurveys.Grant` would have built, is a **refusal** — not a crash and not a
  pass. A host adapter is ordinary host code and will one day return `nil` from
  a `case` that missed a clause, and the only acceptable reading of `nil` from
  an authorisation component is no.

  ## The ten actions, and why `correct` is not `complete`

  `t:action/0` is a library tuple, and the set is closed: an action this module
  does not know is refused rather than passed to the adapter, so a typo in a
  caller cannot become a question the host answers by accident.

  Seven of them are about a fill and a record. Three are about a **definition**,
  and they are separate from each other for the reason `correct` is separate
  from `complete`: creating a form, editing a draft of one, and freezing a
  version everybody will answer are three authorities, and every organisation
  that authors forms has already decided they are. Folding them into one would
  force each host into whichever answer is wrong for it — and the wrong answer
  here is that whoever may fix a typo in a draft may also publish it.

  Reading a definition back is deliberately **not** an action. Reads are
  `EhSurveys.Results`', which owns the read vocabulary, its filters and its
  scope isolation; adding one here would be a read path with none of that.
  `{:read, reference}` is what it asks, and `t:action/0` says what the
  reference is.

  `{:correct, id}` is separate from `{:complete, id}` because correcting is a
  different authority from answering. A respondent may generally submit and
  generally may not revise a record afterwards; an operator may generally not
  answer on someone's behalf and may well be the only party permitted to file a
  correction. Folding them into one action forces every host into whichever
  answer is wrong for it, and the wrong answer is silent — a host that meant
  "the respondent may fix a typo" gets "the respondent may supersede a signed
  record", and finds out in a dispute.

  An authorised correction is still a **write**: it supersedes rather than
  edits, so nothing about `{:correct, id}` makes a sealed row mutable. The
  store refuses that independently, whatever this module said.

  **`{:export_evidence, id}` is the widest yes in this vocabulary**, and a host
  granting it should know that. `EhSurveys.Evidence.export/2` answers with the
  record's answers, the pinned question text the respondent saw, the captured
  signature geometry **and** the canonical bytes — everything `{:read, id}`
  hands out and more. It is asked *instead of* `{:read, id}` rather than as
  well as it, so that no host has to grant a collection read in order to permit
  one export (ADR 0028); the consequence is that this action stands alone, and
  an adapter granting it has granted the whole record. The grant's scope still
  applies, and a record outside it is not found rather than refused.

  `{:erase, id}` is the tenth and the only one added since ADR 0021 closed the
  set at nine. It is its own authority because nothing about permission to
  answer, revise or export implies permission to remove, and because erasure is
  the one irreversible operation here. It authorises the **decision** to erase;
  what may actually be erased is `EhSurveys.Erasure`'s answer, and a granted
  `{:erase, id}` does not make a sealed record removable (ADR 0022).

  Verification and orphan reporting ask **nothing**. They name no fill and no
  actor, they are whole-store sweeps a host runs from its own worker, and they
  return verdicts and reference counts rather than answers —
  `EhSurveys.Fill.sweep/2` established that reading and ADR 0023 records this
  one.

  ## The context is the host's, and is never looked at

  `context` is `term()`. This library has no clause for it, passes it through
  untouched, and never puts it in a message. A host passes its conn, its
  session, its actor struct, a tuple, `nil` — whatever it already has. The
  suite runs the whole thing with a context the library could not possibly
  understand, which is the only way to be sure.

  ## Examples

      iex> EhSurveys.Access.authorize({:open_draft, "intake"}, :whatever_the_host_has)
      {:error, {:denied, :no_access_implementation_is_configured}}

      iex> config = EhSurveys.Config.resolve(access: EhSurveys.Access.Public)
      iex> {:ok, grant} = EhSurveys.Access.authorize({:open_draft, "intake"}, nil, config: config)
      iex> {grant.subject_ref, grant.identity_method}
      {nil, "public"}

  """

  alias EhSurveys.Access.Deny
  alias EhSurveys.Config
  alias EhSurveys.Grant
  alias EhSurveys.Key

  @actions [
    :create_definition,
    :edit_definition,
    :publish_definition,
    :open_draft,
    :continue_draft,
    :complete,
    :correct,
    :read,
    :export_evidence,
    :erase
  ]

  @typedoc """
  What is being asked about. The four naming a definition — the three authoring
  actions and `{:open_draft, slug}` — carry a **slug**, which is a library
  identifier; the rest name whatever the host stored the thing under.

  A slug rather than a slug and a version, because the authority to edit a form
  does not usually change between its versions, and a host for which it does
  can read the version from its own context.

  **`:read` carries either**, and which one says what is being read: a slug for
  a page, a tally or a stream of a definition's records
  (`EhSurveys.Results.submissions/3` and its two siblings), and the record's own
  identifier for `EhSurveys.Results.submission/2`. There is no eleventh action
  for the difference — ADR 0023 closed this set and ADR 0024 records the
  reading — so an adapter that must tell the two apart is a host whose record
  ids are also valid slugs, and the answer to that is to mint ones that are
  not.
  """
  @type action ::
          {:create_definition, String.t()}
          | {:edit_definition, String.t()}
          | {:publish_definition, String.t()}
          | {:open_draft, String.t()}
          | {:continue_draft, String.t()}
          | {:complete, String.t()}
          | {:correct, String.t()}
          | {:read, String.t()}
          | {:export_evidence, String.t()}
          | {:erase, String.t()}

  @typedoc """
  Why an action was refused. All four mean **no**; they differ only in what a
  reader is told, and the difference is worth having because three of them
  describe a defect rather than a decision.

    * `{:denied, reason}` — the adapter said no, carrying its own reason
      untouched. The ordinary case.
    * `{:unknown_action, given}` — not one of the ten. The adapter was never
      asked.
    * `{:invalid_grant, errors}` — the adapter said yes and handed over
      something `EhSurveys.Grant` would not have built.
    * `{:invalid_adapter, module, given}` — the adapter answered with something
      that is not an outcome of this behaviour at all.
  """
  @type refusal ::
          {:denied, term()}
          | {:unknown_action, term()}
          | {:invalid_grant, [Grant.error()]}
          | {:invalid_adapter, module(), term()}

  @doc """
  Answers whether an actor may perform an action, and with what attribution.

  Return `{:ok, grant}` to permit it and `{:error, reason}` to refuse. The
  reason is the host's own and travels back to the host untouched, so it may be
  an atom, a changeset, a translated message — anything the host wants to see
  at the other end.

  Do not raise to refuse. An exception out of an authorisation component cannot
  be told from an exception out of a bug in it, and the two want different
  responses.
  """
  @callback authorize(action(), term()) :: {:ok, Grant.t()} | {:error, term()}

  @doc """
  Every action this library asks about.

  ## Examples

      iex> EhSurveys.Access.actions()
      [:create_definition, :edit_definition, :publish_definition, :open_draft,
       :continue_draft, :complete, :correct, :read, :export_evidence, :erase]

  """
  @spec actions() :: [atom()]
  def actions, do: @actions

  @doc """
  Whether a term is one of the ten actions, in a shape this module would pass
  on.

  ## Examples

      iex> EhSurveys.Access.action?({:complete, "sub_1"})
      true

      iex> EhSurveys.Access.action?({:delete, "sub_1"})
      false

      iex> EhSurveys.Access.action?({:read, ""})
      false

  """
  @spec action?(term()) :: boolean()
  def action?({name, reference}) when name in @actions do
    is_binary(reference) and reference != ""
  end

  def action?(_term), do: false

  @doc """
  Asks the configured implementation, and refuses if anything at all is not
  right.

  ## Options

    * `:config` — an `EhSurveys.Config` struct. Defaults to
      `EhSurveys.Config.resolve/1`, which is the one place the application
      environment is read.

  The action is checked before the adapter is called, the answer is checked
  after, and the grant inside a successful answer is checked too. Each of those
  can only ever turn a yes into a no.
  """
  @spec authorize(action(), term(), keyword()) :: {:ok, Grant.t()} | {:error, refusal()}
  def authorize(action, context, opts \\ []) do
    with {:ok, config} <- take_config(opts),
         :ok <- known(action),
         {:ok, adapter} <- adapter(config) do
      ask(adapter, action, context)
    end
  end

  @doc """
  The implementation a configuration names, or `EhSurveys.Access.Deny`.

  Exposed because "which adapter is actually in force" is the first thing
  anybody asks when an authorisation surprises them, and the honest answer for
  an unconfigured host is a module rather than `nil`.

  ## Examples

      iex> EhSurveys.Access.adapter!(EhSurveys.Config.resolve([]))
      EhSurveys.Access.Deny

      iex> EhSurveys.Access.adapter!(EhSurveys.Config.resolve(access: EhSurveys.Access.Public))
      EhSurveys.Access.Public

  """
  @spec adapter!(Config.t()) :: module()
  def adapter!(%Config{} = config) do
    case adapter(config) do
      {:ok, module} -> module
      {:error, _refusal} -> Deny
    end
  end

  @doc """
  Whether a definition slug is one an action may name.

  The four definition actions carry a library identifier rather than a host
  one, so a caller building actions from user input has something to check
  against.

  ## Examples

      iex> EhSurveys.Access.slug?("intake")
      true

      iex> EhSurveys.Access.slug?("Intake Form")
      false

  """
  @spec slug?(term()) :: boolean()
  def slug?(slug), do: Key.valid?(slug)

  # --- asking ----------------------------------------------------------------

  defp ask(adapter, action, context) do
    case adapter.authorize(action, context) do
      {:ok, %Grant{} = grant} -> granted(grant)
      {:error, reason} -> {:error, {:denied, reason}}
      other -> {:error, {:invalid_adapter, adapter, other}}
    end
  end

  defp granted(grant) do
    case Grant.errors(grant) do
      [] -> {:ok, grant}
      errors -> {:error, {:invalid_grant, errors}}
    end
  end

  defp known(action) do
    if action?(action), do: :ok, else: {:error, {:unknown_action, action}}
  end

  # An unconfigured host is refused with a reason that says what to configure,
  # because "denied" with no explanation is how somebody concludes the library
  # is broken and reaches for a permissive adapter.
  defp adapter(%Config{access: nil}) do
    {:error, {:denied, :no_access_implementation_is_configured}}
  end

  defp adapter(%Config{access: module}) when is_atom(module) do
    if Code.ensure_loaded?(module) and function_exported?(module, :authorize, 2) do
      {:ok, module}
    else
      {:error, {:invalid_adapter, module, :does_not_implement_authorize_2}}
    end
  end

  defp adapter(%Config{access: other}) do
    {:error, {:invalid_adapter, EhSurveys.Access, other}}
  end

  defp take_config(opts) do
    case Keyword.get(opts, :config) do
      nil -> {:ok, Config.resolve()}
      %Config{} = config -> {:ok, config}
      other -> {:error, {:invalid_adapter, Config, other}}
    end
  end
end
