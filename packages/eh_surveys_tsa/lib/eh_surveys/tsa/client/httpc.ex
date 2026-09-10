defmodule EhSurveys.Tsa.Client.Httpc do
  @moduledoc """
  A reference `EhSurveys.Timestamp.Client` over OTP's own HTTP client, for a
  host that would rather not write one.

  It exists because ADR 0030 put the seam at transport and a seam with no
  implementation is a seam a host has to cross before it can try anything. It
  is **not** the recommended client: a host that already has an HTTP client has
  already solved retries, proxies, timeouts, connection reuse and
  observability, and its own client is better than this one by definition. What
  this is for is the first hour, a small deployment, and a test.

  ## What it does, and all it does

  One `POST` of `application/timestamp-query`, the response body back
  unchanged, and no interpretation of the bytes — `EhSurveys.Tsa` parses them,
  checks the status the authority reported and refuses a token that does not
  verify. A client that read the bytes would be a client that could disagree
  with the verifier about what the authority said.

  A response that is not `200`, or that arrives with a content type other than
  `application/timestamp-reply`, is an error rather than a body: RFC 3161 §3.4
  names the type, and an authority answering with an HTML error page is
  reporting a failure in the only way its web tier knows how.

  So is a stopped `:inets`, and that one is worth naming because the default
  behaviour is worse than an error: `:httpc.request/5` is a call to a process
  the application supervises, so it *exits* rather than answering. A host whose
  release excludes `:inets` gets `{:error, {:inets, :not_started}}` and can act
  on it.

  ## `:inets` and what "the library starts nothing" means

  This module needs `:inets` and `:ssl` running, and the package declares both
  as OTP applications — which is what `:crypto` and `:public_key` already are.
  Declaring an application dependency is not this library starting a process:
  no `httpc` profile of ours is created, no pool is opened, and nothing is
  supervised by us (`docs/design.md` §2.1). The default profile is OTP's, and a
  host that wants its own passes `:profile`.

  The half that outlives the vendor touches neither application, and that is
  asserted rather than claimed: `EhSurveys.Tsa.OfflineTest` verifies a stored
  token with `inets` and `ssl` stopped.

  ## Options, and where they come from

  Everything below arrives through `EhSurveys.Tsa.stamp/2`'s `:client_opts`,
  which the library passes through untouched and never reads. The endpoint is
  here rather than in `config.exs` for ADR 0030's reason: a library that took
  the URL would then own the retry, the proxy and the timeout.

    * `:endpoint` — **required**. The authority's URL.
    * `:timeout` — milliseconds for the whole request. Defaults to 30 000,
      because an authority that has not answered in half a minute is not going
      to.
    * `:headers` — extra request headers as `{binary, binary}` pairs, for an
      API key or basic credentials. Sent as given; nothing here reads a value,
      and nothing here logs one. A name or a value that is not text is an
      error rather than an exception — an unset environment variable arrives as
      `nil`, and that is a misconfiguration to report rather than to raise at.
    * `:http_options`, `:options` — passed to `:httpc.request/5` after the
      defaults, so a host can supply an `:ssl` configuration, a proxy or a
      client certificate for mutual TLS without this module having an opinion.
    * `:profile` — an `:httpc` profile the host started itself.

  ## Example

      config :eh_surveys, timestamp_client: EhSurveys.Tsa.Client.Httpc

      EhSurveys.Tsa.stamp(record,
        anchors: [File.read!("priv/tsa/provider-root.der")],
        client_opts: [endpoint: System.fetch_env!("TSA_URL")]
      )
  """

  @behaviour EhSurveys.Timestamp.Client

  alias EhSurveys.Tsa.Request

  @timeout 30_000

  @doc """
  Posts `der` to the endpoint in `opts` and answers with the response body.

  Every failure is `{:error, reason}` and nothing raises: an authority being
  unreachable is an ordinary Tuesday, and `EhSurveys.Timestamp.Client` says why
  a client must not report one by raising.
  """
  @impl EhSurveys.Timestamp.Client
  @spec request(binary(), keyword()) :: {:ok, binary()} | {:error, term()}
  def request(der, opts) when is_binary(der) and is_list(opts) do
    with :ok <- inets_running(),
         {:ok, endpoint} <- endpoint(opts),
         {:ok, headers} <- headers(opts) do
      post(endpoint, headers, der, opts)
    end
  end

  # `:httpc.request/5` is a `GenServer.call` to a process `inets` supervises, so
  # with the application stopped it **exits** rather than answering — and an
  # exit out of a client cannot be told from an exit out of a bug in one. This
  # is checked rather than started: a host that excluded `:inets` from its
  # release has said something, and starting it here would be this library
  # deciding otherwise (`docs/design.md` §2.1).
  defp inets_running do
    if Enum.any?(Application.started_applications(), &match?({:inets, _desc, _vsn}, &1)) do
      :ok
    else
      {:error, {:inets, :not_started}}
    end
  end

  defp endpoint(opts) do
    case Keyword.get(opts, :endpoint) do
      url when is_binary(url) and url != "" -> {:ok, String.to_charlist(url)}
      nil -> {:error, {:endpoint, :missing}}
      other -> {:error, {:endpoint, {:not_a_url, other}}}
    end
  end

  defp post(endpoint, headers, der, opts) do
    http_options =
      Keyword.merge(
        [timeout: Keyword.get(opts, :timeout, @timeout)],
        Keyword.get(opts, :http_options, [])
      )

    request = {endpoint, headers, charlist(Request.content_type()), der}

    # `body_format: :binary` because the body is DER and a charlist of it would
    # be a list of integers somebody has to convert back. `sync: true` because
    # the caller's process is where a round trip belongs: this library owns no
    # process to receive an async reply in.
    #
    # Both are put **after** the host's options rather than merged under them.
    # A host that passed `sync: false` would get `{:ok, request_id}` back and a
    # reply delivered as a message to a process this module does not have, and
    # the behaviour's contract is a body — so the two settings this module
    # depends on are not the host's to override, while everything else about
    # the request still is.
    options =
      [body_format: :binary]
      |> Keyword.merge(Keyword.get(opts, :options, []))
      |> Keyword.merge(body_format: :binary, sync: true)

    profile = Keyword.get(opts, :profile, :default)

    case :httpc.request(:post, request, http_options, options, profile) do
      {:ok, {{_version, 200, _reason}, headers, body}} when is_binary(body) ->
        replied(headers, body)

      {:ok, {{_version, status, _reason}, _headers, _body}} ->
        {:error, {:http, status}}

      {:ok, {status, _headers, _body}} when is_integer(status) ->
        {:error, {:http, status}}

      {:error, reason} ->
        {:error, {:httpc, reason}}

      # A shape neither this module nor OTP's documentation names. Reported
      # rather than raised at, because every other failure here is an answer
      # and a client that raised on the odd one would be a client a caller
      # cannot handle uniformly.
      other ->
        {:error, {:httpc, {:not_an_answer, other}}}
    end
  end

  # The content type is checked rather than trusted, because the failure it
  # catches is the common one: a gateway or a captive portal answering `200`
  # with an HTML page, which would otherwise reach the DER reader as a
  # malformed token and be reported as the authority's fault.
  defp replied(headers, body) do
    case content_type(headers) do
      nil -> {:ok, body}
      type -> if reply?(type), do: {:ok, body}, else: {:error, {:content_type, type}}
    end
  end

  defp reply?(type), do: String.starts_with?(type, Request.response_content_type())

  defp content_type(headers) do
    Enum.find_value(headers, fn {name, value} ->
      if String.downcase(to_string(name)) == "content-type" do
        value |> to_string() |> String.trim() |> String.downcase()
      end
    end)
  end

  # Checked rather than converted blindly, for the reason `endpoint/1` is: an
  # unset environment variable reaches here as `nil`, and a client that raised
  # at it would be raising out of a function `EhSurveys.Timestamp.Client` says
  # must answer. Every failure this module can have is an error tuple.
  defp headers(opts) do
    case Keyword.get(opts, :headers, []) do
      given when is_list(given) -> collect(given, [])
      given -> {:error, {:headers, {:not_a_list, given}}}
    end
  end

  defp collect([], acc), do: {:ok, Enum.reverse(acc)}

  defp collect([{name, value} | rest], acc) do
    if text?(name) and text?(value) do
      collect(rest, [{charlist(name), charlist(value)} | acc])
    else
      {:error, {:headers, {:not_text, name}}}
    end
  end

  defp collect([other | _rest], _acc), do: {:error, {:headers, {:not_a_pair, other}}}

  defp text?(value), do: (is_binary(value) or is_list(value)) and value != "" and value != []

  defp charlist(value) when is_binary(value), do: String.to_charlist(value)
  defp charlist(value) when is_list(value), do: value
end
