defmodule EhSurveys.Web.RouterTest do
  use EhSurveys.Web.Case, async: true

  alias EhSurveys.Config
  alias EhSurveys.MemoryStore
  alias EhSurveys.Web.Router

  doctest EhSurveys.Web.Json
  doctest EhSurveys.Web.Options

  defp authored(mount, overrides \\ %{}) do
    %{status: 201} = request(mount, :post, "/definitions", definition_body(overrides))
    %{status: 200, body: body} = request(mount, :post, "/definitions/intake/1/publish")
    body
  end

  defp opened(mount) do
    %{status: 201, body: body} =
      request(mount, :post, "/definitions/intake/fills", %{"device_ref" => "tablet_3"}, [
        {"x-actor", "subject"}
      ])

    body
  end

  defp as_subject(mount, method, path, body \\ nil) do
    request(mount, method, path, body, [{"x-actor", "subject"}])
  end

  describe "authoring" do
    test "creates a draft and reads it back as the document that was sent", %{mount: mount} do
      assert %{status: 201, body: body} =
               request(mount, :post, "/definitions", definition_body())

      assert body["slug"] == "intake"
      assert body["version"] == 1
      assert body["status"] == "draft"
      assert body["assurance"] == "sealed"
      assert body["entry"] == "consent"

      keys = Enum.map(body["questions"], & &1["key"])
      assert keys == ["consent", "terms", "colour", "sign"]

      colour = Enum.find(body["questions"], &(&1["key"] == "colour"))

      assert colour["config"]["options"] == [
               %{"value" => "red", "label" => "Red"},
               %{"value" => "blue", "label" => "Blue"}
             ]

      consent = Enum.find(body["questions"], &(&1["key"] == "consent"))
      assert consent["hint"] == "You may withdraw at any time."
      assert consent["gate"] == "blocking"

      assert body["edges"]["consent"] == [
               %{"guard" => ["eq", "consent", false], "target" => %{"terminal" => "declined"}},
               %{"guard" => nil, "target" => %{"node" => "terms"}}
             ]
    end

    test "what comes back is what a second POST would accept", %{mount: mount} do
      %{status: 201, body: first} = request(mount, :post, "/definitions", definition_body())

      # The round trip is the point: a builder edits what it was handed.
      round_tripped =
        first
        |> Map.take(~w(slug kind assurance signature_required entry questions edges))
        |> Map.put("slug", "intake_two")

      assert %{status: 201, body: second} = request(mount, :post, "/definitions", round_tripped)
      assert Map.delete(second, "slug") == Map.delete(first, "slug")
    end

    test "edits a draft in place", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())

      assert %{status: 200, body: body} =
               request(mount, :patch, "/definitions/intake/1", %{
                 "signature_required" => "electronic"
               })

      assert body["signature_required"] == "electronic"
      assert body["version"] == 1
      assert body["assurance"] == "sealed"
    end

    test "publishes, freezes and returns the warnings", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())

      assert %{status: 200, body: body} =
               request(mount, :post, "/definitions/intake/1/publish")

      assert body["definition"]["status"] == "published"
      assert String.starts_with?(body["definition"]["checksum"], "d2-sha256:")
      assert body["definition"]["published_by"] == "staff_7"
      assert body["warnings"] == []
    end

    test "a warning is a member of the answer rather than a refusal", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())
      %{status: 200} = request(mount, :post, "/definitions/intake/1/publish")
      %{status: 200} = request(mount, :patch, "/definitions/intake/1", %{"assurance" => "plain"})

      assert %{status: 200, body: body} =
               request(mount, :post, "/definitions/intake/2/publish")

      assert [%{"field" => "assurance", "message" => message}] = body["warnings"]
      assert message =~ "lower"
    end

    test "editing a published version answers with the version that was written", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())
      %{status: 200} = request(mount, :post, "/definitions/intake/1/publish")

      assert %{status: 200, body: body} =
               request(mount, :patch, "/definitions/intake/1", %{"assurance" => "signed"})

      assert body["version"] == 2
      assert body["status"] == "draft"
    end

    test "deletes a draft and refuses a published version", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())

      assert %{status: 204, body: nil} = request(mount, :delete, "/definitions/intake/1")

      %{status: 201} = request(mount, :post, "/definitions", definition_body())
      %{status: 200} = request(mount, :post, "/definitions/intake/1/publish")

      assert %{status: 409, body: body} = request(mount, :delete, "/definitions/intake/1")
      assert body == %{"error" => "conflict", "reason" => "published_definition"}
    end
  end

  describe "filling" do
    test "opens a fill, and the descriptor names the entry question", %{mount: mount} do
      _published = authored(mount)

      assert %{status: 201, body: body} =
               as_subject(mount, :post, "/definitions/intake/fills", %{"device_ref" => "tablet_3"})

      assert body["draft_id"] == "id_1"
      assert body["definition"] == %{"slug" => "intake", "version" => 1}
      assert body["channel"] == "web"
      assert body["status"] == "asking"
      assert [question] = body["questions"]
      assert question["key"] == "consent"
      assert question["gate"] == "blocking"
      assert body["actions"] == [%{"action" => "answer", "question" => "consent"}]

      assert body["progress"] == %{
               "questions" => 4,
               "recorded" => 0,
               "answered" => 0,
               "fraction" => 0.0
             }
    end

    test "answers, presents, chooses and signs the whole way through", %{mount: mount} do
      _published = authored(mount)
      %{"draft_id" => id} = opened(mount)

      assert %{status: 200, body: body} =
               as_subject(mount, :post, "/fills/#{id}/answers", %{
                 "question" => "consent",
                 "value" => true
               })

      assert hd(body["questions"])["key"] == "terms"
      assert body["actions"] == [%{"action" => "present", "question" => "terms"}]

      assert %{status: 200, body: body} =
               as_subject(mount, :post, "/fills/#{id}/outcomes", %{
                 "question" => "terms",
                 "outcome" => "presented"
               })

      assert hd(body["questions"])["key"] == "colour"

      assert Enum.map(hd(body["questions"])["options"], & &1["value"]) == ["red", "blue"]

      assert %{status: 200, body: body} =
               as_subject(mount, :post, "/fills/#{id}/answers", %{
                 "question" => "colour",
                 "value" => "red"
               })

      assert hd(body["questions"])["key"] == "sign"
      assert %{"action" => "sign", "question" => "sign"} in body["actions"]

      assert %{status: 200, body: body} =
               as_subject(mount, :post, "/fills/#{id}/signatures", %{
                 "question" => "sign",
                 "ink" => ink()
               })

      assert body["status"] == "complete"
      assert body["terminal"] == "done"
      assert body["actions"] == [%{"action" => "complete", "question" => nil}]

      assert Enum.map(body["path"], & &1["question"]) == ["consent", "terms", "colour", "sign"]
      assert Enum.map(body["path"], & &1["outcome"]) == ~w(answered presented answered answered)
    end

    test "a GET describes the fill without moving it", %{mount: mount} do
      _published = authored(mount)
      %{"draft_id" => id} = opened(mount)

      assert %{status: 200, body: first} = as_subject(mount, :get, "/fills/#{id}")
      assert %{status: 200, body: second} = as_subject(mount, :get, "/fills/#{id}")

      assert first == second
      assert first["status"] == "asking"
    end

    test "completes, and answers with the record's identity and its digest", %{mount: mount} do
      _published = authored(mount)
      %{"draft_id" => id} = opened(mount)

      %{status: 200} =
        as_subject(mount, :post, "/fills/#{id}/answers", %{
          "question" => "consent",
          "value" => false
        })

      assert %{status: 201, body: body} =
               as_subject(mount, :post, "/fills/#{id}/complete", %{"signer_role" => "subject"})

      assert body["id"] == "id_2"
      assert body["definition"] == %{"slug" => "intake", "version" => 1}
      assert body["assurance"] == "sealed"
      assert body["channel"] == "web"
      assert body["identity_method"] == "portal_login"
      assert body["signer_role"] == "subject"
      assert String.starts_with?(body["digest"], "sha256:")
      assert body["canon"] == "canon-v1"
      assert body["flow"] == "flow-v1"
      assert body["supersedes"] == nil

      # And the answers are not in it: reading them back is a different
      # authority and a different milestone.
      refute Map.has_key?(body, "answers")
      refute Map.has_key?(body, "ink")
    end

    test "a correction supersedes, and says which record it corrected", %{mount: mount} do
      _published = authored(mount)
      %{"draft_id" => first} = opened(mount)

      %{status: 200} =
        as_subject(mount, :post, "/fills/#{first}/answers", %{
          "question" => "consent",
          "value" => false
        })

      %{status: 201, body: %{"id" => record}} =
        as_subject(mount, :post, "/fills/#{first}/complete")

      %{"draft_id" => second} = opened(mount)

      %{status: 200} =
        as_subject(mount, :post, "/fills/#{second}/answers", %{
          "question" => "consent",
          "value" => false
        })

      assert %{status: 201, body: body} =
               as_subject(mount, :post, "/submissions/#{record}/corrections", %{
                 "draft_id" => second,
                 "reason" => "consent was withdrawn"
               })

      assert body["supersedes"] == %{"id" => record, "reason" => "consent was withdrawn"}
    end

    test "an unfinished fill cannot be completed, and the answer names the question",
         %{mount: mount} do
      _published = authored(mount)
      %{"draft_id" => id} = opened(mount)

      assert %{status: 422, body: body} = as_subject(mount, :post, "/fills/#{id}/complete")

      assert body["error"] == "validation"
      assert [%{"field" => "path", "message" => message, "params" => params}] = body["errors"]
      assert message =~ "has not reached a terminal"
      assert params == %{"node" => "consent"}
    end
  end

  describe "a reprompt" do
    test "is 422 and says so, and the fill has not moved", %{mount: mount} do
      _published = authored(mount)
      %{"draft_id" => id} = opened(mount)

      assert %{status: 422, body: body} =
               as_subject(mount, :post, "/fills/#{id}/answers", %{
                 "question" => "consent",
                 "value" => "perhaps"
               })

      assert body["error"] == "reprompt"
      assert [%{"field" => "consent"}] = body["errors"]

      assert %{status: 200, body: descriptor} = as_subject(mount, :get, "/fills/#{id}")
      assert descriptor["path"] == []
      assert hd(descriptor["questions"])["key"] == "consent"
    end

    test "is told apart from a validation error by more than its status", %{mount: mount} do
      _published = authored(mount)
      %{"draft_id" => id} = opened(mount)

      %{status: 422, body: reprompt} =
        as_subject(mount, :post, "/fills/#{id}/answers", %{
          "question" => "consent",
          "value" => "perhaps"
        })

      %{status: 422, body: validation} =
        as_subject(mount, :post, "/fills/#{id}/answers", %{
          "question" => "colour",
          "value" => "red"
        })

      assert reprompt["error"] == "reprompt"
      assert validation["error"] == "validation"
    end
  end

  describe "authorisation" do
    test "the conn is the context, and a request with no actor is refused", %{mount: mount} do
      assert %{status: 403, body: body} =
               request(mount, :post, "/definitions", definition_body(), [])

      assert body == %{"error" => "forbidden"}
    end

    test "a refusal says only that it was refused", %{mount: mount} do
      %{status: 403, body: body} =
        request(mount, :post, "/definitions", definition_body(), [{"x-actor", "subject"}])

      # `{:not_an_author, :create_definition}` is the host's own term and does
      # not travel to a client.
      assert body == %{"error" => "forbidden"}
      refute body["reason"]
    end

    test "a denial writes nothing", %{mount: mount, table: table} do
      %{status: 403} = request(mount, :post, "/definitions", definition_body(), [])

      assert Agent.get(table, & &1.definitions) == %{}
    end

    test "each route asks its own action, and the three authoring ones are separate",
         %{mount: mount} do
      # The subject may fill in and may not author. Every authoring route is
      # refused for it, and every filling route is not.
      _published = authored(mount)

      for {method, path, body} <- [
            # A creation carries the slug it is about, and that is read before
            # anything is authorised: asking a host whether an actor may create
            # a form the request does not name is a question with no answer.
            {:post, "/definitions", definition_body(%{"slug" => "another"})},
            {:patch, "/definitions/intake/1", %{}},
            {:post, "/definitions/intake/1/publish", nil},
            {:delete, "/definitions/intake/1", nil}
          ] do
        assert %{status: 403} = as_subject(mount, method, path, body)
      end

      assert %{status: 201} = as_subject(mount, :post, "/definitions/intake/fills", %{})
    end

    test "a host supplying its own :context is never handed a conn", %{mount: mount} do
      mount =
        mount
        |> Keyword.put(:config, Config.resolve(access: TestAccess.Assigns))
        |> Keyword.put(:context, fn conn -> %{actor: conn.assigns[:actor]} end)

      conn =
        Plug.Test.conn(:post, "/definitions", Jason.encode!(definition_body()))
        |> Plug.Conn.assign(:actor, "staff_7")
        |> Router.call(Router.init(mount))

      assert conn.status == 201
      assert Jason.decode!(conn.resp_body)["slug"] == "intake"
    end

    test "with no Access configured, every route is refused", %{mount: mount} do
      mount = Keyword.put(mount, :config, Config.resolve([]))

      assert %{status: 403} = request(mount, :post, "/definitions", definition_body())
      assert %{status: 403} = request(mount, :get, "/fills/id_1")
    end
  end

  describe "malformed requests" do
    test "a body that is not JSON is 400", %{mount: mount} do
      assert %{status: 400, body: body} = request(mount, :post, "/definitions", "{not json")
      assert body == %{"error" => "malformed_body"}
    end

    test "a body that is JSON and is not an object is 400", %{mount: mount} do
      assert %{status: 400} = request(mount, :post, "/definitions", "[1, 2, 3]")
      assert %{status: 400} = request(mount, :post, "/definitions", "\"intake\"")
    end

    test "an empty body is an empty document, not a malformed one", %{mount: mount} do
      # `POST /definitions` with nothing in it is a definition with no members,
      # which is a validation error and not a parse failure.
      assert %{status: 422, body: body} = request(mount, :post, "/definitions", nil)
      assert body["error"] == "validation"
      assert Enum.map(body["errors"], & &1["field"]) == ~w(slug kind assurance signature_required)
    end

    test "a version that is not a version is 422 rather than 404", %{mount: mount} do
      assert %{status: 422, body: body} = request(mount, :patch, "/definitions/intake/one", %{})
      assert [%{"field" => "version", "message" => "must be a positive integer"}] = body["errors"]

      assert %{status: 422} = request(mount, :patch, "/definitions/intake/0", %{})
      assert %{status: 422} = request(mount, :post, "/definitions/intake/-1/publish")
      assert %{status: 422} = request(mount, :delete, "/definitions/intake/x")
    end

    test "a fill route with no question named is 422", %{mount: mount} do
      _published = authored(mount)
      %{"draft_id" => id} = opened(mount)

      for {path, body} <- [
            {"answers", %{"value" => true}},
            {"outcomes", %{"outcome" => "skipped"}},
            {"signatures", %{"ink" => ink()}}
          ] do
        assert %{status: 422, body: answer} =
                 as_subject(mount, :post, "/fills/#{id}/#{path}", body)

        assert [%{"field" => "question", "message" => "is required"}] = answer["errors"]
      end
    end

    test "an outcome that is not one of the four is 422, and no atom is created", %{mount: mount} do
      _published = authored(mount)
      %{"draft_id" => id} = opened(mount)

      assert %{status: 422, body: body} =
               as_subject(mount, :post, "/fills/#{id}/outcomes", %{
                 "question" => "consent",
                 "outcome" => "shrugged"
               })

      assert [%{"field" => "outcome", "params" => params}] = body["errors"]
      assert params["options"] == ~w(answered skipped refused presented)

      assert %{status: 422} =
               as_subject(mount, :post, "/fills/#{id}/outcomes", %{"question" => "consent"})
    end

    test "a correction with no draft or no reason is 422", %{mount: mount} do
      assert %{status: 422, body: body} =
               as_subject(mount, :post, "/submissions/rec_1/corrections", %{"reason" => "x"})

      assert [%{"field" => "draft_id"}] = body["errors"]

      assert %{status: 422, body: body} =
               as_subject(mount, :post, "/submissions/rec_1/corrections", %{"draft_id" => "d"})

      assert [%{"field" => "reason"}] = body["errors"]
    end

    test "a body larger than the limit is 413", %{mount: mount} do
      huge = Jason.encode!(%{"slug" => String.duplicate("a", 1_100_000)})

      assert %{status: 413, body: body} = request(mount, :post, "/definitions", huge)
      assert body == %{"error" => "body_too_large"}
    end

    test "a path nothing routes is 404", %{mount: mount} do
      assert %{status: 404, body: body} = request(mount, :get, "/nothing")
      assert body == %{"error" => "no_route"}

      assert %{status: 404} = request(mount, :post, "/definitions/intake/fills/extra")
    end
  end

  describe "a store that answers with something undocumented" do
    defmodule Confused do
      @moduledoc false
      @behaviour EhSurveys.Store

      # `EhSurveys.Store.outcome?/1` exists because a host store will one day
      # answer with something outside the four.
      @impl EhSurveys.Store
      def fetch_published_definition(_slug, _opts), do: {:error, :timeout}

      @impl EhSurveys.Store
      def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)

      @impl EhSurveys.Store
      def fetch_definition(slug, version, opts),
        do: MemoryStore.fetch_definition(slug, version, opts)

      @impl EhSurveys.Store
      def publish_definition(slug, version, opts),
        do: MemoryStore.publish_definition(slug, version, opts)

      @impl EhSurveys.Store
      def delete_definition(slug, version, opts),
        do: MemoryStore.delete_definition(slug, version, opts)

      @impl EhSurveys.Store
      def put_submission(record, opts), do: MemoryStore.put_submission(record, opts)

      @impl EhSurveys.Store
      def fetch_submission(id, opts), do: MemoryStore.fetch_submission(id, opts)

      @impl EhSurveys.Store
      def fetch_successor(id, opts), do: MemoryStore.fetch_successor(id, opts)

      @impl EhSurveys.Store
      def withdraw_submission(id, opts), do: MemoryStore.withdraw_submission(id, opts)

      @impl EhSurveys.Store
      def erase_submission(id, tombstone, opts),
        do: MemoryStore.erase_submission(id, tombstone, opts)

      @impl EhSurveys.Store
      def fetch_tombstone(id, opts), do: MemoryStore.fetch_tombstone(id, opts)

      @impl EhSurveys.Store
      def list_seals(after_id, limit, opts), do: MemoryStore.list_seals(after_id, limit, opts)

      @impl EhSurveys.Store
      def list_references(kind, after_ref, limit, opts),
        do: MemoryStore.list_references(kind, after_ref, limit, opts)
    end

    test "raises where it happened, so the host's endpoint answers 500 and its tracker sees why",
         %{mount: mount} do
      # Not a status this package maps: `EhSurveys.Authoring.checked/1` refuses
      # the answer at the boundary it crossed, and the exception reaches the
      # host's own error handling — which is where ADR 0019 leaves it, along
      # with the logging and the tracker.
      mount = Keyword.put(mount, :store, Confused)

      # `Plug.Router` wraps it, which is what carries the original through to
      # the host's `Plug.ErrorHandler` with its stack intact.
      error =
        assert_raise Plug.Conn.WrapperError, fn ->
          as_subject(mount, :post, "/definitions/intake/fills", %{})
        end

      assert %ArgumentError{message: message} = error.reason
      assert message =~ "is not an outcome of EhSurveys.Store"
      assert message =~ "{:error, :timeout}"
    end
  end

  describe "what is not stored" do
    test "a fill on a slug with no published version is 404", %{mount: mount} do
      assert %{status: 404, body: body} =
               as_subject(mount, :post, "/definitions/nothing/fills", %{})

      assert body == %{"error" => "not_found"}
    end

    test "a draft that does not exist is 404 on every fill route", %{mount: mount} do
      for {method, path, body} <- [
            {:get, "/fills/nope", nil},
            {:post, "/fills/nope/answers", %{"question" => "consent", "value" => true}},
            {:post, "/fills/nope/outcomes", %{"question" => "terms", "outcome" => "presented"}},
            {:post, "/fills/nope/signatures", %{"question" => "sign", "ink" => ink()}},
            {:post, "/fills/nope/complete", %{}}
          ] do
        assert %{status: 404} = as_subject(mount, method, path, body)
      end
    end

    test "editing or publishing something that is not stored is 404", %{mount: mount} do
      assert %{status: 404} = request(mount, :patch, "/definitions/nothing/1", %{})
      assert %{status: 404} = request(mount, :post, "/definitions/nothing/1/publish")
      assert %{status: 404} = request(mount, :delete, "/definitions/nothing/1")
    end
  end

  describe "conflicts" do
    test "two fills under one minted id cannot happen, and a repeat of one can", %{mount: mount} do
      # The router mints an id per request, so a second open is a second draft
      # rather than a collision. The conflict a client can provoke is the
      # store's, and it is reported as one.
      _published = authored(mount)

      assert %{status: 201, body: first} =
               as_subject(mount, :post, "/definitions/intake/fills", %{})

      assert %{status: 201, body: second} =
               as_subject(mount, :post, "/definitions/intake/fills", %{})

      assert first["draft_id"] != second["draft_id"]
    end

    test "a definition already published cannot be created over", %{mount: mount} do
      _published = authored(mount)

      assert %{status: 409, body: body} =
               request(mount, :post, "/definitions", definition_body(%{"version" => 1}))

      assert body["error"] == "conflict"
      assert body["reason"] == "published_definition"
    end
  end

  describe "mounting" do
    test "every required option is named when it is missing", %{mount: mount} do
      for key <- EhSurveys.Web.Options.required() do
        assert_raise ArgumentError, ~r/#{inspect(key)}/, fn ->
          Router.init(Keyword.delete(mount, key))
        end
      end
    end

    test "a store that is not one is refused at mount, not at the first request",
         %{mount: mount} do
      assert_raise ArgumentError, ~r/EhSurveys.Store/, fn ->
        Router.init(Keyword.put(mount, :store, MyApp.NoSuchStore))
      end

      assert_raise ArgumentError, ~r/EhSurveys.DraftStore/, fn ->
        Router.init(Keyword.put(mount, :draft_store, EhSurveys.Definition))
      end
    end

    test "an explicit `context: nil` is refused, and is not read as absent", %{mount: mount} do
      # `Keyword.put_new/3` would leave it in place and every request would
      # then fail on `nil.(conn)` — the boot failure this module exists to turn
      # into a sentence, arriving as a 500 instead.
      assert_raise ArgumentError, ~r/one-argument function/, fn ->
        Router.init(Keyword.put(mount, :context, nil))
      end
    end

    test "a channel, a mint_id, a ttl and a context are each checked", %{mount: mount} do
      assert_raise ArgumentError, ~r/:channel/, fn ->
        Router.init(Keyword.put(mount, :channel, 42))
      end

      assert_raise ArgumentError, ~r/mints no identifiers/, fn ->
        Router.init(Keyword.put(mount, :mint_id, "an id"))
      end

      assert_raise ArgumentError, ~r/:ttl/, fn ->
        Router.init(Keyword.put(mount, :ttl, {:fortnights, 2}))
      end

      assert_raise ArgumentError, ~r/:ttl/, fn ->
        Router.init(Keyword.put(mount, :ttl, {:hours, 0}))
      end

      assert_raise ArgumentError, ~r/one-argument function/, fn ->
        Router.init(Keyword.put(mount, :context, :the_conn))
      end

      assert_raise ArgumentError, ~r/keyword list/, fn ->
        Router.init(%{store: MemoryStore})
      end
    end

    test "an EhSurveys.Channel module is a medium as well as a name", %{mount: mount} do
      assert is_list(Router.init(Keyword.put(mount, :channel, EhSurveys.ChatChannel)))
    end

    test "mint_id takes a function or an MFA", %{mount: mount} do
      mount = Keyword.put(mount, :mint_id, {String, :duplicate, ["z", 3]})
      _published = authored(mount)

      assert %{status: 201, body: body} =
               as_subject(mount, :post, "/definitions/intake/fills", %{})

      assert body["draft_id"] == "zzz"
    end
  end

  describe "the response" do
    test "carries a JSON content type", %{mount: mount} do
      %{conn: conn} = request(mount, :post, "/definitions", definition_body())

      assert Plug.Conn.get_resp_header(conn, "content-type") == [
               "application/json; charset=utf-8"
             ]
    end

    test "renders a value and a configuration through one reader, not through the encoder" do
      # A field's value and a type's configuration are both extensible — a host
      # adds a type with a struct and a `defimpl` and tells this library
      # nothing — so what comes back is whatever that type decided. Encoding it
      # directly would let a host type raise `Protocol.UndefinedError` out of a
      # route, for a definition the store was perfectly happy with.
      {:ok, question} =
        EhSurveys.Question.new(%{
          key: "seen_on",
          label: "Date seen",
          gate: :optional,
          type: %EhSurveys.FieldType.Date{min: ~D[2020-01-01]}
        })

      field = EhSurveys.Descriptor.Field.for(question, ~D[2026-09-07], :answered)

      # A date goes out in the form `canon-v1` §6.4 uses and its own type casts
      # back from, rather than as an inspected term.
      assert EhSurveys.Web.Json.field(field)["value"] == "2026-09-07"
      assert EhSurveys.Web.Json.question(question)["config"]["min"] == "2020-01-01"

      # And a value nobody anticipated comes back legible rather than taking
      # the response with it.
      exotic = EhSurveys.Descriptor.Field.for(question, {:a, :tuple}, :answered)
      assert EhSurveys.Web.Json.field(exotic)["value"] == "{:a, :tuple}"

      # Everything JSON already carries is untouched.
      for value <- [nil, true, 42, 1.5, "text", ["a", "b"], %{"k" => 1}] do
        assert EhSurveys.Web.Json.field(
                 EhSurveys.Descriptor.Field.for(question, value, :answered)
               )["value"] == value
      end
    end

    test "renders a message's values without interpolating the message", %{mount: mount} do
      assert %{status: 422, body: body} =
               request(mount, :post, "/definitions", definition_body(%{"assurance" => "gilt"}))

      assert [%{"message" => message, "params" => params}] = body["errors"]
      assert message == "must be one of %{options}"
      assert params == %{"options" => ~w(plain sealed signed timestamped qualified)}
    end
  end
end
