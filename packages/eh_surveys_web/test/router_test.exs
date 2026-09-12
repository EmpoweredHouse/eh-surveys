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

  # One whole fill through the router, so that a read has something to read.
  # The ids are the host's — `mint_id` counts — so this returns the two it
  # minted rather than a test guessing them.
  defp filled(mount, colour) do
    %{status: 201, body: %{"draft_id" => draft}} =
      as_subject(mount, :post, "/definitions/intake/fills", %{})

    %{status: 200} = fill(mount, draft, colour)

    %{status: 201, body: %{"id" => record}} =
      as_subject(mount, :post, "/fills/#{draft}/complete", %{"signer_role" => "subject"})

    record
  end

  defp fill(mount, draft, colour) do
    %{status: 200} =
      as_subject(mount, :post, "/fills/#{draft}/answers", %{
        "question" => "consent",
        "value" => true
      })

    %{status: 200} =
      as_subject(mount, :post, "/fills/#{draft}/outcomes", %{
        "question" => "terms",
        "outcome" => "presented"
      })

    %{status: 200} =
      as_subject(mount, :post, "/fills/#{draft}/answers", %{
        "question" => "colour",
        "value" => colour
      })

    as_subject(mount, :post, "/fills/#{draft}/signatures", %{"question" => "sign", "ink" => ink()})
  end

  defp as_subject(mount, method, path, body \\ nil) do
    request(mount, method, path, body, [{"x-actor", "subject"}])
  end

  # terms -> colour -> sign is an unguarded run, so the three can share a page.
  # `consent` cannot: its guarded edge is what decides whether the rest is
  # reached at all.
  defp paged_body do
    body = definition_body()

    Map.merge(body, %{
      "sections" => [%{"title" => "The form", "description" => "All three at once."}],
      "questions" =>
        Enum.map(body["questions"], fn question ->
          if question["key"] == "consent", do: question, else: Map.put(question, "section", 0)
        end)
    })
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
        |> Map.take(
          ~w(slug kind assurance signature_required subject_required entry questions edges sections)
        )
        |> Map.put("slug", "intake_two")

      assert %{status: 201, body: second} = request(mount, :post, "/definitions", round_tripped)
      assert Map.delete(second, "slug") == Map.delete(first, "slug")
    end

    test "a declared subject rule is written, read back and accepted again", %{mount: mount} do
      body = Map.put(definition_body(), "subject_required", "forbidden")

      assert %{status: 201, body: created} = request(mount, :post, "/definitions", body)
      assert created["subject_required"] == "forbidden"

      assert %{status: 200, body: read} = request(mount, :get, "/definitions/intake/1")
      assert read["subject_required"] == "forbidden"
    end

    test "a definition that declares nothing reads back as either", %{mount: mount} do
      assert %{status: 201, body: created} =
               request(mount, :post, "/definitions", definition_body())

      assert created["subject_required"] == "either"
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
      assert String.starts_with?(body["definition"]["checksum"], "d4-sha256:")
      assert body["definition"]["published_by"] == "staff_7"
      assert body["warnings"] == []
    end

    test "a warning is a member of the answer rather than a refusal", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())
      %{status: 200} = request(mount, :post, "/definitions/intake/1/publish")
      %{status: 200} = request(mount, :patch, "/definitions/intake/1", %{"assurance" => "plain"})

      assert %{status: 200, body: body} =
               request(mount, :post, "/definitions/intake/2/publish")

      # Two definition-level warnings travel now, both keyed `assurance`: the
      # level is lower than the previous version's, and the form asks somebody
      # to consent at a level that proves nothing about it. The assertion is
      # over the messages rather than over the whole list, so that a third
      # class of warning does not break a test about the envelope.
      messages =
        for %{"field" => "assurance", "message" => message} <- body["warnings"], do: message

      assert length(messages) == 2
      assert Enum.any?(messages, &(&1 =~ "lower"))
      assert Enum.any?(messages, &(&1 =~ "proves nothing about it"))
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

  describe "sections" do
    test "author a section and read it back unchanged", %{mount: mount} do
      %{status: 201, body: body} = request(mount, :post, "/definitions", paged_body())

      assert body["sections"] == [
               %{"title" => "The form", "description" => "All three at once."}
             ]

      assert Map.new(body["questions"], &{&1["key"], &1["section"]}) == %{
               "consent" => nil,
               "terms" => 0,
               "colour" => 0,
               "sign" => 0
             }

      # What came back is what a second POST accepts, sections and all.
      round_tripped =
        body
        |> Map.take(~w(kind assurance signature_required entry questions edges sections))
        |> Map.put("slug", "intake_two")

      assert %{status: 201, body: again} =
               request(mount, :post, "/definitions", round_tripped)

      assert Map.delete(again, "slug") == Map.delete(body, "slug")
    end

    test "a descriptor carries the whole page and the section's text", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", paged_body())
      %{status: 200} = request(mount, :post, "/definitions/intake/1/publish")

      %{status: 201, body: body} = as_subject(mount, :post, "/definitions/intake/fills", %{})

      assert Enum.map(body["questions"], & &1["key"]) == ["consent"]
      assert body["section"] == nil

      %{status: 200, body: body} =
        as_subject(mount, :post, "/fills/#{body["draft_id"]}/answers", %{
          "question" => "consent",
          "value" => true
        })

      assert Enum.map(body["questions"], & &1["key"]) == ["terms", "colour", "sign"]

      assert body["section"] == %{
               "position" => 0,
               "title" => "The form",
               "description" => "All three at once."
             }

      assert Enum.map(body["actions"], & &1["question"]) == [
               "terms",
               "colour",
               "colour",
               "colour",
               "sign",
               "sign",
               "sign"
             ]
    end

    test "a question in a section nobody declared is a validation error", %{mount: mount} do
      body = Map.delete(paged_body(), "sections")

      assert %{status: 422, body: %{"error" => "validation", "errors" => errors}} =
               request(mount, :post, "/definitions", body)

      # Keyed by the question, because that is the input at fault and it is
      # where a builder would show it.
      assert Enum.map(errors, & &1["field"]) == ["terms", "colour", "sign"]
      assert hd(errors)["params"] == %{"section" => 0, "declared" => 0}
    end

    test "a page's questions may be answered in any order", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", paged_body())
      %{status: 200} = request(mount, :post, "/definitions/intake/1/publish")

      %{status: 201, body: %{"draft_id" => draft}} =
        as_subject(mount, :post, "/definitions/intake/fills", %{})

      %{status: 200} =
        as_subject(mount, :post, "/fills/#{draft}/answers", %{
          "question" => "consent",
          "value" => true
        })

      %{status: 200} =
        as_subject(mount, :post, "/fills/#{draft}/answers", %{
          "question" => "colour",
          "value" => "red"
        })

      %{status: 200} =
        as_subject(mount, :post, "/fills/#{draft}/signatures", %{
          "question" => "sign",
          "ink" => ink()
        })

      %{status: 200, body: body} =
        as_subject(mount, :post, "/fills/#{draft}/outcomes", %{
          "question" => "terms",
          "outcome" => "presented"
        })

      assert body["status"] == "complete"

      assert Enum.map(body["path"], & &1["question"]) == [
               "consent",
               "terms",
               "colour",
               "sign"
             ]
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
      def put_timestamp(timestamp, opts), do: MemoryStore.put_timestamp(timestamp, opts)

      @impl EhSurveys.Store
      def list_timestamps(id, opts), do: MemoryStore.list_timestamps(id, opts)

      @impl EhSurveys.Store
      def list_unstamped(after_id, limit, opts),
        do: MemoryStore.list_unstamped(after_id, limit, opts)

      @impl EhSurveys.Store
      def list_seals(after_id, limit, opts), do: MemoryStore.list_seals(after_id, limit, opts)

      @impl EhSurveys.Store
      def list_references(kind, after_ref, limit, opts),
        do: MemoryStore.list_references(kind, after_ref, limit, opts)

      @impl EhSurveys.Store
      def list_submissions(filters, opts), do: MemoryStore.list_submissions(filters, opts)

      @impl EhSurveys.Store
      def list_answers(filters, opts), do: MemoryStore.list_answers(filters, opts)

      @impl EhSurveys.Store
      def tally(filters, opts), do: MemoryStore.tally(filters, opts)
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

  describe "reading answers back" do
    setup %{mount: mount} do
      _published = authored(mount)

      %{first: filled(mount, "red"), second: filled(mount, "blue")}
    end

    test "a page of records carries the columns and says what it is a page of", ctx do
      %{mount: mount, first: first, second: second} = ctx

      assert %{status: 200, body: body} =
               request(mount, :get, "/definitions/intake/submissions")

      assert body["slug"] == "intake"
      assert body["include"] == "current"
      assert body["limit"] == 100
      assert body["versions"] == [1]
      assert body["next"] == nil

      assert Enum.map(body["submissions"], & &1["id"]) == [first, second]

      row = hd(body["submissions"])
      assert row["definition"] == %{"slug" => "intake", "version" => 1}
      assert row["assurance"] == "sealed"
      assert row["state"] == "complete"
      assert row["channel"] == "web"
      assert row["superseded_by"] == nil
      assert row["supersedes"] == nil

      # No answers and no bytes: a page is columns.
      refute Map.has_key?(row, "answers")
      refute Map.has_key?(row, "digest")
      refute Map.has_key?(row, "signed_payload")
    end

    test "a page is asked for by copying the cursor it was given", ctx do
      %{mount: mount, first: first, second: second} = ctx

      assert %{status: 200, body: page} =
               request(mount, :get, "/definitions/intake/submissions?limit=1")

      assert Enum.map(page["submissions"], & &1["id"]) == [first]
      assert page["next"]["id"] == first
      assert page["next"]["question"] == nil

      assert %{status: 200, body: next} =
               request(
                 mount,
                 :get,
                 "/definitions/intake/submissions?limit=1" <>
                   "&after_submitted_at=#{URI.encode_www_form(page["next"]["submitted_at"])}" <>
                   "&after_id=#{page["next"]["id"]}"
               )

      assert Enum.map(next["submissions"], & &1["id"]) == [second]
    end

    test "an answer page is one row per answer, keyed and versioned", ctx do
      %{mount: mount, first: first, second: second} = ctx

      assert %{status: 200, body: body} =
               request(mount, :get, "/definitions/intake/answers?keys=colour")

      assert Enum.map(body["answers"], &{&1["submission_id"], &1["value"]}) == [
               {first, "red"},
               {second, "blue"}
             ]

      row = hd(body["answers"])
      assert row["question"] == "colour"
      assert row["type"] == "select_one"
      assert row["definition"] == %{"slug" => "intake", "version" => 1}
      refute Map.has_key?(row, "label")
    end

    test "a typed condition selects records, and its type is written not guessed", ctx do
      %{mount: mount, first: first} = ctx

      assert %{status: 200, body: body} =
               request(
                 mount,
                 :get,
                 "/definitions/intake/submissions?answer[]=colour:eq:text:red"
               )

      assert Enum.map(body["submissions"], & &1["id"]) == [first]

      assert %{status: 200, body: counted} =
               request(
                 mount,
                 :get,
                 "/definitions/intake/tally?answer[]=consent:eq:boolean:true"
               )

      assert counted["submissions"] == 2
    end

    test "a tally counts, and computes nothing over the counts", %{mount: mount} do
      assert %{status: 200, body: body} = request(mount, :get, "/definitions/intake/tally")

      assert body["submissions"] == 2
      assert body["versions"] == [1]
      assert body["by_version"] == [%{"version" => 1, "submissions" => 2}]

      colour = Enum.find(body["questions"], &(&1["key"] == "colour"))

      assert colour["answered"] == 2
      assert colour["unpresented"] == 0
      assert colour["versions"] == [1]
      assert colour["types"] == ["select_one"]

      assert colour["options"] == [
               %{"value" => "red", "versions" => [1], "selections" => 1},
               %{"value" => "blue", "versions" => [1], "selections" => 1}
             ]

      # A statement is presented, which is its own outcome and not an answer.
      terms = Enum.find(body["questions"], &(&1["key"] == "terms"))
      assert terms["presented"] == 2
      assert terms["options"] == nil
    end

    test "one record comes back whole, with the text that respondent saw", ctx do
      %{mount: mount, first: first} = ctx

      assert %{status: 200, body: body} = request(mount, :get, "/submissions/#{first}")

      assert body["id"] == first
      assert body["answers"]["colour"] == "red"
      assert body["answers"]["consent"] == true
      assert Enum.map(body["path"], & &1["question"]) == ["consent", "terms", "colour", "sign"]

      # The record's own pinned snapshot: the one place a label is a fact.
      assert body["questions"]["colour"]["label"] == "Favourite colour"

      # Geometry was captured, and the coordinates are `M22`'s bundle.
      assert body["ink"]["sign"] == %{"w" => 400, "h" => 200, "strokes" => 1}
      assert is_binary(body["digest"])
    end

    test "an absent record is 404 and a slug nobody answered is an empty page", %{mount: mount} do
      assert %{status: 404, body: %{"error" => "not_found"}} =
               request(mount, :get, "/submissions/nothing")

      assert %{status: 200, body: body} =
               request(mount, :get, "/definitions/nothing/submissions")

      assert body["submissions"] == []
      assert body["versions"] == []
    end

    test "an actor the host will not let read is 403 on every read", ctx do
      %{mount: mount, first: first} = ctx

      for path <- [
            "/definitions/intake/submissions",
            "/definitions/intake/answers",
            "/definitions/intake/tally",
            "/submissions/#{first}"
          ] do
        assert %{status: 403, body: %{"error" => "forbidden"}} = as_subject(mount, :get, path),
               "#{path} was readable by a respondent"
      end
    end

    test "a parameter this router does not know is 422, not a wider read", %{mount: mount} do
      assert %{status: 422, body: body} =
               request(mount, :get, "/definitions/intake/submissions?subjekt_ref=u_3")

      assert body["error"] == "validation"
      assert Enum.map(body["errors"], & &1["field"]) == ["subjekt_ref"]
    end

    test "there is no scope parameter, so a URL cannot widen a read", %{mount: mount} do
      assert %{status: 422, body: body} =
               request(mount, :get, "/definitions/intake/submissions?scope=any")

      assert Enum.map(body["errors"], & &1["field"]) == ["scope"]
    end

    test "a malformed filter is 422 on every read", %{mount: mount} do
      for query <- [
            "version=one",
            "version=0",
            "limit=none",
            "limit=100000",
            "state=pending",
            "include=everything",
            "submitted_from=yesterday",
            "after_id=record_a",
            "after_submitted_at=2026-09-07T08:30:00Z",
            "answer[]=colour",
            "answer[]=colour:like:text:red",
            "answer[]=colour:eq:colour:red",
            "answer[]=age:gte:number:old",
            "answer[]=agree:eq:boolean:yes",
            "answer[]=seen_on:lt:date:soon"
          ] do
        assert %{status: 422, body: %{"error" => "validation"}} =
                 request(mount, :get, "/definitions/intake/submissions?" <> query),
               "#{query} was accepted"
      end
    end

    test "a filter that cannot mean anything for a read is refused there", %{mount: mount} do
      assert %{status: 422, body: body} =
               request(mount, :get, "/definitions/intake/submissions?keys=colour")

      assert Enum.map(body["errors"], & &1["field"]) == ["keys"]

      assert %{status: 422} = request(mount, :get, "/definitions/intake/tally?limit=5")
      assert %{status: 200} = request(mount, :get, "/definitions/intake/answers?keys=colour")
    end

    test "a superseded record is excluded by default, and the chain is asked for", ctx do
      %{mount: mount, first: first, second: second} = ctx

      %{"draft_id" => draft} = opened(mount)
      %{status: 200} = fill(mount, draft, "red")

      # Filed by the actor who opened the draft: attribution is supplied once,
      # and a correction whose grant names somebody else is refused.
      %{status: 201, body: %{"id" => correction}} =
        as_subject(mount, :post, "/submissions/#{first}/corrections", %{
          "draft_id" => draft,
          "reason" => "the colour was wrong"
        })

      assert %{status: 200, body: current} =
               request(mount, :get, "/definitions/intake/submissions")

      assert Enum.map(current["submissions"], & &1["id"]) == [second, correction]

      assert %{status: 200, body: chain} =
               request(mount, :get, "/definitions/intake/submissions?include=superseded")

      assert chain["include"] == "superseded"
      assert Enum.map(chain["submissions"], & &1["id"]) == [first, second, correction]

      corrected = Enum.find(chain["submissions"], &(&1["id"] == first))
      assert corrected["superseded_by"] == correction

      successor = Enum.find(chain["submissions"], &(&1["id"] == correction))
      assert successor["supersedes"] == %{"id" => first, "reason" => "the colour was wrong"}

      assert %{status: 200, body: counted} = request(mount, :get, "/definitions/intake/tally")
      assert counted["submissions"] == 2, "a corrected chain is one response"
    end
  end

  describe "the evidence export" do
    setup %{mount: mount} do
      _published = authored(mount)
      %{record: filled(mount, "red")}
    end

    test "hands out the bytes, the digest and the projection", ctx do
      %{mount: mount, record: record} = ctx

      assert %{status: 200, body: body} =
               request(mount, :get, "/submissions/#{record}/evidence")

      assert body["id"] == record
      assert body["state"] == "complete"
      assert body["seal"] == "ok"
      assert body["supersedes"] == nil
      assert is_binary(body["received_at"])

      payload = body["payload"]
      assert payload["assurance"] == "sealed"
      assert payload["canon"] == "canon-v1"
      assert payload["flow"] == "flow-v1"
      assert payload["channel"] == "web"
      assert payload["signer_role"] == "subject"
      assert payload["template"] == %{"slug" => "intake", "version" => 1}

      assert Enum.map(payload["steps"], & &1["question"]) ==
               ["consent", "terms", "colour", "sign"]

      # Everything the digest covers is under `payload`, and the four columns
      # beside it are not: a reader must be able to tell them apart.
      for column <- ["id", "state", "received_at", "supersedes", "scope"] do
        refute Map.has_key?(payload, column), "#{column} is not covered by the digest"
      end
    end

    test "a reader checks the record with nothing but §8.1", ctx do
      %{mount: mount, record: record} = ctx

      assert %{status: 200, body: body} =
               request(mount, :get, "/submissions/#{record}/evidence")

      # No library call: decode the bytes, hash them with the algorithm the
      # record names, and compare. This is the whole claim of the milestone,
      # written the way somebody holding only the specifications would write it.
      assert {:ok, bytes} = Base.decode64(body["bytes"])
      assert ["sha256", hex] = String.split(body["digest"], ":")
      assert :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower) == hex

      # And the bytes are the record's own, self-describing per §6.3.
      assert bytes =~ ~s("canon":"canon-v1")
      assert bytes =~ ~s("channel":"web")
    end

    test "the strokes travel here, and only here", ctx do
      %{mount: mount, record: record} = ctx

      assert %{status: 200, body: read} = request(mount, :get, "/submissions/#{record}")
      assert read["ink"]["sign"] == %{"w" => 400, "h" => 200, "strokes" => 1}

      assert %{status: 200, body: exported} =
               request(mount, :get, "/submissions/#{record}/evidence")

      sign = Enum.find(exported["payload"]["steps"], &(&1["question"] == "sign"))

      assert sign["ink"] == %{
               "w" => 400,
               "h" => 200,
               "strokes" => [[[0.0, 0.0], [0.5, 0.25], [1.0, 1.0]]]
             }

      assert sign["value"] == nil
      assert sign["outcome"] == "answered"
    end

    test "a step carries what the respondent saw, and null is never an answer", ctx do
      %{mount: mount, record: record} = ctx

      assert %{status: 200, body: body} =
               request(mount, :get, "/submissions/#{record}/evidence")

      steps = Map.new(body["payload"]["steps"], &{&1["question"], &1})

      assert steps["consent"]["label"] == "Do you consent?"
      assert steps["consent"]["hint"] == "You may withdraw at any time."
      assert steps["consent"]["gate"] == "blocking"
      assert steps["consent"]["value"] == true

      assert steps["colour"]["options"] == [
               %{"value" => "red", "label" => "Red"},
               %{"value" => "blue", "label" => "Blue"}
             ]

      assert steps["terms"]["type"] == "statement"
      assert steps["terms"]["outcome"] == "presented"
      assert steps["terms"]["value"] == nil
    end

    test "a :plain record exports, and says so rather than failing", %{mount: mount} do
      # The `:plain` warning is ADR 0027's and is not this test's subject.
      %{status: 201} =
        request(
          mount,
          :post,
          "/definitions",
          definition_body(%{"slug" => "plainer", "assurance" => "plain"})
        )

      %{status: 200} = request(mount, :post, "/definitions/plainer/1/publish")

      %{status: 201, body: %{"draft_id" => draft}} =
        as_subject(mount, :post, "/definitions/plainer/fills", %{})

      %{status: 200} =
        as_subject(mount, :post, "/fills/#{draft}/answers", %{
          "question" => "consent",
          "value" => true
        })

      %{status: 200} =
        as_subject(mount, :post, "/fills/#{draft}/outcomes", %{
          "question" => "terms",
          "outcome" => "presented"
        })

      %{status: 200} =
        as_subject(mount, :post, "/fills/#{draft}/answers", %{
          "question" => "colour",
          "value" => "red"
        })

      %{status: 200} =
        as_subject(mount, :post, "/fills/#{draft}/signatures", %{
          "question" => "sign",
          "ink" => ink()
        })

      %{status: 201, body: %{"id" => record}} =
        as_subject(mount, :post, "/fills/#{draft}/complete", %{})

      assert %{status: 200, body: body} =
               request(mount, :get, "/submissions/#{record}/evidence")

      assert body["bytes"] == nil
      assert body["digest"] == nil
      assert body["seal"] == "not_sealed"
      assert body["payload"]["assurance"] == "plain"

      assert Enum.map(body["payload"]["steps"], & &1["question"]) == [
               "consent",
               "terms",
               "colour",
               "sign"
             ]
    end

    test "an actor the host will not let export is 403", ctx do
      %{mount: mount, record: record} = ctx

      assert %{status: 403, body: %{"error" => "forbidden"}} =
               as_subject(mount, :get, "/submissions/#{record}/evidence")
    end

    test "an absent record is 404", %{mount: mount} do
      assert %{status: 404, body: %{"error" => "not_found"}} =
               request(mount, :get, "/submissions/nothing/evidence")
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

  describe "reading a definition back" do
    test "what a POST sent is what a GET returns", %{mount: mount} do
      %{status: 201, body: posted} = request(mount, :post, "/definitions", definition_body())

      assert %{status: 200, body: read_back} =
               request(mount, :get, "/definitions/intake/1")

      # The claim `Web.Json.question/1` has carried since the definition
      # surface existed, and until M40 there was no route to test it with.
      assert read_back == posted
    end

    test "and an amended definition reads back amended", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())

      %{status: 200} =
        request(mount, :patch, "/definitions/intake/1", %{
          "questions" => [
            %{
              "key" => "consent",
              "label" => "Do you agree?",
              "gate" => "blocking",
              "type" => "consent"
            }
          ],
          "entry" => "consent",
          "edges" => %{"consent" => [%{"target" => %{"terminal" => "done"}}]}
        })

      %{status: 200, body: read_back} = request(mount, :get, "/definitions/intake/1")

      # The other half: without it the first test passes for a route that
      # echoes whatever it was handed a moment ago.
      assert [%{"label" => "Do you agree?"}] = read_back["questions"]
    end

    test "the unversioned route answers the published version, not a newer draft",
         %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())
      %{status: 200} = request(mount, :post, "/definitions/intake/1/publish", %{})

      # The case that makes this route worth having: a version 2 in progress
      # beside a version 1 people are answering. Without it the test passes for
      # a route that simply answers the highest version there is.
      %{status: 201, body: draft} =
        request(mount, :post, "/definitions", definition_body(%{"version" => 2}))

      assert draft["version"] == 2
      assert draft["status"] == "draft"

      assert %{status: 200, body: published} = request(mount, :get, "/definitions/intake")
      assert published["version"] == 1
      assert published["status"] == "published"

      # And the draft is still reachable by version, which is the pair of facts
      # the two routes exist to keep apart.
      assert %{status: 200, body: by_version} = request(mount, :get, "/definitions/intake/2")
      assert by_version["status"] == "draft"
    end

    test "a slug with only a draft is 404 unversioned and reachable by version", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())

      # "not published yet" and "does not exist" are different facts, and a
      # caller about to show a form to somebody must not be handed a draft.
      assert %{status: 404} = request(mount, :get, "/definitions/intake")
      assert %{status: 200} = request(mount, :get, "/definitions/intake/1")
    end

    test "a version that is not a number is refused rather than looked up", %{mount: mount} do
      assert %{status: 422} = request(mount, :get, "/definitions/intake/one")
    end

    test "the read does not shadow submissions, answers or tally", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())
      %{status: 200} = request(mount, :post, "/definitions/intake/1/publish", %{})

      # `Plug.Router` matches in declaration order, so a `:version` route
      # declared above these would answer them with a 422 about "tally" not
      # being a positive integer.
      assert %{status: 200} = request(mount, :get, "/definitions/intake/submissions")
      assert %{status: 200} = request(mount, :get, "/definitions/intake/answers")
      assert %{status: 200} = request(mount, :get, "/definitions/intake/tally")
    end

    test "a host field type reads back with its config whole", %{mount: mount} do
      body =
        definition_body(%{
          "slug" => "hosted",
          "entry" => "choice",
          "questions" => [
            %{
              "key" => "choice",
              "label" => "Pick one",
              "gate" => "optional",
              "type" => "conformance_choice",
              "config" => %{
                "options" => [%{"value" => "a", "label" => "A"}],
                "allow_other" => true
              }
            }
          ],
          "edges" => %{"choice" => [%{"target" => %{"terminal" => "done"}}]}
        })

      %{status: 201} = request(mount, :post, "/definitions", body)

      %{status: 200, body: read_back} = request(mount, :get, "/definitions/hosted/1")

      assert [%{"config" => config, "type" => "conformance_choice"}] = read_back["questions"]

      # The whole config, compared whole: a read that returned only the keys
      # this library happens to know would pass an `allow_other` assertion and
      # still have dropped everything else a host declared.
      assert config == %{
               "options" => [%{"value" => "a", "label" => "A"}],
               "allow_other" => true
             }
    end

    test "a reader who may not edit may not read", %{mount: mount} do
      %{status: 201} = request(mount, :post, "/definitions", definition_body())

      # The authority is "may change this form", which `delete_definition/3`
      # already asks for the same reason. A respondent has no business here.
      #
      # `403`, not `404`: the scope answer — "it exists, but not for you"
      # discloses that it exists — is about a **record** outside a grant's
      # scope. This is an actor who may not perform the action at all, which
      # every other authoring route also answers `403` to.
      assert %{status: 403} =
               request(mount, :get, "/definitions/intake/1", nil, [{"x-actor", "respondent"}])
    end
  end
end
