defmodule EhSurveys.Invitation do
  @moduledoc """
  A capability to fill something in: minted here, stored as a hash, redeemed
  once or a few times, and delivered by somebody else.

  Invitations are the one deliberate crossing of this library's scope line, and
  `docs/design.md` §3 draws the crossing precisely: **minting and validating a
  token is not distribution.** The library mints it, keeps only its hash,
  enforces uses and expiry, and hands the token back to the caller exactly
  once. The host delivers it. The line holds because nothing here ever learns a
  recipient's address, and there is no field for one.

  ## A token is a capability, not an identity

  Holding the token is the whole of the claim. That is why an invitation
  carries the attribution it will mint — a subject reference, an operator, an
  identity method, a scope, a `one_per` setting — rather than a user: redeeming
  it produces an `EhSurveys.Grant`, and the grant is what the record is
  attributed to.

  It also means the token has to be unguessable and short-lived, and both are
  enforced rather than advised. `mint/1` draws 32 bytes from the system's
  cryptographic source, and an expiry is required for the reason
  `EhSurveys.Draft` requires one: a capability that outlives its purpose is
  precisely the thing nobody decided to keep.

  ## Only the hash is stored, and a plain digest is the right hash

  The struct holds `token_hash` and there is no field the raw token could go
  in, so a store cannot persist one by accident and `Inspect` cannot print one.
  `mint/1` is the only function that has ever seen it.

  The hash is a single SHA-256, tagged by `EhSurveys.Integrity` — **not** a
  password hash, and deliberately not. Key stretching exists to make guessing a
  low-entropy secret expensive; this secret has 256 bits of entropy from a
  CSPRNG, so there is nothing to guess and stretching would buy nothing but
  latency on every redemption. What tagging buys is the same thing it buys for
  a record: adding an algorithm later is additive rather than a migration.

  ## Redeeming is a decrement, and the decrement is the store's

  `redeem/2` is the pure half: it checks the state and produces the grant and
  the invitation as it now stands. It cannot be the enforcement on its own,
  because two redemptions of a one-use invitation that both read the same state
  both pass. `EhSurveys.InvitationStore` does it as one statement, which is
  what makes "one use" true under concurrency.

  ## Examples

      iex> {:ok, invitation, token} = EhSurveys.Invitation.mint(%{
      ...>   id: "inv_1",
      ...>   definition_slug: "intake",
      ...>   identity_method: "invitation",
      ...>   expires_at: ~U[2030-01-01 00:00:00Z]
      ...> })
      iex> {invitation.uses_remaining, invitation.max_uses, byte_size(token)}
      {1, 1, 43}
      iex> invitation.token_hash == EhSurveys.Invitation.token_hash(token)
      true

  """

  alias EhSurveys.Grant
  alias EhSurveys.Integrity
  alias EhSurveys.Key

  @token_bytes 32

  @enforce_keys [:id, :definition_slug, :token_hash, :identity_method, :expires_at]

  defstruct [
    :id,
    :definition_slug,
    :definition_version,
    :token_hash,
    :subject_ref,
    :operator_ref,
    :identity_method,
    :expires_at,
    :created_at,
    :revoked_at,
    scope: nil,
    one_per: :none,
    max_uses: 1,
    uses_remaining: 1
  ]

  @typedoc "An error in the shape a changeset uses, as the rest of the library returns."
  @type error :: {atom(), {String.t(), keyword()}}

  @typedoc """
  Why an invitation cannot be redeemed. Three different facts, and a host tells
  a holder three different things: try again with a fresh link, this one has
  already been used, this one was called back.
  """
  @type refusal :: :expired | :exhausted | :revoked

  @type t :: %__MODULE__{
          id: String.t(),
          definition_slug: String.t(),
          definition_version: pos_integer() | nil,
          token_hash: Integrity.tagged(),
          subject_ref: String.t() | nil,
          operator_ref: String.t() | nil,
          identity_method: String.t(),
          expires_at: DateTime.t(),
          created_at: DateTime.t(),
          revoked_at: DateTime.t() | nil,
          scope: map() | nil,
          one_per: Grant.one_per(),
          max_uses: pos_integer(),
          uses_remaining: non_neg_integer()
        }

  @doc """
  How many bytes of entropy a token carries.

  ## Examples

      iex> EhSurveys.Invitation.token_bytes()
      32

  """
  @spec token_bytes() :: pos_integer()
  def token_bytes, do: @token_bytes

  @doc """
  Mints an invitation and returns the token **once**.

  `{:ok, invitation, token}`. The token is the only copy: it is not in the
  invitation, it is not written anywhere by this library, and there is no
  function that recovers it from what is stored. A caller that loses it mints
  another one.

  ## Attributes

    * `:id` — the invitation's identifier, supplied by whatever stores it. This
      library mints no identifiers; it mints the secret, which is a different
      thing.
    * `:definition_slug` — what this invitation is good for. Required.
    * `:definition_version` — pin it to one version, or `nil` for whatever is
      published when it is redeemed. `nil` is the useful default: an invitation
      sent on Monday should not stop working because a new version was
      published on Tuesday.
    * `:identity_method` — how a host describes being identified by holding a
      token. Required, and it reaches the record.
    * `:expires_at` or `:ttl` — one of them is required, in the shape
      `EhSurveys.Draft` uses.
    * `:max_uses` — how many redemptions it is good for. Defaults to 1, which
      is the safe answer and the common one.
    * `:subject_ref`, `:operator_ref`, `:scope`, `:one_per` — the attribution
      the grant will carry.
    * `:created_at` — defaults to now, in UTC.
  """
  @spec mint(map() | keyword()) :: {:ok, t(), String.t()} | {:error, [error()]}
  def mint(attrs) do
    attrs = Map.new(attrs)
    token = new_token()

    with {:ok, created_at} <- created_at(attrs),
         {:ok, expires_at} <- expiry(attrs, created_at),
         {:ok, max_uses} <- max_uses(attrs) do
      invitation =
        struct!(
          __MODULE__,
          attrs
          |> Map.drop([:ttl, :token_hash, :uses_remaining, :revoked_at])
          |> Map.merge(%{
            token_hash: token_hash(token),
            created_at: created_at,
            expires_at: expires_at,
            max_uses: max_uses,
            uses_remaining: max_uses,
            revoked_at: nil
          })
        )

      case validate(invitation) do
        [] -> {:ok, invitation, token}
        errors -> {:error, errors}
      end
    end
  end

  @doc """
  The tagged digest a token is stored and looked up by.

  A store finds an invitation **by** this value rather than comparing it, which
  is what keeps redemption free of a timing question: the lookup is an index
  probe on a digest the holder already knows.

  ## Examples

      iex> EhSurveys.Invitation.token_hash("not-a-real-token")
      "sha256:c4afaac67e1e5c2a2d578d8eee65b5abad08ae7dea98d619fd966250ea700609"

  """
  @spec token_hash(String.t()) :: Integrity.tagged()
  def token_hash(token) when is_binary(token), do: Integrity.digest(token)

  @doc """
  Every reason an invitation is not one this library would have minted.

  `[]` for a valid one. A store reading a row asks this, because a row can be
  edited and a struct can be assembled by hand.
  """
  @spec errors(term()) :: [error()]
  def errors(%__MODULE__{} = invitation), do: validate(invitation)

  def errors(_term), do: [invitation: {"must be an %{struct}", [struct: __MODULE__]}]

  @doc """
  Whether this invitation may be redeemed at this moment, and why not.

  Checked in the order a holder would want to hear about: revoked beats
  expired beats exhausted, because a called-back invitation is a decision
  somebody made and the other two are just time and arithmetic.

  ## Examples

      iex> {:ok, invitation, _token} = EhSurveys.Invitation.mint(%{
      ...>   id: "inv_1", definition_slug: "intake", identity_method: "invitation",
      ...>   expires_at: ~U[2030-01-01 00:00:00Z]})
      iex> EhSurveys.Invitation.check(invitation, ~U[2031-01-01 00:00:00Z])
      {:error, :expired}

  """
  @spec check(t(), DateTime.t()) :: :ok | {:error, refusal()}
  def check(%__MODULE__{} = invitation, now) do
    cond do
      not is_nil(invitation.revoked_at) -> {:error, :revoked}
      DateTime.compare(now, invitation.expires_at) != :lt -> {:error, :expired}
      invitation.uses_remaining < 1 -> {:error, :exhausted}
      true -> :ok
    end
  end

  @doc """
  Spends one use, and returns the grant it mints and the invitation as it now
  stands.

  **The pure half.** Two callers holding the same invitation both pass, which
  is why `EhSurveys.InvitationStore.redeem_invitation/3` does the decrement as one
  statement and this is what it applies afterwards.
  """
  @spec redeem(t(), DateTime.t()) :: {:ok, Grant.t(), t()} | {:error, refusal() | [error()]}
  def redeem(%__MODULE__{} = invitation, now) do
    with :ok <- check(invitation, now),
         {:ok, grant} <- grant(invitation) do
      {:ok, grant, %{invitation | uses_remaining: invitation.uses_remaining - 1}}
    end
  end

  @doc """
  Calls an invitation back, so that holding the token stops meaning anything.

  Revoking an already-revoked invitation keeps the first moment: when it
  stopped being good is a fact, and the second call is somebody clicking twice.
  """
  @spec revoke(t(), DateTime.t()) :: t()
  def revoke(%__MODULE__{revoked_at: nil} = invitation, at), do: %{invitation | revoked_at: at}
  def revoke(%__MODULE__{} = invitation, _at), do: invitation

  @doc """
  The grant redeeming this invitation produces.

  Public because a host showing "this link will let you answer as …" needs it
  without spending a use.
  """
  @spec grant(t()) :: {:ok, Grant.t()} | {:error, [error()]}
  def grant(%__MODULE__{} = invitation) do
    Grant.new(
      subject_ref: invitation.subject_ref,
      operator_ref: invitation.operator_ref,
      identity_method: invitation.identity_method,
      scope: invitation.scope,
      one_per: invitation.one_per
    )
  end

  # --- minting ---------------------------------------------------------------

  # 32 bytes from the system CSPRNG, in the URL-safe alphabet without padding —
  # so a token survives being a path segment, a query parameter and a
  # double-clicked selection without anything having to escape it.
  defp new_token do
    @token_bytes
    |> :crypto.strong_rand_bytes()
    |> Base.url_encode64(padding: false)
  end

  defp created_at(attrs) do
    case Map.get(attrs, :created_at) do
      nil -> {:ok, DateTime.utc_now()}
      %DateTime{} = moment -> {:ok, moment}
      _other -> {:error, [created_at: {"must be a %{struct}, or absent", [struct: DateTime]}]}
    end
  end

  defp expiry(attrs, created_at) do
    case {Map.get(attrs, :ttl), Map.get(attrs, :expires_at)} do
      {nil, %DateTime{} = expires_at} ->
        after_creation(expires_at, created_at)

      {nil, nil} ->
        {:error, [expires_at: {"needs %{options}", [options: ":ttl or :expires_at"]}]}

      {nil, _other} ->
        {:error, [expires_at: {"must be a %{struct}", [struct: DateTime]}]}

      {ttl, nil} ->
        from_ttl(ttl, created_at)

      {_ttl, _expires_at} ->
        {:error, [expires_at: {"is already set by %{options}", [options: ":ttl"]}]}
    end
  end

  defp after_creation(expires_at, created_at) do
    if DateTime.compare(expires_at, created_at) == :gt do
      {:ok, expires_at}
    else
      {:error, [expires_at: {"is not after the invitation was minted", []}]}
    end
  end

  @units %{minutes: 60, hours: 3600, days: 86_400}

  defp from_ttl({unit, amount}, from)
       when is_integer(amount) and amount > 0 and is_map_key(@units, unit) do
    {:ok, DateTime.add(from, amount * Map.fetch!(@units, unit), :second)}
  end

  defp from_ttl(_ttl, _from) do
    {:error, [ttl: {"must be %{shape}", [shape: "{:minutes | :hours | :days, positive integer}"]}]}
  end

  defp max_uses(attrs) do
    case Map.get(attrs, :max_uses, 1) do
      uses when is_integer(uses) and uses > 0 -> {:ok, uses}
      _other -> {:error, [max_uses: {"must be a positive integer", []}]}
    end
  end

  # --- validation ------------------------------------------------------------

  defp validate(%__MODULE__{} = invitation) do
    Enum.concat([
      identifier(invitation.id, :id),
      slug(invitation.definition_slug),
      version(invitation.definition_version),
      digest(invitation.token_hash),
      moment(invitation.expires_at, :expires_at),
      moment(invitation.created_at, :created_at),
      revoked(invitation.revoked_at),
      uses(invitation),
      granted(invitation)
    ])
  end

  defp identifier(value, _field) when is_binary(value) and value != "", do: []

  defp identifier(_value, field) do
    [{field, {"is required, and is assigned by whatever stores the invitation", []}}]
  end

  defp slug(value) do
    if Key.valid?(value) do
      []
    else
      [definition_slug: {"must match %{pattern}", [pattern: Key.pattern()]}]
    end
  end

  defp version(nil), do: []
  defp version(value) when is_integer(value) and value > 0, do: []

  defp version(_value) do
    [definition_version: {"must be a positive integer, or absent for the published version", []}]
  end

  defp digest(value) do
    case Integrity.split(value) do
      {:ok, algorithm, _hex} ->
        if algorithm in Integrity.algorithms() do
          []
        else
          [
            token_hash:
              {"names %{algorithm}, which this version cannot compute", [algorithm: algorithm]}
          ]
        end

      :error ->
        [token_hash: {"must be a tagged digest of the token", []}]
    end
  end

  defp moment(%DateTime{}, _field), do: []
  defp moment(_value, field), do: [{field, {"must be a %{struct}", [struct: DateTime]}}]

  defp revoked(nil), do: []
  defp revoked(%DateTime{}), do: []

  defp revoked(_value) do
    [revoked_at: {"must be a %{struct}, or absent", [struct: DateTime]}]
  end

  defp uses(%__MODULE__{max_uses: max, uses_remaining: remaining})
       when is_integer(max) and max > 0 and is_integer(remaining) and remaining >= 0 and
              remaining <= max,
       do: []

  defp uses(%__MODULE__{max_uses: max, uses_remaining: remaining}) do
    [
      uses_remaining:
        {"is %{remaining} of %{max}, and a count of uses runs from zero to the maximum",
         [remaining: inspect(remaining), max: inspect(max)]}
    ]
  end

  # The grant is what redemption produces, so an invitation that could not mint
  # one is an invitation that fails at the moment somebody clicks it. It is
  # also the only check of the attribution: the references, the identity method
  # and the scope belong to the grant, and checking them here as well would
  # report every one of them twice.
  defp granted(%__MODULE__{} = invitation) do
    case grant(invitation) do
      {:ok, _grant} -> []
      {:error, errors} -> errors
    end
  end

  defimpl Inspect do
    import Inspect.Algebra

    # Neither the hash nor the attribution reaches a log line. The hash is the
    # key to a capability table and the references identify somebody; an
    # invitation is exactly the struct an error tracker would print while a
    # host was debugging why a link did not work.
    def inspect(invitation, opts) do
      fields = %{
        id: invitation.id,
        definition: invitation.definition_slug,
        token_hash: "redacted",
        identity_method: invitation.identity_method,
        uses_remaining: invitation.uses_remaining,
        max_uses: invitation.max_uses,
        expires_at: invitation.expires_at,
        revoked_at: invitation.revoked_at
      }

      concat(["#EhSurveys.Invitation<", to_doc(fields, opts), ">"])
    end
  end
end
