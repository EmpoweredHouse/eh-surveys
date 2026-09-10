defmodule EhSurveys.Tsa.HttpcTest do
  @moduledoc """
  The reference client, against a listener on the loopback interface.

  A shipped client whose only test was a mock would be a client nobody had run.
  So the round trip is real — OTP's HTTP client, a socket, a request and a
  response — and it reaches 127.0.0.1 and nothing else. The listener speaks the
  smallest HTTP that `:httpc` will accept, which is enough to check the three
  things this module owns: that the request goes out as
  `application/timestamp-query` with the body unchanged, that a `200` of
  `application/timestamp-reply` comes back as bytes, and that everything else
  comes back as an error rather than as a body a parser will choke on later.
  """
  use ExUnit.Case, async: false

  alias EhSurveys.Tsa.Client.Httpc
  alias EhSurveys.Tsa.Fixtures
  alias EhSurveys.Tsa.Request

  setup do
    {:ok, _} = Application.ensure_all_started(:inets)
    :ok
  end

  # One connection, one reply, and the request handed back to the test so that
  # what was sent can be asserted rather than assumed.
  defp listen(reply) do
    test = self()

    {:ok, socket} =
      :gen_tcp.listen(0, [:binary, ip: {127, 0, 0, 1}, active: false, reuseaddr: true])

    {:ok, port} = :inet.port(socket)

    server =
      spawn_link(fn ->
        {:ok, client} = :gen_tcp.accept(socket, 5_000)
        send(test, {:received, read_request(client, "")})
        :ok = :gen_tcp.send(client, reply)
        :gen_tcp.close(client)
        :gen_tcp.close(socket)
      end)

    on_exit(fn ->
      Process.unlink(server)
      :gen_tcp.close(socket)
    end)

    {"http://127.0.0.1:#{port}/tsr", socket}
  end

  # Headers, then exactly `content-length` bytes: the body is DER and may hold
  # anything, so it cannot be read by looking for a delimiter.
  defp read_request(client, acc) do
    case String.split(acc, "\r\n\r\n", parts: 2) do
      [headers, body] ->
        length = content_length(headers)

        if byte_size(body) >= length do
          {headers, binary_part(body, 0, length)}
        else
          {:ok, more} = :gen_tcp.recv(client, 0, 5_000)
          read_request(client, acc <> more)
        end

      [_partial] ->
        {:ok, more} = :gen_tcp.recv(client, 0, 5_000)
        read_request(client, acc <> more)
    end
  end

  defp content_length(headers) do
    headers
    |> String.split("\r\n")
    |> Enum.find_value(0, fn line ->
      case String.split(String.downcase(line), ": ", parts: 2) do
        ["content-length", value] -> String.to_integer(String.trim(value))
        _other -> nil
      end
    end)
  end

  defp reply(status, headers, body) do
    lines =
      [
        "HTTP/1.1 #{status} #{if status == 200, do: "OK", else: "Error"}",
        "content-length: #{byte_size(body)}",
        "connection: close"
      ] ++ headers

    Enum.join(lines, "\r\n") <> "\r\n\r\n" <> body
  end

  describe "request/2" do
    test "posts the DER as a timestamp query and hands back the reply's body" do
      answer = Fixtures.read("stamp2.tsr")
      {url, _socket} = listen(reply(200, ["content-type: application/timestamp-reply"], answer))

      {:ok, der, _nonce} = Request.build(Fixtures.stamped_digest())

      assert {:ok, ^answer} = Httpc.request(der, endpoint: url)

      assert_receive {:received, {headers, body}}
      assert body == der
      assert String.starts_with?(headers, "POST /tsr HTTP/1.1")
      assert String.downcase(headers) =~ "content-type: application/timestamp-query"
    end

    test "sends the extra headers a paid provider needs, and nothing of its own" do
      {url, _socket} = listen(reply(200, ["content-type: application/timestamp-reply"], "ok"))

      assert {:ok, "ok"} =
               Httpc.request(<<0x30, 0x00>>,
                 endpoint: url,
                 headers: [{"authorization", "Bearer not-a-real-token"}]
               )

      assert_receive {:received, {headers, _body}}
      assert String.downcase(headers) =~ "authorization: bearer not-a-real-token"
    end

    test "a status that is not 200 is an error rather than a body" do
      {url, _socket} = listen(reply(503, [], "the authority is unavailable"))

      assert {:error, {:http, 503}} = Httpc.request(<<0x30, 0x00>>, endpoint: url)
    end

    test "a 200 of the wrong content type is an error, which is the common failure" do
      # A gateway or a captive portal answering `200` with an HTML page. Left
      # to the parser it would be reported as a malformed token, which sends a
      # reader to the authority instead of to the network.
      body = "<html><body>Sign in to continue</body></html>"
      {url, _socket} = listen(reply(200, ["content-type: text/html; charset=utf-8"], body))

      assert {:error, {:content_type, "text/html; charset=utf-8"}} =
               Httpc.request(<<0x30, 0x00>>, endpoint: url)
    end

    test "a reply with no content type at all is accepted, and the parser decides" do
      answer = Fixtures.read("stamp2.tst")
      {url, _socket} = listen(reply(200, [], answer))

      assert {:ok, ^answer} = Httpc.request(<<0x30, 0x00>>, endpoint: url)
    end

    test "an asynchronous request is not the host's to ask for" do
      # `sync: false` answers `{:ok, request_id}` and delivers the reply as a
      # message to a process this module does not have — while the behaviour's
      # contract is a body. So the two settings this module depends on are put
      # after the host's, and the round trip still happens.
      answer = Fixtures.read("stamp2.tst")
      {url, _socket} = listen(reply(200, ["content-type: application/timestamp-reply"], answer))

      assert {:ok, ^answer} =
               Httpc.request(<<0x30, 0x00>>, endpoint: url, options: [sync: false])
    end

    test "a transport failure carries httpc's own reason" do
      # A port nothing is listening on, which is the ordinary Tuesday this
      # client must report rather than raise at.
      {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
      {:ok, port} = :inet.port(socket)
      :ok = :gen_tcp.close(socket)

      assert {:error, {:httpc, _reason}} =
               Httpc.request(<<0x30, 0x00>>, endpoint: "http://127.0.0.1:#{port}/tsr")
    end

    test "a header that is not text is refused, not raised at" do
      # The failure this catches is an unset environment variable: a host
      # writes `headers: [{"x-api-key", System.get_env("KEY")}]` and the value
      # is `nil`. `EhSurveys.Timestamp.Client` says a client answers rather
      # than raises, and the endpoint one option along is already validated.
      for headers <- [
            [{"x-api-key", nil}],
            [{nil, "value"}],
            [{"x-api-key", 42}],
            [{"x-api-key", ""}]
          ] do
        assert {:error, {:headers, {:not_text, _name}}} =
                 Httpc.request(<<0x30, 0x00>>,
                   endpoint: "http://127.0.0.1:1/tsr",
                   headers: headers
                 )
      end

      assert {:error, {:headers, {:not_a_pair, "x-api-key"}}} =
               Httpc.request(<<0x30, 0x00>>,
                 endpoint: "http://127.0.0.1:1/tsr",
                 headers: [{"a", "b"}, "x-api-key"]
               )

      assert {:error, {:headers, {:not_a_list, "x-api-key: k"}}} =
               Httpc.request(<<0x30, 0x00>>,
                 endpoint: "http://127.0.0.1:1/tsr",
                 headers: "x-api-key: k"
               )
    end

    test "a missing or unusable endpoint is refused before a socket is opened" do
      assert {:error, {:endpoint, :missing}} = Httpc.request(<<0x30, 0x00>>, [])
      assert {:error, {:endpoint, {:not_a_url, 42}}} = Httpc.request(<<0x30, 0x00>>, endpoint: 42)

      assert {:error, {:endpoint, {:not_a_url, ""}}} =
               Httpc.request(<<0x30, 0x00>>, endpoint: "")
    end

    test "it is the behaviour the core names, so publication accepts it" do
      assert EhSurveys.Timestamp.Client.implemented_by?(Httpc)
    end
  end
end
