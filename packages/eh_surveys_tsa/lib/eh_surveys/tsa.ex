defmodule EhSurveys.Tsa do
  @moduledoc """
  RFC 3161 timestamping for `:timestamped` records: obtain a token over a
  record's digest, verify one years later against an archived chain, and
  re-stamp.

  This is the optional package ADR 0030's verdict bought. The seam falls at
  **transport**: `EhSurveys.Timestamp.Client` in the core is the round trip a
  host supplies, and everything here is the part no host should be asked to
  write — ASN.1, CMS, certificate-path validation, and the question of *which
  moment* a certificate's validity is judged at.

  ## Three functions, and which one a host calls

  `stamp/2` is for a host with no timestamp arrangement of its own: it builds
  the request, hands it to the configured client, and answers with a verified
  `EhSurveys.Timestamp` to store.

  `accept/3` is for a host that already buys timestamps from its own provider
  and holds the bytes. It verifies them against the record and answers the same
  struct. That is ADR 0030's honest deal rather than a hidden one — such a host
  needs nothing here to *obtain* a token and needs all of this to check what it
  holds.

  `verify/3` is the one that matters in ten years, and it is the reason the
  package exists at all: it takes a stored timestamp, the record's digest, and
  nothing else. No socket, no CRL fetch, no OCSP round trip, no
  operating-system trust store. A verification that reached the network would
  be a verification that stops working the year the authority's web server
  does.

  ## Certificate validity is judged at the token's `genTime`

  The single most consequential thing in this package.
  `:public_key.pkix_path_validation/3` has **no option** for the moment to
  judge validity at, and judges against `calendar:universal_time()` — right for
  a TLS handshake and wrong for a record. A record kept for thirty years
  outlives every certificate in its chain, so a verifier that asked about *now*
  would report every one of its own records as unverifiable on a Tuesday when a
  certificate quietly rolled over.

  So the caller answers the validity question itself, at `genTime`, and narrows
  exactly one `verify_fun` outcome having already answered it.
  `EhSurveys.Tsa.Verify` is where that is written down and
  `EhSurveys.Tsa.ExpiredTest` is where both directions are asserted over one
  token.

  ## Re-stamping is this module's `stamp/2` again

  There is no `restamp/2`, and its absence is the finding rather than an
  omission. A second token over the same record's same digest is a second row
  beside it (`EhSurveys.Store.put_timestamp/2`), the record does not move, and
  nothing about the operation differs from the first stamp. `canon-v1` §7.5
  already requires exactly that shape of a second digest over immutable bytes.

  What a re-stamp buys, and what it does not, is worth being plain about. It
  buys **independence**: a second authority's assertion over the same bytes, so
  a record does not rest on one authority surviving or one certificate being
  sound. It does **not** extend the earlier token's moment — a token taken in
  2036 proves the content existed no later than 2036, not 2026. Extending the
  earlier claim is an archive timestamp over the previous token, which is what
  the long-term validation profiles do, and it is not what this ships.

  ## What `:timestamped` does not prove

  `docs/design.md` §1.1, and the part that belongs here: this rung proves the
  content existed no later than a stated moment, within a stated tolerance
  where the token states one — and it does **not** prove the signing authority
  was in good standing at that moment. Nothing in the token says whether the
  signer's certificate had been revoked, and a revocation list consulted later
  does not settle it: a CRL speaks for the moment it was issued, and RFC 5280
  §5 permits a CA to drop an entry once the certificate has expired, so a later
  CRL that lists it proves it *was* revoked while one that does not proves
  nothing. ADR 0031 takes that decision and says what a host that needs more
  does instead.
  """

  alias EhSurveys.Config
  alias EhSurveys.Integrity
  alias EhSurveys.Submission
  alias EhSurveys.Timestamp
  alias EhSurveys.Tsa.Archive
  alias EhSurveys.Tsa.Request
  alias EhSurveys.Tsa.Token
  alias EhSurveys.Tsa.Verify

  @typedoc """
  Why a stamp or a verification did not succeed.

  Every reason is a tuple naming where it came from, so a caller can tell a
  record it should not have stamped from an authority that refused from a
  token that does not verify. A `{:client, reason}` carries the host's own
  reason untouched.
  """
  @type error ::
          {:record, term()}
          | {:client, term()}
          | {:config, term()}
          | {:response, term()}
          | {:token, term()}
          | term()

  @doc """
  Obtains a timestamp over a record's digest and verifies it before answering.

  The round trip is the configured `EhSurveys.Timestamp.Client`'s;
  `EhSurveys.Config` is where it is named, and nothing here learns the endpoint
  or the credentials.

  **A token that does not verify is not returned.** The whole value of the
  level is that a stored token verifies, and the cheapest moment to find out
  that one does not is before it is stored — so this checks the imprint, the
  signed attributes, the ESS attribute, the key usage, the chain to an archived
  anchor and the signature, at the token's own `genTime`, and answers an error
  rather than a struct.

  ## Options

    * `:anchors` — **required**, and the reason it is an argument rather than
      configuration. These are the trust anchors this record will be verified
      against for as long as it is kept, so they are archived with the token
      (`EhSurveys.Timestamp`). They are never taken from the response: a
      self-signed certificate that arrived with the thing it vouches for
      vouches for nothing.
    * `:certificates` — intermediates the host holds out of band, for an
      authority that does not send its own.
    * `:client_opts` — passed to the client untouched. The endpoint, the API
      key, the client certificate: whatever the host's client needs. Nothing
      here reads it.
    * `:config` — an `EhSurveys.Config`. Defaults to `EhSurveys.Config.resolve/1`.
    * `:nonce`, `:policy`, `:cert_req` — passed to `EhSurveys.Tsa.Request.build/2`.
      The nonce defaults to 64 random bits and the answer is refused if the
      authority does not echo it.
    * `:stamped_at` — when this library obtained the token. Defaults to now.
  """
  @spec stamp(Submission.t(), keyword()) :: {:ok, Timestamp.t()} | {:error, error()}
  def stamp(record, opts) do
    with {:ok, digest} <- stampable(record),
         {:ok, client} <- client(opts),
         {:ok, der, nonce} <- request(digest, opts),
         {:ok, response} <- ask(client, der, opts),
         {:ok, token} <- parsed(&Token.parse_response/1, response),
         :ok <- echoed(token, nonce) do
      accepted(record, digest, token, opts)
    end
  end

  @doc """
  Verifies a token the caller already holds and answers the timestamp to store.

  For a host with its own timestamp arrangement: the bytes may be the
  `TimeStampResp` its HTTP client received or a bare token it has had in a table
  for years, and `EhSurveys.Tsa.Token.parse_any/1` reads which without being
  told.

  Everything `stamp/2` checks is checked here, because `stamp/2` is this
  function after one call to a client. `:anchors` is required for the same
  reason and archived the same way; `:nonce` is not accepted, because a nonce
  defends a round trip this function did not make.
  """
  @spec accept(Submission.t(), binary(), keyword()) :: {:ok, Timestamp.t()} | {:error, error()}
  def accept(record, bytes, opts) when is_binary(bytes) do
    with {:ok, digest} <- stampable(record),
         {:ok, token} <- parsed(&Token.parse_any/1, bytes) do
      accepted(record, digest, token, opts)
    end
  end

  @doc """
  Verifies a stored timestamp against a digest, from archived material alone.

  The digest is the **record's**, and this function will not read one from the
  timestamp beside it. That is `canon-v1` §8.2's rule one layer up: a stored
  copy of what a token ought to bind to is not evidence that it does, and a
  verification against it would be a verification of a row against itself.
  Callers pass `EhSurveys.Submission.digest(record)`.

  ## Options

    * `:validity_at` — `:gen_time` (the default, and the only one to use in
      production) or `{:moment, DateTime.t()}`. See the note on the moment in
      this module's documentation and in `EhSurveys.Tsa.Verify`.

  ## What a success carries

  `EhSurveys.Tsa.Verify.Verdict` — the moment as the authority wrote it and as
  parsed, the stated tolerance or `nil` where the token stated none, the
  policy, the serial, the chain by common name, which certificates came from
  the token and which from the archive, and the moment validity was judged at.
  Reporting `genTime` without `accuracy` would claim a precision the token
  declined to.
  """
  @spec verify(Timestamp.t(), Integrity.tagged(), keyword()) ::
          {:ok, Verify.Verdict.t()} | {:error, error()}
  def verify(%Timestamp{} = timestamp, digest, opts \\ []) when is_binary(digest) do
    with {:ok, token} <- parsed(&Token.parse/1, timestamp.token) do
      Verify.verify(token, digest, Archive.of(timestamp), opts)
    end
  end

  # A record below `:timestamped` is refused before a request is built, not
  # after. Two reasons, and the second is the one that matters: a token filed
  # against such a record would assert evidence its own payload does not claim
  # (`docs/design.md` §1.3 — a level is raised on a new definition version,
  # never on a record), and a request that cannot be stored is a request
  # somebody paid an authority for.
  defp stampable(record) do
    level = Submission.assurance(record)

    cond do
      # `:timestamped` exactly, not "at least" it. `Assurance.satisfies?/2`
      # would admit `:qualified`, and every store refuses one — both adapters
      # and the database trigger require the level to be `:timestamped` — so
      # admitting it here would mean paying an authority for a token that
      # cannot then be filed, which is the failure this check exists to move
      # earlier rather than an example of it.
      level != :timestamped ->
        {:error, {:record, {:assurance, level}}}

      is_nil(Submission.id(record)) ->
        {:error, {:record, :unidentified}}

      is_nil(Submission.digest(record)) ->
        {:error, {:record, :not_sealed}}

      true ->
        {:ok, Submission.digest(record)}
    end
  end

  defp client(opts) do
    config = Keyword.get_lazy(opts, :config, &Config.resolve/0)

    cond do
      not Config.configured?(config, :timestamp_client) ->
        {:error, {:config, {:timestamp_client, :not_configured}}}

      not Config.usable?(config, :timestamp_client) ->
        {:error, {:config, {:timestamp_client, :not_a_client}}}

      true ->
        {:ok, config.timestamp_client}
    end
  end

  defp request(digest, opts) do
    case Request.build(digest, Keyword.take(opts, [:nonce, :policy, :cert_req])) do
      {:ok, der, nonce} -> {:ok, der, nonce}
      {:error, reason} -> {:error, {:record, reason}}
    end
  end

  # The host's reason travels back untouched, the way `EhSurveys.Access` passes
  # a refusal through: a timeout, a proxy error and a 503 want different
  # responses, and this library cannot tell them apart on the host's behalf.
  defp ask(client, der, opts) do
    case client.request(der, Keyword.get(opts, :client_opts, [])) do
      {:ok, response} when is_binary(response) -> {:ok, response}
      {:error, reason} -> {:error, {:client, reason}}
      other -> {:error, {:client, {:not_an_answer, other}}}
    end
  end

  defp parsed(parser, bytes) do
    case parser.(bytes) do
      {:ok, token} -> {:ok, token}
      {:error, reason} -> {:error, {:token, reason}}
    end
  end

  # RFC 3161 §2.4.1: an authority that was sent a nonce must return it. It
  # defends the round trip and nothing after it — which is why no nonce is
  # archived, and why `accept/3` does not take one.
  defp echoed(_token, nil), do: :ok
  defp echoed(%Token{tst_info: %{nonce: nonce}}, nonce), do: :ok

  defp echoed(%Token{tst_info: %{nonce: given}}, expected),
    do: {:error, {:response, {:nonce, given, expected}}}

  # The archive that gets stored is the one the verification consumed — the
  # anchor it reached and the chain it climbed — rather than everything the
  # authority happened to send. The signer is in it whether or not the token
  # carries a copy: `certReq` was a request-time choice somebody made once, and
  # a record's proof should not depend on it years later.
  defp accepted(record, digest, token, opts) do
    archive =
      Archive.new(
        anchors: Keyword.get(opts, :anchors, []),
        certificates: Keyword.get(opts, :certificates, []) ++ token.certificates
      )

    with {:ok, verdict} <- Verify.verify(token, digest, archive, validity_at: :gen_time),
         {:ok, timestamp} <- built(record, digest, token, verdict, opts) do
      {:ok, timestamp}
    end
  end

  defp built(record, digest, token, verdict, opts) do
    attrs = [
      submission_id: Submission.id(record),
      digest: digest,
      token: token.der,
      anchors: verdict.archive.anchors,
      certificates: verdict.archive.certificates,
      gen_time: verdict.gen_time
    ]

    attrs =
      case Keyword.fetch(opts, :stamped_at) do
        {:ok, stamped_at} -> Keyword.put(attrs, :stamped_at, stamped_at)
        :error -> attrs
      end

    case Timestamp.new(attrs) do
      {:ok, timestamp} -> {:ok, timestamp}
      {:error, errors} -> {:error, {:token, {:unstorable, errors}}}
    end
  end
end
