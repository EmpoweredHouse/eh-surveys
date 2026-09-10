defmodule EhSurveys.Timestamp.Client do
  @moduledoc """
  The one thing a host supplies for `:timestamped`: the round trip to a
  timestamp authority.

  `EhSurveys.Config` has read `:timestamp_client` since `M08`, and
  `EhSurveys.Definition.publish/2` has refused a `:timestamped` definition
  without one — while no module said what such a client must implement. This is
  that contract, and ADR 0030 is why it is here rather than in the optional
  package: the seam falls at **transport**, and this is the transport side of
  it.

  ## One callback, and why there is not a second

  Bytes in, bytes out. `EhSurveys.Tsa` in the optional package builds the
  request and parses the reply; nothing between the two is a host's problem,
  and nothing about the reply is.

  The temptation is a second callback — `verify/2`, or a `fetch_chain/1`. Both
  would be this library asking a host for ASN.1, which is precisely the deal
  ADR 0030 refused: no host should have to write a CMS verifier to check its
  own records. A host that implements this behaviour has written an HTTP
  `POST`. That is the whole obligation.

  ## What the library never sees

  The endpoint, and for a paid provider the API key, the HTTP credentials or
  the client certificate for mutual TLS. Those live in the host's own
  configuration and reach the client through `opts`, which this library passes
  through untouched and never reads — the same discipline
  `EhSurveys.Access`'s `context` keeps.

  That is not squeamishness about secrets; it follows from not owning the
  transport (`docs/design.md` §4). A library that took the URL would then own
  the retry, the proxy and the timeout, and would be one release behind
  whatever its providers changed.

  ## Implementing it

      defmodule MyApp.Timestamps do
        @behaviour EhSurveys.Timestamp.Client

        @impl EhSurveys.Timestamp.Client
        def request(der, opts) do
          case Finch.build(:post, opts[:endpoint], headers(), der) |> Finch.request(MyApp.Finch) do
            {:ok, %{status: 200, body: body}} -> {:ok, body}
            {:ok, %{status: status}} -> {:error, {:http, status}}
            {:error, reason} -> {:error, reason}
          end
        end

        defp headers, do: [{"content-type", "application/timestamp-query"}]
      end

  `EhSurveys.Tsa.Client.Httpc` is a working implementation over OTP's own HTTP
  client, for a host that would rather not write one. A host that already has
  an HTTP client has already solved retries, proxies, timeouts and
  observability, and should use it.
  """

  @doc """
  Posts the DER of an RFC 3161 `TimeStampReq` and answers with the DER of the
  authority's `TimeStampResp`.

  The request is the body of a `POST` whose content type is
  `application/timestamp-query`; the answer is the body of the response, whose
  content type is `application/timestamp-reply` (RFC 3161 §3.4). Return the
  body **unchanged**: the library parses it, checks the status the authority
  reported, and refuses a token that does not verify. An implementation that
  interpreted the bytes would be an implementation that could disagree with the
  verifier about what the authority said.

  `opts` is the host's own — whatever
  `EhSurveys.Tsa.stamp/2` was given under `:client_opts`, passed through
  untouched. Nothing in this library reads it.

  Answer `{:error, reason}` for anything that went wrong, carrying the host's
  own reason: it travels back to the caller untouched, so it may be an atom, a
  tuple, an exception struct — whatever is most use at the other end. Do not
  raise to report a failed round trip; a timestamp authority being unreachable
  is an ordinary Tuesday, and an exception out of a client cannot be told from
  an exception out of a bug in it.
  """
  @callback request(binary(), keyword()) :: {:ok, binary()} | {:error, term()}

  @doc """
  Whether `module` is a client this library could call.

  `EhSurveys.Definition.publish/2` asks this, through
  `EhSurveys.Config.usable?/2`, and refuses a `:timestamped` definition whose
  configured client is not one. The point of checking at publication is
  `docs/design.md` §1.2's: a level that needs configuration is refused while
  somebody can still fix it, rather than at the moment a record is owed a
  token. Until this contract existed there was nothing to check, and
  `timestamp_client: 42` published.

  It asks only that the function exists. Whether it works is between the host
  and its authority, and this library finds that out by calling it.

  ## Examples

      iex> EhSurveys.Timestamp.Client.implemented_by?(42)
      false

      iex> EhSurveys.Timestamp.Client.implemented_by?(NoSuchModule)
      false

  """
  @spec implemented_by?(term()) :: boolean()
  def implemented_by?(module) when is_atom(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :request, 2)
  end

  def implemented_by?(_other), do: false
end
