defmodule EhSurveys.InvitationStore do
  @moduledoc """
  Storing capabilities: a third behaviour, because an invitation is neither a
  record nor a draft.

  `EhSurveys.Store` holds definitions and records, which are append-only and
  kept for years. `EhSurveys.DraftStore` holds fills in progress, which change
  constantly and expire. An invitation is a third shape again — written once,
  **decremented** under concurrency, expired, and then of no further interest —
  and a host may reasonably keep short-lived capabilities somewhere other than
  the tables its records are in.

  The outcomes are `EhSurveys.Store`'s four, unchanged, and everything that
  module says about them applies here.

  ## The decrement is the contract

  `EhSurveys.Invitation.redeem/2` is pure and therefore cannot be the
  enforcement: two callers holding the same one-use invitation both read
  `uses_remaining: 1` and both pass. This behaviour's `redeem_invitation/3` is
  where "one use" becomes true, and it has to be **one atomic operation** — a
  conditional
  decrement, not a read followed by a write. An implementation that reads,
  decides and then writes has not implemented this callback, and the
  conformance suite races two redemptions to say so.

  The same applies to expiry and revocation: they are conditions on the
  decrement, not checks performed before it.

  ## What a store must never do

  **Never write a raw token.** `EhSurveys.Invitation` has no field for one, so
  a store cannot do it by accident, and `redeem_invitation/3` takes the token
  only to hash it. A store that logged its parameters would log the token, so an
  implementation that logs statements must exclude this one or hash before it
  reaches the log.

  **Never return the token.** Nothing here does; `mint/1` returned it once, to
  the caller, and that copy is the only one.
  """

  alias EhSurveys.Grant
  alias EhSurveys.Invitation
  alias EhSurveys.Store

  @typedoc """
  Why a redemption was refused, beyond the four outcomes.

  `{:conflict, reason}` carries `EhSurveys.Invitation`'s three: `:expired`,
  `:exhausted` and `:revoked`. They are conflicts rather than validation errors
  because each is a fact about the stored invitation rather than about the
  token that was presented — the same token would have worked yesterday, or
  before somebody else used it.
  """
  @type refusal :: Invitation.refusal()

  @doc """
  Stores a newly minted invitation.

  Only the invitation: the token was returned by
  `EhSurveys.Invitation.mint/1` to whoever called it, and never reaches a
  store. An id already stored is `{:error, {:conflict, :content_differs}}`.
  """
  @callback put_invitation(Invitation.t(), Store.opts()) ::
              {:ok, Invitation.t()} | {:error, Store.error()}

  @doc """
  Reads an invitation by its identifier — for a host listing what it has
  issued, or showing one before it is spent.

  This is the **id**, not the token: a token is a secret a holder presents, and
  a lookup by id is administration. `{:error, :not_found}` when there is none.
  """
  @callback fetch_invitation(String.t(), Store.opts()) ::
              {:ok, Invitation.t()} | {:error, Store.error()}

  @doc """
  Spends one use of the invitation the token names, atomically, and returns the
  grant it mints with the invitation as it now stands.

  The token is hashed and the invitation is found **by** that hash, so nothing
  compares secrets and no timing question arises. A token naming nothing is
  `{:error, :not_found}` — the same answer as a token that never existed, which
  is what stops a holder from learning which of the two they have.

  `{:error, {:conflict, :expired | :exhausted | :revoked}}` for an invitation
  that is stored and is not good, and the three are distinguished because a
  host tells a holder three different things.
  """
  @callback redeem_invitation(String.t(), DateTime.t(), Store.opts()) ::
              {:ok, Grant.t(), Invitation.t()} | {:error, Store.error()}

  @doc """
  Calls an invitation back by its identifier, so that holding the token stops
  meaning anything.

  Revoking one already revoked keeps the first moment and succeeds: when it
  stopped being good is a fact, and the second call is somebody clicking twice.
  """
  @callback revoke_invitation(String.t(), DateTime.t(), Store.opts()) ::
              {:ok, Invitation.t()} | {:error, Store.error()}

  @doc """
  Deletes every invitation that had expired at the moment given, and returns
  how many.

  The moment is a parameter rather than "now" for the reason
  `EhSurveys.DraftStore.delete_expired_drafts/2` takes one: a sweep should be
  testable, and a host should be deliberate about clock skew across nodes.
  """
  @callback delete_expired_invitations(DateTime.t(), Store.opts()) ::
              {:ok, non_neg_integer()} | {:error, Store.error()}
end
