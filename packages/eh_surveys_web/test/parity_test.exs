defmodule EhSurveys.Web.ParityTest do
  @moduledoc """
  The same scenario, run through the Elixir API and through the router, with
  what came out compared.

  This is the check ADR 0019 asks for, and it is the only thing that keeps two
  surfaces over one domain from drifting apart. The comparison is on the
  *records*, not on the two response shapes: what a route returns is a
  rendering, and what matters is that the thing that ended up in the store is
  the same thing either way — same path, same answers, same questions, same
  bytes, same digest.
  """

  use EhSurveys.Web.Case, async: true

  alias EhSurveys.Authoring
  alias EhSurveys.Evidence
  alias EhSurveys.Fill
  alias EhSurveys.MemoryStore
  alias EhSurveys.Results
  alias EhSurveys.Submission

  # Everything about the two runs that is not the surface is held fixed, so a
  # difference between them can only be the surface. The moments included: a
  # record carries `submitted_at`, and two runs a millisecond apart would
  # differ for a reason that is not the point.
  @submitted_at ~U[2026-09-07 08:30:00.123Z]
  @received_at ~U[2026-09-07 08:30:01.000Z]

  defp elixir_opts(mount) do
    mount
    |> Keyword.drop([:mint_id, :ttl])
    |> Keyword.merge(
      context: :elixir,
      config: EhSurveys.Config.resolve(access: EhSurveys.Web.TestAccess.Everything)
    )
  end

  # Each run gets its own store: they author the same slug, and the second
  # would otherwise meet the first's published version.
  defp fresh(mount) do
    {:ok, table} = MemoryStore.start_link()
    Keyword.put(mount, :table, table)
  end

  defp through_elixir(mount) do
    opts = elixir_opts(mount)

    {:ok, _draft} = Authoring.create_definition(definition_body(), opts)
    {:ok, _published, []} = Authoring.publish_definition("intake", 1, opts)

    fill = Keyword.merge(opts, id: "e_draft", ttl: {:hours, 2}, device_ref: "tablet_3")
    {:ok, _descriptor} = Fill.open("intake", fill)

    {:ok, _d} = Fill.answer("e_draft", "consent", true, opts)
    {:ok, _d} = Fill.outcome("e_draft", "terms", :presented, opts)
    {:ok, _d} = Fill.answer("e_draft", "colour", "red", opts)
    {:ok, _d} = Fill.sign("e_draft", "sign", ink(), opts)

    {:ok, record} =
      Fill.complete(
        "e_draft",
        Keyword.merge(opts,
          id: "e_record",
          signer_role: "subject",
          submitted_at: @submitted_at,
          received_at: @received_at
        )
      )

    record
  end

  defp through_http(mount) do
    # The router mints ids and stamps the moments, so both are pinned to the
    # Elixir run's: everything else about the two runs is already identical.
    mount =
      mount
      |> Keyword.merge(
        mint_id: minting(["h_draft", "h_record"]),
        config: EhSurveys.Config.resolve(access: EhSurveys.Web.TestAccess.Everything),
        submitted_at: @submitted_at,
        received_at: @received_at
      )

    %{status: 201} = call(mount, :post, "/definitions", definition_body())
    %{status: 200} = call(mount, :post, "/definitions/intake/1/publish")

    %{status: 201, body: %{"draft_id" => id}} =
      call(mount, :post, "/definitions/intake/fills", %{"device_ref" => "tablet_3"})

    %{status: 200} =
      call(mount, :post, "/fills/#{id}/answers", %{"question" => "consent", "value" => true})

    %{status: 200} =
      call(mount, :post, "/fills/#{id}/outcomes", %{
        "question" => "terms",
        "outcome" => "presented"
      })

    %{status: 200} =
      call(mount, :post, "/fills/#{id}/answers", %{"question" => "colour", "value" => "red"})

    %{status: 200} =
      call(mount, :post, "/fills/#{id}/signatures", %{"question" => "sign", "ink" => ink()})

    %{status: 201, body: body} =
      call(mount, :post, "/fills/#{id}/complete", %{"signer_role" => "subject"})

    {:ok, record} = MemoryStore.fetch_submission(body["id"], mount)
    record
  end

  defp call(mount, method, path, body \\ nil) do
    request(mount, method, path, body, [{"x-actor", "author"}])
  end

  defp drain(acc) do
    receive do
      {:asked, action, reference} -> drain([{action, reference} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  defp minting(ids) do
    counter = :counters.new(1, [])

    fn ->
      :counters.add(counter, 1, 1)
      Enum.at(ids, :counters.get(counter, 1) - 1)
    end
  end

  describe "the same scenario through both surfaces" do
    test "produces the same record, byte for byte", %{mount: mount} do
      elixir = through_elixir(fresh(mount))
      http = through_http(fresh(mount))

      # The identifiers differ because the host minted them, and everything
      # else about the record is the same fill.
      assert Submission.id(elixir) == "e_record"
      assert Submission.id(http) == "h_record"

      assert Submission.answers(elixir) == Submission.answers(http)
      assert Submission.path(elixir) == Submission.path(http)
      assert Submission.questions(elixir) == Submission.questions(http)
      assert Submission.ink(elixir) == Submission.ink(http)
      assert Submission.context(elixir) == Submission.context(http)
      assert Submission.versions(elixir) == Submission.versions(http)

      # The two that would catch anything the six above missed.
      assert Submission.bytes(elixir) == Submission.bytes(http)
      assert Submission.digest(elixir) == Submission.digest(http)

      assert Submission.verify(elixir) == :ok
      assert Submission.verify(http) == :ok
    end

    test "and the same definition, checksum included", %{mount: mount} do
      by_elixir = fresh(mount)
      by_http = fresh(mount)

      _elixir = through_elixir(by_elixir)
      _http = through_http(by_http)

      {:ok, from_elixir} = MemoryStore.fetch_definition("intake", 1, by_elixir)
      {:ok, from_http} = MemoryStore.fetch_definition("intake", 1, by_http)

      # `published_at` is the only member that is a moment nobody pinned.
      assert Map.drop(Map.from_struct(from_elixir), [:published_at]) ==
               Map.drop(Map.from_struct(from_http), [:published_at])

      assert from_elixir.checksum == from_http.checksum
    end
  end

  describe "the same read through both surfaces" do
    setup %{mount: mount} do
      mount = fresh(mount)
      _record = through_http(mount)

      %{mount: mount, opts: elixir_opts(mount)}
    end

    test "answers with the same definition, by version and published", %{
      mount: mount,
      opts: opts
    } do
      # `through_http/1` published version 1. A version 2 in progress beside it
      # is what makes the two reads different questions rather than two spellings
      # of one.
      {:ok, _draft} =
        Authoring.create_definition(Map.put(definition_body(), "version", 2), opts)

      {:ok, by_version} = Authoring.fetch_definition("intake", 1, opts)
      %{status: 200, body: sent} = call(mount, :get, "/definitions/intake/1")

      assert by_version.version == sent["version"]
      assert Atom.to_string(by_version.status) == sent["status"]
      assert EhSurveys.Web.Json.definition(by_version) == sent

      {:ok, published} = Authoring.fetch_published_definition("intake", opts)
      %{status: 200, body: sent_published} = call(mount, :get, "/definitions/intake")

      assert published.version == 1
      assert EhSurveys.Web.Json.definition(published) == sent_published

      # Both surfaces agree about the draft too, including that it is not what
      # the unversioned read answers.
      {:ok, draft} = Authoring.fetch_definition("intake", 2, opts)
      %{status: 200, body: sent_draft} = call(mount, :get, "/definitions/intake/2")

      assert draft.status == :draft
      assert EhSurveys.Web.Json.definition(draft) == sent_draft
      assert sent_published["version"] != sent_draft["version"]
    end

    test "answers with the same page of records", %{mount: mount, opts: opts} do
      {:ok, page} = Results.submissions("intake", [], opts)
      %{status: 200, body: body} = call(mount, :get, "/definitions/intake/submissions")

      assert Enum.map(page.rows, & &1.id) == Enum.map(body["submissions"], & &1["id"])
      assert Atom.to_string(page.include) == body["include"]
      assert page.limit == body["limit"]
      assert page.versions == body["versions"]

      row = hd(page.rows)
      sent = hd(body["submissions"])

      assert row.id == sent["id"]
      assert Atom.to_string(row.assurance) == sent["assurance"]
      assert row.definition_version == sent["definition"]["version"]
      assert row.superseded_by == sent["superseded_by"]
    end

    test "answers with the same answers, under the same filters", %{mount: mount, opts: opts} do
      {:ok, page} = Results.answers("intake", [keys: ["colour", "consent"]], opts)

      %{status: 200, body: body} =
        call(mount, :get, "/definitions/intake/answers?keys=colour,consent")

      assert Enum.map(page.rows, &{&1.submission_id, &1.question_key, &1.value}) ==
               Enum.map(body["answers"], &{&1["submission_id"], &1["question"], &1["value"]})
    end

    test "answers with the same counts", %{mount: mount, opts: opts} do
      {:ok, tally} = Results.tally("intake", [], opts)
      %{status: 200, body: body} = call(mount, :get, "/definitions/intake/tally")

      assert tally.submissions == body["submissions"]
      assert tally.versions == body["versions"]

      assert Enum.map(tally.questions, & &1.key) == Enum.map(body["questions"], & &1["key"])

      colour = Results.Tally.question(tally, "colour")
      sent = Enum.find(body["questions"], &(&1["key"] == "colour"))

      assert colour.answered == sent["answered"]
      assert colour.unpresented == sent["unpresented"]

      assert Enum.map(colour.options, &{&1.value, &1.selections}) ==
               Enum.map(sent["options"], &{&1["value"], &1["selections"]})
    end

    test "answers with the same record, whole", %{mount: mount, opts: opts} do
      {:ok, record} = Results.submission("h_record", opts)
      %{status: 200, body: body} = call(mount, :get, "/submissions/h_record")

      assert Submission.id(record) == body["id"]
      assert Submission.answers(record) == body["answers"]

      assert Enum.map(Submission.path(record), &Atom.to_string(&1.outcome)) ==
               Enum.map(body["path"], & &1["outcome"])

      assert Submission.digest(record) == body["digest"]
    end

    test "answers with the same evidence bundle", %{mount: mount, opts: opts} do
      {:ok, bundle} = Evidence.export("h_record", opts)
      %{status: 200, body: body} = call(mount, :get, "/submissions/h_record/evidence")

      assert bundle.id == body["id"]
      assert bundle.digest == body["digest"]
      assert Base.encode64(bundle.bytes) == body["bytes"]
      assert Atom.to_string(Evidence.verify(bundle)) == body["seal"]

      assert Enum.map(bundle.payload.steps, & &1.question) ==
               Enum.map(body["payload"]["steps"], & &1["question"])

      assert Enum.map(bundle.payload.steps, & &1.value) ==
               Enum.map(body["payload"]["steps"], & &1["value"])

      # The route encodes the bytes and hands out nothing else of its own.
      assert {:ok, bundle.bytes} == Base.decode64(body["bytes"])
    end

    test "and the stream is the same read, page size aside", %{mount: mount, opts: opts} do
      # `stream/3` has no route, deliberately: an export is a loop a host runs,
      # and ADR 0019 requires the routes to add no capability rather than to
      # carry every one. What it must not be is a *different* read, so it is
      # compared against the route that does exist.
      {:ok, stream} = Results.stream("intake", [limit: 1], opts)
      %{status: 200, body: body} = call(mount, :get, "/definitions/intake/submissions")

      assert Enum.map(Enum.to_list(stream), & &1.id) ==
               Enum.map(body["submissions"], & &1["id"])
    end
  end

  describe "going back, through both surfaces" do
    # `M41` criterion 6. Compared against each other rather than asserted
    # separately, for ADR 0019's reason: two surfaces over one domain drift
    # where nothing puts them side by side.
    setup %{mount: mount} do
      mount = fresh(mount)
      opts = elixir_opts(mount)

      {:ok, _draft} = Authoring.create_definition(definition_body(), opts)
      {:ok, _published, _warnings} = Authoring.publish_definition("intake", 1, opts)

      {:ok, _descriptor} =
        Fill.open("intake", Keyword.merge(opts, id: "b_draft", ttl: {:hours, 2}))

      {:ok, _d} = Fill.answer("b_draft", "consent", true, opts)
      {:ok, _d} = Fill.outcome("b_draft", "terms", :presented, opts)

      %{mount: mount, opts: opts}
    end

    test "the same page already passed", %{mount: mount, opts: opts} do
      {:ok, elixir} = Fill.page_at("b_draft", "consent", opts)
      %{status: 200, body: http} = call(mount, :get, "/fills/b_draft/pages/consent")

      # The whole rendering, not a member of it.
      assert EhSurveys.Web.Json.descriptor(elixir) == http

      # And it is the page passed rather than the page the fill is on, which is
      # what would make two identical wrong answers look right.
      assert Enum.map(elixir.questions, & &1.key) == ["consent"]
      assert {:ok, %{questions: [%{key: "colour"}]}} = Fill.descriptor("b_draft", opts)
    end

    test "and refuse the same node, with the same status", %{mount: mount, opts: opts} do
      assert {:error, {:validation, [question: {_message, [node: "sign"]}]}} =
               Fill.page_at("b_draft", "sign", opts)

      assert %{status: 422, body: %{"error" => "validation"}} =
               call(mount, :get, "/fills/b_draft/pages/sign")
    end

    test "and neither of them moves the fill", %{mount: mount, opts: opts} do
      {:ok, before} = Fill.descriptor("b_draft", opts)

      {:ok, _elixir} = Fill.page_at("b_draft", "consent", opts)
      %{status: 200} = call(mount, :get, "/fills/b_draft/pages/consent")

      {:ok, after_both} = Fill.descriptor("b_draft", opts)

      assert after_both.path == before.path
      assert after_both.progress == before.progress
      assert Enum.map(after_both.questions, & &1.key) == Enum.map(before.questions, & &1.key)
    end
  end

  describe "the router adds no capability the Elixir API lacks" do
    test "every route is one call to Authoring, Fill, Results or Evidence" do
      # Read from the router's own source: a route that reached past the two
      # domain modules would be the drift this test exists to catch, and it
      # would be invisible to any assertion about a response.
      source = File.read!(Path.join(__DIR__, "../lib/eh_surveys/web/router.ex"))

      called =
        Regex.scan(~r/(?:Authoring|Fill|Results|Evidence)\.([a-z_]+)\(/, source)
        |> Enum.map(&List.last/1)
        # `Authoring.error()` is a type, not a call.
        |> Enum.reject(&(&1 == "error"))
        |> Enum.uniq()
        |> Enum.sort()

      assert called == ~w(
               answer
               answers
               complete
               correct
               create_definition
               delete_definition
               descriptor
               export
               fetch_definition
               fetch_published_definition
               open
               outcome
               page_at
               publish_definition
               sign
               submission
               submissions
               tally
               update_definition
             )

      # And nothing else in the library is reached for. `EhSurveys.Store` and
      # `EhSurveys.Draft` are behind those two on purpose: a route calling a
      # store directly would be a route with no authorisation in front of it.
      refute source =~ ~r/\bStore\.[a-z_]+\(/
      refute source =~ ~r/\bDraft\.[a-z_]+\(/
      refute source =~ ~r/\bRunner\.[a-z_]+\(/

      # And the reads reach `EhSurveys.Results` rather than the four functions
      # it is built on: a route reading `Submission.load/1` or a store's page
      # directly would be a read with no authorisation and no scope in front
      # of it.
      refute source =~ ~r/\bSubmission\.[a-z_]+\(/
      refute source =~ ~r/\bFilters\.[a-z_]+\(/
    end

    test "and every route asks one of the library's ten actions", %{mount: mount} do
      # Recorded from a real run rather than read out of the source: what a
      # route asks is what its `Access` adapter was asked, and an action the
      # library does not know would have been refused before the adapter saw it
      # (`EhSurveys.Access` checks the action first).
      defmodule Recording do
        @moduledoc false
        @behaviour EhSurveys.Access

        @impl EhSurveys.Access
        def authorize({action, reference}, _context) do
          send(self(), {:asked, action, reference})
          EhSurveys.Grant.new(identity_method: "staff_sso", operator_ref: "staff_7")
        end
      end

      mount =
        mount
        |> fresh()
        |> Keyword.merge(
          mint_id: minting(["h_draft", "h_record", "h_draft_2", "h_record_2"]),
          config: EhSurveys.Config.resolve(access: Recording)
        )

      %{status: 201} = call(mount, :post, "/definitions", definition_body())
      %{status: 200} = call(mount, :patch, "/definitions/intake/1", %{"assurance" => "plain"})
      %{status: 200} = call(mount, :post, "/definitions/intake/1/publish")
      %{status: 201} = call(mount, :post, "/definitions/intake/fills", %{})
      %{status: 200} = call(mount, :get, "/fills/h_draft")

      %{status: 200} =
        call(mount, :post, "/fills/h_draft/answers", %{"question" => "consent", "value" => false})

      # `M41`'s read, in the run that records what every route asks: it adds a
      # route and no action, which is the claim rather than a preference.
      %{status: 200} = call(mount, :get, "/fills/h_draft/pages/consent")

      %{status: 201} = call(mount, :post, "/fills/h_draft/complete", %{})

      %{status: 201} = call(mount, :post, "/definitions/intake/fills", %{})

      %{status: 200} =
        call(mount, :post, "/fills/h_draft_2/answers", %{
          "question" => "consent",
          "value" => false
        })

      %{status: 201} =
        call(mount, :post, "/submissions/h_record/corrections", %{
          "draft_id" => "h_draft_2",
          "reason" => "a correction"
        })

      %{status: 200} = call(mount, :get, "/definitions/intake/submissions")
      %{status: 200} = call(mount, :get, "/definitions/intake/answers")
      %{status: 200} = call(mount, :get, "/definitions/intake/tally")
      %{status: 200} = call(mount, :get, "/submissions/h_record")
      %{status: 200} = call(mount, :get, "/submissions/h_record/evidence")

      %{status: 201} = call(mount, :post, "/definitions", definition_body(%{"slug" => "spare"}))
      %{status: 204} = call(mount, :delete, "/definitions/spare/1")

      asked = drain([])

      assert Enum.uniq(Enum.map(asked, &elem(&1, 0))) |> Enum.sort() == [
               :complete,
               :continue_draft,
               :correct,
               :create_definition,
               :edit_definition,
               :export_evidence,
               :open_draft,
               :publish_definition,
               :read
             ]

      # Every one of them is one the library knows, which is what makes the
      # adapter reachable at all.
      for {action, _reference} <- asked, do: assert(action in EhSurveys.Access.actions())

      # And each names the thing the route was about: a slug for the four that
      # name a definition, and the host's own identifier for the rest.
      assert {:create_definition, "intake"} in asked
      assert {:open_draft, "intake"} in asked
      assert {:continue_draft, "h_draft"} in asked
      assert {:complete, "h_draft"} in asked
      assert {:correct, "h_record"} in asked

      # A read names the thing being read: the slug for a page, a tally or a
      # stream, and the record's own identifier for one record.
      assert {:read, "intake"} in asked
      assert {:read, "h_record"} in asked

      # An export names the record, and it is the **only** action that route
      # asks: `M22` settled that it is asked instead of `{:read, id}` rather
      # than as well as it, so that no host has to grant a collection read in
      # order to permit one export.
      assert {:export_evidence, "h_record"} in asked

      exported = Enum.filter(asked, &(elem(&1, 1) == "h_record"))
      assert :export_evidence in Enum.map(exported, &elem(&1, 0))

      # Not the router's business, and never asked by it. An erasure is
      # irreversible and is carried out on a determination somebody made about
      # one person's request, so the shipped router does not turn it into a
      # `DELETE` (ADR 0023). A host that wants one mounts a route of its own
      # around `EhSurveys.Erasure.execute/2`.
      refute Enum.any?(asked, &(elem(&1, 0) == :erase))
    end
  end

  describe "a descriptor field carries the same members on both surfaces" do
    alias EhSurveys.Descriptor.Field
    alias EhSurveys.FieldType
    alias EhSurveys.Question
    alias EhSurveys.Web.Json

    defp field_for(type) do
      {:ok, question} =
        Question.new(%{key: "q", label: "A question", gate: :optional, type: type})

      Field.for(question, nil, nil)
    end

    # Asserted against each other rather than separately: a `config` dropped
    # from `Json.field/1`, or filtered in one place and not the other, fails
    # here. Two separate assertions about two expected shapes would not.
    test "config on the struct is config in the body, for every built-in type" do
      for name <- FieldType.Loader.built_in() do
        {:ok, type} = FieldType.Loader.load(%{"type" => name, "config" => config_for(name)})
        field = field_for(type)

        body = field |> Json.field() |> Map.get("config")

        assert body == jsonified(field.config),
               "#{name}: the body's config is not the struct's"
      end
    end

    test "and for a host type the library has never heard of" do
      {:ok, type} =
        FieldType.Loader.load(
          %{
            "type" => "conformance_choice",
            "config" => %{
              "options" => [%{"value" => "a", "label" => "A"}],
              "allow_other" => true
            }
          },
          [EhSurveys.Store.Conformance.HostLoader]
        )

      field = field_for(type)
      body = Json.field(field)

      assert body["config"] == field.config
      assert body["config"]["allow_other"] == true
    end

    # A grid is the case that could not be drawn at all before `config`: its
    # `options` are the columns and its rows are only here.
    test "a grid's rows reach a client, and are not its options" do
      {:ok, grid} =
        FieldType.Grid.from_config(%{
          "rows" => [%{"value" => "morning", "label" => "Morning"}],
          "columns" => [%{"value" => "yes", "label" => "Yes"}]
        })

      body = grid |> field_for() |> Json.field()

      assert body["config"]["rows"] == [%{"value" => "morning", "label" => "Morning"}]
      assert body["options"] == [%{"value" => "yes", "label" => "Yes"}]
    end

    defp config_for(name) when name in ["select_one", "select_many", "ranking"],
      do: %{"options" => [%{"value" => "a", "label" => "A"}]}

    defp config_for("grid"),
      do: %{
        "rows" => [%{"value" => "r", "label" => "R"}],
        "columns" => [%{"value" => "c", "label" => "C"}]
      }

    # Bounds, not `%{}`, for every type that has them: `Config.pack/1` drops a
    # nil bound, so a fixture of `%{}` makes this comparison `%{} == %{}` and
    # the assertion stops being able to fail. A config emitted from only some
    # of its keys would have passed.
    defp config_for("number"), do: %{"min" => 0, "max" => 600}
    defp config_for("date"), do: %{"min" => "2026-01-01", "max" => "2026-12-31"}
    defp config_for("text"), do: %{"min_length" => 1, "max_length" => 40, "pattern" => "^[A-Z]"}
    defp config_for("long_text"), do: %{"min_length" => 1, "max_length" => 400}
    defp config_for("scale"), do: %{"min" => 0, "max" => 10, "min_label" => "Low"}

    defp config_for(_name), do: %{}

    # `Json` turns a `Date` or a `Time` in a config bound into the string a
    # body carries, so the comparison goes through the same conversion rather
    # than expecting the struct's own terms.
    defp jsonified(config), do: config |> Jason.encode!() |> Jason.decode!()
  end
end
