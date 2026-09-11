defmodule Studio.Client do
  @moduledoc """
  An HTTP client, because the authoring half of this example talks to the
  router over a socket.

  `:httpc` ships with OTP, so this example's dependency list stays the union of
  the two it is built from. `examples/headless` makes the same choice for the
  same reason and says why at greater length; what is different here is *which*
  half goes over HTTP.

  ## Why authoring goes over the wire and filling does not

  `EhSurveys.Authoring.Params`' moduledoc claims a round trip — *"a definition
  posted and then read back carries the same two members, so a builder edits
  what it was given"* — and nothing in this repository executed it. The claim
  is about a **decoded body**, so a builder that held structs would cover the
  same screens and prove nothing. The fill screen calls `EhSurveys.Fill`
  directly, the way `examples/kiosk` does, because that half's claim is about a
  descriptor rather than a codec.
  """

  @doc """
  Makes one request and returns the status and the decoded body.
  """
  @spec request(:get | :post | :patch | :delete, String.t(), map() | nil) ::
          {pos_integer(), map()}
  def request(method, path, body \\ nil) do
    url = String.to_charlist(Studio.Application.base_url() <> path)

    {:ok, {{_version, status, _reason}, _headers, answered}} =
      :httpc.request(method, requested(method, url, body), [], body_format: :binary)

    {status, decoded(answered)}
  end

  @doc "A `GET`, which is how the builder reads back what it posted."
  @spec get(String.t()) :: {pos_integer(), map()}
  def get(path), do: request(:get, path)

  @doc "A `POST` with a JSON body."
  @spec post(String.t(), map()) :: {pos_integer(), map()}
  def post(path, body), do: request(:post, path, body)

  @doc "A `PATCH` with a JSON body, which is how a draft is edited."
  @spec patch(String.t(), map()) :: {pos_integer(), map()}
  def patch(path, body), do: request(:patch, path, body)

  defp requested(method, url, nil) when method in [:get, :delete], do: {url, headers()}

  defp requested(_method, url, body),
    do: {url, headers(), ~c"application/json", Jason.encode!(body)}

  # No authorisation header: this example's identity is the role in the
  # context `StudioWeb.Endpoint` puts on the conn, not a bearer token.
  # `examples/headless` is where a token is the whole of the identity.
  defp headers, do: [{~c"accept", ~c"application/json"}]

  defp decoded(""), do: %{}

  defp decoded(body) do
    case Jason.decode(body) do
      {:ok, decoded} when is_map(decoded) -> decoded
      _otherwise -> %{"body" => body}
    end
  end
end
