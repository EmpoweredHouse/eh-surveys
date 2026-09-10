defmodule EhSurveys.Timestamp do
  @moduledoc """
  One RFC 3161 token over one record's digest, together with the material it
  will be verified against after the authority is gone.

  **Two things to store, not one.** `M29` established why, and
  `docs/design.md` §2.2 records it: a stored token is *not verifiable on its
  own*. The certificate it was signed under expires, the trust anchor is never
  inside the token, and a token with `certReq` false carries no certificate at
  all. So a timestamp is the token **and** the chain, written together, in the
  same transaction, beside the record.

  ## It is data, and that is what makes it core

  Nothing here parses a token, reads a certificate or calls `:public_key`.
  Building one of these needs a digest, some bytes and a moment.
  `EhSurveys.Tsa` in the optional package is what produces one — it is the half
  that can parse — and this is the half a store writes and reads. That split is
  ADR 0030's seam seen from the storage side, and it is why `:signed` still
  needs no install.

  ## Why the archive is here rather than in configuration

  A trust anchor in `config.exs` would be an anchor that changes when somebody
  edits a file, and a record has to verify against the anchor that was valid
  **when it was stamped** rather than against whatever the deployment trusts
  this year. It is the same reasoning `canon-v1` §6.2 gives for putting
  `assurance` inside the payload: a record states its own terms rather than
  depending on a value that may have moved on.

  `anchors` and `certificates` are two fields rather than one pool, and the
  distinction is load-bearing. An anchor is trusted because a host decided to
  trust it; a certificate is *believed* because a chain leads to an anchor.
  Collapsing them would make an archived intermediate a trust anchor by
  accident, which is the one mistake in this area that turns a verification
  into a formality — and the anchor is never taken from the response, because
  a self-signed certificate that arrived with the thing it vouches for vouches
  for nothing.

  ## What is not a field, and why

  **The token's own facts.** `policy`, `serial`, `accuracy`, the text
  `genTime` was written as, the signature algorithm: every one of them is
  inside the token, covered by its signature, and derivable by parsing the
  bytes this struct carries. A column for any of them would be a second, worse
  copy of a fact the token already states — and `EhSurveys.Tsa`'s verdict
  reports all of them, from the token, on every verification.

  `gen_time` is the exception and is here for the reason `answers`' generated
  columns exist: it is what a store must be able to *order and index* by, and
  parsing ASN.1 in SQL is not a plan. It is a projection, written by the
  package that has just parsed it, truncated to microseconds, and the token
  stays authoritative — ADR 0030's point about `genTime` having no fixed
  width is honoured by keeping the authority's own text where the authority
  put it rather than reformatting it into a column of ours.

  **A clock.** Certificate validity is judged at the token's `genTime`, which
  is inside the token. An archive recording "this was valid at" would be an
  archive that can be wrong about it.

  **The record's bytes.** `EhSurveys.Submission` holds them; a copy here would
  be a second source of truth about what was stamped, which is what `M22`
  refused for the evidence bundle.

  **Revocation information.** Not because it does not matter. ADR 0031 decides
  what `:timestamped` therefore claims, and `docs/design.md` §1.1 says it: this
  rung proves the content existed no later than a stated moment, and does
  **not** prove the signing authority was in good standing at that moment. A
  field nothing reads would make this archive look complete while changing
  nothing.

  ## Inspect redacts

  A timestamp carries a digest of a record, which is pseudonymous rather than
  anonymous (ADR 0022), and several kilobytes of certificate. The leak that
  actually happens is an error tracker printing a struct, so this reports sizes
  — the same discipline `EhSurveys.Submission` and `EhSurveys.Verification.Seal`
  keep.
  """

  alias EhSurveys.Integrity

  @enforce_keys [
    :submission_id,
    :digest,
    :token,
    :anchors,
    :certificates,
    :gen_time,
    :stamped_at
  ]

  defstruct [:submission_id, :digest, :token, :anchors, :certificates, :gen_time, :stamped_at]

  @type t :: %__MODULE__{
          submission_id: String.t(),
          digest: Integrity.tagged(),
          token: binary(),
          anchors: [binary()],
          certificates: [binary()],
          gen_time: DateTime.t(),
          stamped_at: DateTime.t()
        }

  @typedoc "An error in the shape a changeset uses."
  @type error :: {atom(), {String.t(), keyword()}}

  @doc """
  Builds a timestamp, validating every part of it.

  `:stamped_at` defaults to now — it is when *this library* obtained the token,
  which is a fact about our own storage and not a claim about time. The moment
  the token asserts is `:gen_time`, and nothing here improves on it.

  Both certificate lists must be non-empty, and that is a rule rather than a
  convenience. ADR 0030's archival list is three certificates and every one of
  them was shown to matter by withholding it: without an anchor nothing leads
  to something trusted, and without the signer there is nothing to verify the
  signature with — a token carries that only if `certReq` was true, which is a
  request-time choice somebody made years ago. A timestamp that could be
  stored with an empty archive is a timestamp that can stop verifying without
  anything having gone wrong.

  ## Examples

      iex> {:ok, timestamp} =
      ...>   EhSurveys.Timestamp.new(%{
      ...>     submission_id: "sub_1",
      ...>     digest: EhSurveys.Integrity.digest("bytes"),
      ...>     token: <<0x30, 0x00>>,
      ...>     anchors: [<<0x30, 0x01>>],
      ...>     certificates: [<<0x30, 0x02>>],
      ...>     gen_time: ~U[2026-09-10 08:00:00.000000Z],
      ...>     stamped_at: ~U[2026-09-10 08:00:01.000000Z]
      ...>   })
      iex> timestamp.submission_id
      "sub_1"

      iex> EhSurveys.Timestamp.new(%{
      ...>   submission_id: "sub_1",
      ...>   digest: "not-tagged",
      ...>   token: <<0x30, 0x00>>,
      ...>   anchors: [],
      ...>   certificates: [<<0x30, 0x02>>],
      ...>   gen_time: ~U[2026-09-10 08:00:00Z],
      ...>   stamped_at: ~U[2026-09-10 08:00:00Z]
      ...> })
      {:error,
       [
         digest: {"must be a tagged digest, as %{example}", [example: "sha256:<hex>"]},
         anchors: {"must hold at least one DER certificate", []}
       ]}

  """
  @spec new(keyword() | map()) :: {:ok, t()} | {:error, [error()]}
  def new(attrs) do
    timestamp = struct!(__MODULE__, defaults(attrs))

    case validate(timestamp) do
      [] -> {:ok, timestamp}
      errors -> {:error, errors}
    end
  end

  @doc """
  Every reason a term is not a usable timestamp, in the shape a changeset uses.

  `[]` means it is one. Public because a store validates what it read back
  without rebuilding it, the way the rest of this library does.

  ## Examples

      iex> EhSurveys.Timestamp.validate(%{token: "not a struct"})
      [timestamp: {"must be a %{struct}", [struct: EhSurveys.Timestamp]}]

  """
  @spec validate(term()) :: [error()]
  def validate(%__MODULE__{} = timestamp) do
    text(:submission_id, timestamp.submission_id) ++
      tagged(:digest, timestamp.digest) ++
      der(:token, timestamp.token) ++
      chain(:anchors, timestamp.anchors) ++
      chain(:certificates, timestamp.certificates) ++
      moment(:gen_time, timestamp.gen_time) ++
      moment(:stamped_at, timestamp.stamped_at)
  end

  def validate(_other), do: [timestamp: {"must be a %{struct}", [struct: __MODULE__]}]

  @doc """
  The same timestamp with both moments normalised the way a stored one is.

  `new/1` does this on the way in, and this is the same thing for a struct
  somebody built by hand — which `validate/1` accepts, and which the two store
  adapters would otherwise disagree about. A `timestamptz(6)` column answers
  with six fractional digits whatever went in, so a caller who wrote
  `~U[...500Z]` and reads back `~U[...500000Z]` has two terms naming one
  instant; a store comparing them to decide whether a repeated write is the
  *same* timestamp would call an idempotent retry a conflict.

  So a store normalises what it was handed before comparing it, and both
  adapters normalise identically because both call this.

  ## Examples

      iex> {:ok, timestamp} =
      ...>   EhSurveys.Timestamp.new(%{
      ...>     submission_id: "sub_1",
      ...>     digest: EhSurveys.Integrity.digest("bytes"),
      ...>     token: <<0x30, 0x00>>,
      ...>     anchors: [<<0x30, 0x01>>],
      ...>     certificates: [<<0x30, 0x02>>],
      ...>     gen_time: ~U[2026-09-10 08:00:00Z]
      ...>   })
      iex> EhSurveys.Timestamp.stored(%{timestamp | gen_time: ~U[2026-09-10 08:00:00.5Z]}).gen_time
      ~U[2026-09-10 08:00:00.500000Z]

  """
  @spec stored(t()) :: t()
  def stored(%__MODULE__{} = timestamp) do
    %{
      timestamp
      | gen_time: moment_as_stored(timestamp.gen_time),
        stamped_at: moment_as_stored(timestamp.stamped_at)
    }
  end

  @doc """
  The tagged digest of the token's own bytes, which is what identifies it.

  Derived rather than stored, and both halves of that matter. Derived, because
  a stored copy is a field that can disagree with the bytes beside it — a
  timestamp whose identity could be wrong about which token it is would be
  worse than no identity at all. And it is the identity because the thing has
  no other one: an authority's serial number is unique to that authority, and
  two authorities may hand out the same one. A token is what it is.

  It is also what makes storing one **idempotent**: re-storing a token the
  store already has is the same row, and a re-stamp is a different token and
  therefore a different one. See `EhSurveys.Store.put_timestamp/2`.

  ## Examples

      iex> {:ok, timestamp} =
      ...>   EhSurveys.Timestamp.new(%{
      ...>     submission_id: "sub_1",
      ...>     digest: EhSurveys.Integrity.digest("bytes"),
      ...>     token: <<0x30, 0x00>>,
      ...>     anchors: [<<0x30, 0x01>>],
      ...>     certificates: [<<0x30, 0x02>>],
      ...>     gen_time: ~U[2026-09-10 08:00:00Z],
      ...>     stamped_at: ~U[2026-09-10 08:00:00Z]
      ...>   })
      iex> EhSurveys.Timestamp.token_digest(timestamp)
      "sha256:e4f60d0aa6d7f3d3b6a6494b1c861b99f649c6f9ec51abaf201b20f297327c95"

  """
  @spec token_digest(t()) :: Integrity.tagged()
  def token_digest(%__MODULE__{token: token}), do: Integrity.digest(token)

  defp defaults(attrs) when is_list(attrs), do: defaults(Map.new(attrs))

  defp defaults(attrs) when is_map(attrs) do
    attrs
    |> Map.put_new_lazy(:stamped_at, &DateTime.utc_now/0)
    |> Map.put_new(:certificates, [])
    |> Map.put_new(:anchors, [])
    |> Map.replace_lazy(:gen_time, &moment_as_stored/1)
    |> Map.replace_lazy(:stamped_at, &moment_as_stored/1)
  end

  # Both moments are normalised to UTC and to microsecond precision, the way
  # `EhSurveys.Store.Normalize.moment/2` normalises every other stored moment.
  # Without it a store would not answer `EhSurveys.Store`'s promise that a write
  # returns what the next read returns: a `timestamptz(6)` column hands back six
  # fractional digits whatever went in, and `~U[...755Z] == ~U[...755000Z]` is
  # false even though the two name the same instant.
  #
  # No information is lost — the precision field moves and the value does not —
  # and the authority's own text stays where the authority put it, inside the
  # token. Anything that is not a `DateTime` is left alone, so `validate/1` is
  # what refuses it.
  defp moment_as_stored(%DateTime{} = moment) do
    utc = DateTime.shift_zone!(moment, "Etc/UTC")

    %{utc | microsecond: {elem(utc.microsecond, 0), 6}}
  end

  defp moment_as_stored(other), do: other

  defp text(_field, value) when is_binary(value) and value != "", do: []
  defp text(field, _value), do: [{field, {"must be a non-empty string", []}}]

  defp tagged(field, value) do
    case Integrity.split(value) do
      {:ok, _algorithm, hex} when hex != "" -> []
      _other -> [{field, {"must be a tagged digest, as %{example}", [example: "sha256:<hex>"]}}]
    end
  end

  defp der(_field, value) when is_binary(value) and value != "", do: []
  defp der(field, _value), do: [{field, {"must be DER bytes", []}}]

  defp chain(field, [_ | _] = value) do
    if Enum.all?(value, &(is_binary(&1) and &1 != "")) do
      []
    else
      [{field, {"must hold DER certificates and nothing else", []}}]
    end
  end

  defp chain(field, _value), do: [{field, {"must hold at least one DER certificate", []}}]

  defp moment(_field, %DateTime{}), do: []
  defp moment(field, _value), do: [{field, {"must be a %{struct}", [struct: DateTime]}}]

  defimpl Inspect do
    import Inspect.Algebra

    alias EhSurveys.Timestamp

    def inspect(timestamp, opts) do
      fields = %{
        submission_id: timestamp.submission_id,
        digest: timestamp.digest,
        gen_time: timestamp.gen_time,
        token: redacted(timestamp.token),
        anchors: counted(timestamp.anchors),
        certificates: counted(timestamp.certificates)
      }

      concat(["#", inspect(Timestamp), "<", to_doc(fields, opts), ">"])
    end

    defp redacted(token) when is_binary(token), do: "#{byte_size(token)} bytes redacted"
    defp redacted(other), do: other

    # `length/1` on a struct nobody validated would raise, and an `Inspect`
    # implementation has to be **total**: the value most likely to be printed
    # is a half-built one, on the way to an error tracker. `validate/1` is what
    # refuses a chain that is not a list; this only has to survive one.
    defp counted(chain) when is_list(chain), do: length(chain)
    defp counted(other), do: other
  end
end
