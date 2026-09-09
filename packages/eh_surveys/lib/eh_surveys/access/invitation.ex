defmodule EhSurveys.Access.Invitation do
  @moduledoc """
  Holding a token is the authorisation.

  The third shipped adapter, and the one that actually does something: it takes
  the token a holder presented, spends one use of it through an
  `EhSurveys.InvitationStore`, and returns the grant the invitation was minted
  with. Everything about *what* that grant says was decided when the invitation
  was minted; this adapter decides only whether the token is still good.

  ## Its context is a shape, and that is not a contradiction

  `EhSurveys.Access` never inspects a context — it passes it through untouched,
  and the suite proves it with a term the library has no clause for. An
  *adapter* is the other side of that: reading the context is the whole of its
  job, and `EhSurveys.Access.Deny` and `EhSurveys.Access.Public` ignoring it is
  the exception rather than the rule.

  So this adapter documents the context it reads, and `context/3` builds one:

      context = EhSurveys.Access.Invitation.context(token, MyApp.Store, repo: MyApp.Repo)

      EhSurveys.Access.authorize({:open_draft, "intake"}, context, config: config)

  Three keys, and nothing else is looked at: `:token`, `:store` and
  `:store_opts`. A context missing any of them is a **refusal**, not a crash —
  an authorisation component that raised on a malformed request would turn a
  bad link into a 500.

  ## What it grants, and what it does not

  `:open_draft`, `:continue_draft` and `:complete` — the actions of filling
  something in, which is what an invitation invites somebody to do. It refuses
  everything else, including the three authoring actions, for the reason
  `EhSurveys.Access.Public` refuses them: those are a different authority, and
  a link in an email is not how a host decides who may supersede a signed
  record, read everybody's answers, erase one or publish a form.

  It refuses by allow-list, so an action added later is refused here without
  this file being edited — which is how `:erase` arrived refused (ADR 0023).

  ## A use is spent per authorisation

  Every authorised action spends one, so a single-use invitation authorises one
  action rather than one fill. That is deliberate and it is the conservative
  reading: an invitation good for `{:open_draft, …}` and then `{:complete, …}`
  is one whose `max_uses` says so, which makes "how many things may this link
  do" a number the host chose rather than a consequence of how many times the
  library happens to ask.

  A host driving a whole fill from one authorisation is `EhSurveys.Runner`,
  which holds the grant across the fill and does not ask again;
  `EhSurveys.Fill` asks once per durable operation, which is what a link good
  for one page load rather than one fill means.

  ## Examples

      iex> EhSurveys.Access.Invitation.authorize({:open_draft, "intake"}, %{})
      {:error, {:invalid_context, :token}}

      iex> EhSurveys.Access.Invitation.authorize({:read, "sub_1"}, %{})
      {:error, {:not_invited, :read}}

  """

  @behaviour EhSurveys.Access

  @filling [:open_draft, :continue_draft, :complete]

  @typedoc """
  What this adapter reads out of the context, and all it reads.
  """
  @type context :: %{
          token: String.t(),
          store: module(),
          store_opts: keyword()
        }

  @doc """
  Builds the context this adapter reads.

  ## Examples

      iex> EhSurveys.Access.Invitation.context("tok", MyApp.Store, repo: MyApp.Repo)
      %{token: "tok", store: MyApp.Store, store_opts: [repo: MyApp.Repo]}

  """
  @spec context(String.t(), module(), keyword()) :: context()
  def context(token, store, store_opts \\ []) do
    %{token: token, store: store, store_opts: store_opts}
  end

  @doc """
  The three actions this adapter grants.

  ## Examples

      iex> EhSurveys.Access.Invitation.granted()
      [:open_draft, :continue_draft, :complete]

  """
  @spec granted() :: [atom()]
  def granted, do: @filling

  @impl EhSurveys.Access
  def authorize({action, _reference}, context) when action in @filling do
    with {:ok, token, store, opts} <- read(context) do
      redeem(store, token, opts)
    end
  end

  def authorize({action, _reference}, _context), do: {:error, {:not_invited, action}}

  defp redeem(store, token, opts) do
    case store.redeem_invitation(token, DateTime.utc_now(), opts) do
      {:ok, grant, _invitation} -> {:ok, grant}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:invalid_store, store, other}}
    end
  end

  # Each key is named in its own refusal, because "invalid context" with no
  # detail is a message a host reads three times while adding one key at a time.
  defp read(context) when is_map(context) and not is_struct(context) do
    with {:ok, token} <- token(context),
         {:ok, store} <- store(context) do
      {:ok, token, store, Map.get(context, :store_opts, [])}
    end
  end

  defp read(_context), do: {:error, {:invalid_context, :not_a_map}}

  defp token(context) do
    case Map.get(context, :token) do
      token when is_binary(token) and token != "" -> {:ok, token}
      _absent -> {:error, {:invalid_context, :token}}
    end
  end

  defp store(context) do
    case Map.get(context, :store) do
      store when is_atom(store) and not is_nil(store) -> loaded(store)
      _absent -> {:error, {:invalid_context, :store}}
    end
  end

  # A module name is an atom whether or not anything of that name exists, so a
  # mistyped one would otherwise raise `UndefinedFunctionError` out of a
  # function documented to refuse a context it cannot read.
  # `EhSurveys.Access` asks the same question of the adapter it is about to
  # call; a store is no different for being one call further along.
  defp loaded(store) do
    if Code.ensure_loaded?(store) and function_exported?(store, :redeem_invitation, 3) do
      {:ok, store}
    else
      {:error, {:invalid_context, :store}}
    end
  end
end
