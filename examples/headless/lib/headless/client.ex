defmodule Headless.Client do
  @moduledoc """
  An HTTP client, because this example talks to the router over a socket.

  `:httpc` ships with OTP, so the example's dependency list stays the host's
  own — a server, a JSON codec and a database driver — rather than growing one
  for the sake of a demo. A real client is whatever the host already uses.

  What matters here is that these are **real requests to a real port**. A test
  that builds a `Plug.Conn` and calls the router proves the router; it does not
  prove that the router is mounted, that the endpoint starts, or that the
  options a host writes in its own `forward/2` are options the router accepts.
  """

  @doc """
  Makes one request and returns the status and the decoded body.

  The bearer token is the whole of the identity in this example, and it is
  `Headless.Access` — never the library — that reads it.
  """
  @spec request(:get | :post | :patch | :delete, String.t(), String.t() | nil, map() | nil) ::
          {pos_integer(), map()}
  def request(method, path, token, body \\ nil) do
    url = String.to_charlist(Headless.Application.base_url() <> path)

    {:ok, {{_version, status, _reason}, _headers, answered}} =
      :httpc.request(method, requested(method, url, headers(token), body), [],
        body_format: :binary
      )

    {status, decoded(answered)}
  end

  @doc "A `GET`, which is the shape most of the reads take."
  @spec get(String.t(), String.t() | nil) :: {pos_integer(), map()}
  def get(path, token), do: request(:get, path, token)

  @doc "A `POST` with a JSON body."
  @spec post(String.t(), String.t() | nil, map()) :: {pos_integer(), map()}
  def post(path, token, body), do: request(:post, path, token, body)

  defp requested(method, url, headers, nil) when method in [:get, :delete],
    do: {url, headers}

  defp requested(_method, url, headers, body),
    do: {url, headers, ~c"application/json", Jason.encode!(body)}

  defp headers(nil), do: [{~c"accept", ~c"application/json"}]

  defp headers(token) do
    [
      {~c"accept", ~c"application/json"},
      {~c"authorization", String.to_charlist("Bearer " <> token)}
    ]
  end

  defp decoded(""), do: %{}

  defp decoded(body) do
    case Jason.decode(body) do
      {:ok, decoded} when is_map(decoded) -> decoded
      _otherwise -> %{"body" => body}
    end
  end
end
