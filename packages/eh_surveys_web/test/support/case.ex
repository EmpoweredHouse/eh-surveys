defmodule EhSurveys.Web.Case do
  @moduledoc false
  # A store, a router mounted over it, and one function that makes a request.

  use ExUnit.CaseTemplate

  alias EhSurveys.Config
  alias EhSurveys.MemoryStore
  alias EhSurveys.Web.Router

  # A classification is a host's own atom, and `EhSurveys.Authoring.Params`
  # will not create one from a request body — `String.to_existing_atom/1`,
  # never `String.to_atom/1`, because an unbounded atom table is a way to bring
  # a node down. So a host authoring `"survey"` over JSON has to mention
  # `:survey` in its own code, and this is this package's code doing exactly
  # that. It is not a test fixture; it is the constraint, written down.
  @kinds [:survey, :consent]

  @doc "The classifications this package's tests author, as atoms that exist."
  def kinds, do: @kinds

  using do
    quote do
      import EhSurveys.Web.Case
      import Plug.Test

      alias EhSurveys.Web.TestAccess
    end
  end

  setup do
    {:ok, table} = MemoryStore.start_link()
    ids = :counters.new(1, [])

    mount = [
      store: MemoryStore,
      draft_store: MemoryStore,
      channel: "web",
      ttl: {:hours, 2},
      mint_id: fn ->
        :counters.add(ids, 1, 1)
        "id_#{:counters.get(ids, 1)}"
      end,
      table: table,
      loaders: [EhSurveys.Store.Conformance.HostLoader],
      config: Config.resolve(access: EhSurveys.Web.TestAccess.Header)
    ]

    %{mount: mount, table: table}
  end

  @doc "Makes a request through the router and decodes the answer."
  def request(mount, method, path, body \\ nil, headers \\ [{"x-actor", "author"}]) do
    conn =
      Plug.Test.conn(method, path, encoded(body))
      |> put_headers(headers)
      |> Router.call(Router.init(mount))

    %{status: conn.status, body: decoded(conn.resp_body), conn: conn}
  end

  defp encoded(nil), do: ""
  defp encoded(body) when is_binary(body), do: body
  defp encoded(body), do: Jason.encode!(body)

  defp put_headers(conn, headers) do
    Enum.reduce(headers, conn, fn {name, value}, conn ->
      Plug.Conn.put_req_header(conn, name, value)
    end)
  end

  defp decoded(""), do: nil

  defp decoded(raw) do
    case Jason.decode(raw) do
      {:ok, body} -> body
      {:error, _reason} -> raw
    end
  end

  @doc "The definition every test in this package authors, as JSON."
  def definition_body(overrides \\ %{}) do
    Map.merge(
      %{
        "slug" => "intake",
        "kind" => "survey",
        "assurance" => "sealed",
        "signature_required" => "none",
        "entry" => "consent",
        "questions" => [
          %{
            "key" => "consent",
            "label" => "Do you consent?",
            "hint" => "You may withdraw at any time.",
            "gate" => "blocking",
            "type" => "consent"
          },
          %{
            "key" => "terms",
            "label" => "The terms",
            "gate" => "optional",
            "type" => "statement"
          },
          %{
            "key" => "colour",
            "label" => "Favourite colour",
            "gate" => "optional",
            "type" => "select_one",
            "config" => %{
              "options" => [
                %{"value" => "red", "label" => "Red"},
                %{"value" => "blue", "label" => "Blue"}
              ]
            }
          },
          %{"key" => "sign", "label" => "Sign here", "gate" => "optional", "type" => "signature"}
        ],
        "edges" => %{
          "consent" => [
            %{"guard" => ["eq", "consent", false], "target" => %{"terminal" => "declined"}},
            %{"target" => %{"node" => "terms"}}
          ],
          "terms" => [%{"target" => %{"node" => "colour"}}],
          "colour" => [%{"target" => %{"node" => "sign"}}],
          "sign" => [%{"target" => %{"terminal" => "done"}}]
        }
      },
      overrides
    )
  end

  @doc "The §6.7 geometry a signature route sends."
  def ink, do: %{"h" => 200, "strokes" => [[[0.0, 0.0], [0.5, 0.25], [1.0, 1.0]]], "w" => 400}
end
