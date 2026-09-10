defmodule EhSurveys.AuthoringTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Access
  alias EhSurveys.Authoring
  alias EhSurveys.Config
  alias EhSurveys.Grant
  alias EhSurveys.MemoryStore
  alias EhSurveys.Store.Conformance.Fixtures

  doctest Authoring
  doctest EhSurveys.Authoring.Params

  defmodule Author do
    @moduledoc false
    @behaviour Access

    @impl Access
    def authorize({_action, _reference}, :author) do
      Grant.new(identity_method: "staff_sso", operator_ref: "staff_7")
    end

    def authorize({action, _reference}, _context), do: {:error, {:not_an_author, action}}
  end

  defmodule Filler do
    @moduledoc false
    @behaviour Access

    # Grants the fill and refuses every authoring action, which is the shape
    # `Public` has and the shape most hosts will write.
    @impl Access
    def authorize({action, _reference}, _context)
        when action in [:open_draft, :continue_draft, :complete] do
      Grant.new(identity_method: "public")
    end

    def authorize({action, _reference}, _context), do: {:error, {:not_an_author, action}}
  end

  defp minimal(overrides \\ %{}) do
    Map.merge(
      %{
        "slug" => "intake",
        "kind" => "survey",
        "assurance" => "plain",
        "signature_required" => "none",
        "entry" => "agree",
        "questions" => [
          %{"key" => "agree", "label" => "Do you agree?", "gate" => "optional", "type" => "boolean"}
        ],
        "edges" => %{"agree" => [%{"target" => %{"terminal" => "done"}}]}
      },
      overrides
    )
  end

  describe "creating" do
    test "stores a draft built from plain data, and reads it back as structs" do
      %{opts: opts} = setup_context()

      assert {:ok, definition} = Authoring.create_definition(minimal(), opts)
      assert definition.status == :draft
      assert definition.version == 1
      assert [question] = definition.questions
      assert question.key == "agree"
      assert EhSurveys.Question.type_name(question) == "boolean"
    end

    test "reads the same request from atom keys and from Elixir structs" do
      %{opts: opts} = setup_context()

      {:ok, from_strings} = Authoring.create_definition(minimal(), opts)

      {:ok, question} =
        EhSurveys.Question.new(%{
          key: "agree",
          label: "Do you agree?",
          gate: :optional,
          type: %EhSurveys.FieldType.Boolean{}
        })

      {:ok, from_structs} =
        Authoring.create_definition(
          %{
            slug: "intake2",
            kind: :survey,
            assurance: :plain,
            signature_required: :none,
            entry: "agree",
            questions: [question],
            edges: %{"agree" => [%{target: {:terminal, "done"}}]}
          },
          opts
        )

      assert %{from_strings | slug: "intake2"} == from_structs
    end

    test "a host field type is authorable the moment its loader is passed" do
      %{opts: opts} = setup_context()

      attrs =
        minimal(%{
          "questions" => [
            %{
              "key" => "clinic",
              "label" => "Which site?",
              "gate" => "optional",
              "type" => "conformance_choice",
              "config" => %{
                "options" => [%{"value" => "north", "label" => "North"}],
                "allow_other" => false
              }
            }
          ],
          "entry" => "clinic",
          "edges" => %{"clinic" => [%{"target" => %{"terminal" => "done"}}]}
        })

      assert {:ok, definition} = Authoring.create_definition(attrs, opts)
      assert [question] = definition.questions
      assert EhSurveys.Question.type_name(question) == "conformance_choice"
    end

    test "a misspelt member is refused rather than silently defaulted" do
      %{opts: opts} = setup_context()

      attrs = minimal() |> Map.delete("signature_required") |> Map.put("signature_requird", "none")

      assert {:error, {:validation, errors}} = Authoring.create_definition(attrs, opts)
      messages = for {_field, {message, opts}} <- errors, do: {message, opts}

      assert {"does not have the member %{member}", [member: "signature_requird"]} in messages
    end

    test "an unknown field type says so, and names nothing it cannot place" do
      %{opts: opts} = setup_context()

      attrs =
        minimal(%{
          "questions" => [
            %{"key" => "agree", "label" => "?", "gate" => "required", "type" => "carrier_pigeon"}
          ]
        })

      assert {:error, {:validation, [type: {message, opts}]}} =
               Authoring.create_definition(attrs, opts)

      assert message == "unknown field type %{type}"
      assert opts[:type] == "carrier_pigeon"
    end

    test "an empty draft is legal here, and only publishing refuses one" do
      %{opts: opts} = setup_context()

      attrs = minimal() |> Map.drop(["questions", "entry", "edges"])

      assert {:ok, definition} = Authoring.create_definition(attrs, opts)
      assert definition.questions == []

      assert {:error, {:validation, errors}} =
               Authoring.publish_definition("intake", 1, opts)

      assert {:questions, {"must contain at least one question", []}} in errors
    end

    test "a slug that is not a slug is refused before anything is authorised" do
      %{opts: opts, table: table} = setup_context()
      opts = Keyword.put(opts, :context, :not_an_author)

      assert {:error, {:validation, [slug: _reason]}} =
               Authoring.create_definition(minimal(%{"slug" => "Intake Form"}), opts)

      assert stored(table) == 0
    end
  end

  describe "editing" do
    test "replaces the members it carries and leaves the rest alone" do
      %{opts: opts} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(), opts)

      assert {:ok, edited} =
               Authoring.update_definition(
                 "intake",
                 1,
                 %{"signature_required" => "electronic"},
                 opts
               )

      assert edited.signature_required == :electronic
      assert edited.assurance == :plain
      assert [%{key: "agree"}] = edited.questions
    end

    test "cannot change the slug or the version, because those identify it" do
      %{opts: opts} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(), opts)

      assert {:error, {:validation, errors}} =
               Authoring.update_definition("intake", 1, %{"slug" => "other", "version" => 4}, opts)

      assert Keyword.keys(errors) == [:slug, :version]
    end

    test "editing a published version creates the next one, and says which" do
      %{opts: opts} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(), opts)
      {:ok, published, _warnings} = Authoring.publish_definition("intake", 1, opts)

      assert published.version == 1
      assert published.status == :published

      assert {:ok, next} =
               Authoring.update_definition("intake", 1, %{"assurance" => "sealed"}, opts)

      assert next.version == 2
      assert next.status == :draft
      assert next.assurance == :sealed

      # The published version is untouched.
      assert {:ok, ^published} = MemoryStore.fetch_definition("intake", 1, opts)
    end

    test "refuses rather than overwriting a draft of the next version" do
      %{opts: opts} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(), opts)
      {:ok, _published, _warnings} = Authoring.publish_definition("intake", 1, opts)
      {:ok, _next} = Authoring.update_definition("intake", 1, %{"assurance" => "sealed"}, opts)

      assert {:error, {:conflict, :draft_exists}} =
               Authoring.update_definition("intake", 1, %{"assurance" => "signed"}, opts)
    end

    test "an edit is validated the way a creation is" do
      %{opts: opts} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(), opts)

      assert {:error, {:validation, [assurance: _reason]}} =
               Authoring.update_definition("intake", 1, %{"assurance" => "gilt_edged"}, opts)
    end

    test "editing a definition that is not stored is not found" do
      %{opts: opts} = setup_context()

      assert {:error, :not_found} =
               Authoring.update_definition("intake", 1, %{"assurance" => "sealed"}, opts)
    end
  end

  describe "publishing" do
    test "freezes the version and records who did it, from the grant" do
      %{opts: opts} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(), opts)

      assert {:ok, published, []} = Authoring.publish_definition("intake", 1, opts)
      assert published.status == :published
      assert published.published_by == "staff_7"
      assert String.starts_with?(published.checksum, "d3-sha256:")
    end

    test "returns the warnings the analyser produced, and they do not block" do
      %{opts: opts} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(%{"assurance" => "sealed"}), opts)
      {:ok, _v1, _warnings} = Authoring.publish_definition("intake", 1, opts)
      {:ok, _next} = Authoring.update_definition("intake", 1, %{"assurance" => "plain"}, opts)

      assert {:ok, published, warnings} = Authoring.publish_definition("intake", 2, opts)
      assert published.assurance == :plain
      assert [{:assurance, {message, _opts}}] = warnings
      assert message =~ "lower"
    end

    test "an explicit :published_by wins over the grant's actor" do
      %{opts: opts} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(), opts)

      assert {:ok, published, []} =
               Authoring.publish_definition("intake", 1, Keyword.put(opts, :published_by, "batch"))

      assert published.published_by == "batch"
    end
  end

  describe "deleting" do
    test "removes a draft and refuses a published version" do
      %{opts: opts} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(), opts)

      assert :ok = Authoring.delete_definition("intake", 1, opts)
      assert {:error, :not_found} = MemoryStore.fetch_definition("intake", 1, opts)

      {:ok, _created} = Authoring.create_definition(minimal(), opts)
      {:ok, _published, []} = Authoring.publish_definition("intake", 1, opts)

      assert {:error, {:conflict, :published_definition}} =
               Authoring.delete_definition("intake", 1, opts)
    end
  end

  describe "authorisation" do
    test "fails closed with nothing configured, and writes nothing" do
      %{opts: opts, table: table} = setup_context()
      opts = Keyword.put(opts, :config, Config.resolve([]))

      assert {:error, {:unauthorized, {:denied, :no_access_implementation_is_configured}}} =
               Authoring.create_definition(minimal(), opts)

      assert stored(table) == 0
    end

    test "a denial writes nothing, and carries the host's own reason" do
      %{opts: opts, table: table} = setup_context()
      opts = Keyword.put(opts, :config, Config.resolve(access: Filler))

      assert {:error, {:unauthorized, {:denied, {:not_an_author, :create_definition}}}} =
               Authoring.create_definition(minimal(), opts)

      assert stored(table) == 0
    end

    test "each of the three authoring actions is asked separately" do
      asked =
        for action <- [:create_definition, :edit_definition, :publish_definition] do
          Access.authorize({action, "intake"}, :author, config: Config.resolve(access: Author))
        end

      assert Enum.all?(asked, &match?({:ok, %Grant{}}, &1))
    end

    test "editing is asked before the definition is read" do
      %{opts: opts, table: table} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(), opts)
      before = MemoryStore.fetch_definition("intake", 1, opts)

      denied = Keyword.put(opts, :config, Config.resolve(access: Filler))

      assert {:error, {:unauthorized, _refusal}} =
               Authoring.update_definition("intake", 1, %{"assurance" => "sealed"}, denied)

      assert MemoryStore.fetch_definition("intake", 1, opts) == before
      assert stored(table) == 1
    end

    test "the context is the host's and reaches the adapter untouched" do
      %{opts: opts} = setup_context()

      # A term the library has no clause for.
      opaque = {self(), fn -> :ok end, make_ref()}

      defmodule Echo do
        @moduledoc false
        @behaviour Access

        @impl Access
        def authorize({_action, _reference}, context) do
          send(elem(context, 0), {:context, context})
          Grant.new(identity_method: "opaque")
        end
      end

      opts = Keyword.merge(opts, context: opaque, config: Config.resolve(access: Echo))

      assert {:ok, _definition} = Authoring.create_definition(minimal(), opts)
      assert_received {:context, ^opaque}
    end
  end

  describe "published_by" do
    test "falls back to the subject when the grant names no operator" do
      defmodule Subject do
        @moduledoc false
        @behaviour Access

        @impl Access
        def authorize({_action, _reference}, _context) do
          Grant.new(identity_method: "sso", subject_ref: "u_9")
        end
      end

      %{opts: opts} = setup_context()
      opts = Keyword.put(opts, :config, Config.resolve(access: Subject))

      {:ok, _created} = Authoring.create_definition(minimal(), opts)
      {:ok, published, []} = Authoring.publish_definition("intake", 1, opts)

      assert published.published_by == "u_9"
    end

    test "an explicit nil is a caller saying nobody, and is not overridden" do
      %{opts: opts} = setup_context()
      {:ok, _created} = Authoring.create_definition(minimal(), opts)

      assert {:ok, published, []} =
               Authoring.publish_definition("intake", 1, Keyword.put(opts, :published_by, nil))

      # The grant names `staff_7`. A caller that said nobody said something.
      assert published.published_by == nil
    end

    test "an anonymous grant publishes with no attribution, which is a real answer" do
      defmodule Anonymous do
        @moduledoc false
        @behaviour Access

        @impl Access
        def authorize({_action, _reference}, _context), do: Grant.new(identity_method: "batch")
      end

      %{opts: opts} = setup_context()
      opts = Keyword.put(opts, :config, Config.resolve(access: Anonymous))

      {:ok, _created} = Authoring.create_definition(minimal(), opts)
      {:ok, published, []} = Authoring.publish_definition("intake", 1, opts)

      assert published.published_by == nil
    end
  end

  describe "the configuration" do
    test "is resolved from the application environment when none is passed" do
      %{opts: opts} = setup_context()

      # Nothing is configured in the test environment, so the library's own
      # default — deny everything — is what answers.
      assert {:error, {:unauthorized, {:denied, :no_access_implementation_is_configured}}} =
               Authoring.create_definition(minimal(), Keyword.delete(opts, :config))
    end
  end

  describe "a definition the constructor still refuses" do
    test "a classification that is an atom and not an identifier" do
      %{opts: opts} = setup_context()

      assert {:error, {:validation, [kind: {message, _opts}]}} =
               Authoring.create_definition(minimal() |> Map.put("kind", :"Not A Kind"), opts)

      assert message =~ "must be an atom matching"
    end
  end

  describe "a store that answers with something else" do
    defmodule Faulty do
      @moduledoc false
      @behaviour EhSurveys.Store

      # Answers `put_definition/2` and `publish_definition/3` from the real
      # store, and makes `fetch_definition/3` fail in a way that is neither
      # "here it is" nor "there is none".
      @impl EhSurveys.Store
      def put_definition(definition, opts), do: MemoryStore.put_definition(definition, opts)

      @impl EhSurveys.Store
      def fetch_definition(slug, version, opts) do
        case Process.get({__MODULE__, :fetch}) do
          {^version, answer} -> answer
          _otherwise -> MemoryStore.fetch_definition(slug, version, opts)
        end
      end

      @impl EhSurveys.Store
      def fetch_published_definition(slug, opts),
        do: MemoryStore.fetch_published_definition(slug, opts)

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

    test "an error that is neither found nor absent travels back untouched" do
      %{opts: opts} = setup_context()
      opts = Keyword.put(opts, :store, Faulty)

      {:ok, _created} = Authoring.create_definition(minimal(), opts)
      {:ok, _published, []} = Authoring.publish_definition("intake", 1, opts)

      # The version being edited reads normally; the *next* version — the one
      # an edit of a published definition would become — is what fails.
      Process.put({Faulty, :fetch}, {2, {:error, {:validation, [state: {"is malformed", []}]}}})

      on_exit(fn -> Process.delete({Faulty, :fetch}) end)

      assert {:error, {:validation, [state: {"is malformed", []}]}} =
               Authoring.update_definition("intake", 1, %{"assurance" => "sealed"}, opts)
    end
  end

  describe "the store option" do
    test "a module that is not a store is a validation error, not a crash" do
      %{opts: opts} = setup_context()

      for given <- [nil, "MemoryStore", MyApp.NoSuchStore, EhSurveys.Definition] do
        assert {:error, {:validation, [store: {message, _opts}]}} =
                 Authoring.create_definition(minimal(), Keyword.put(opts, :store, given))

        assert message =~ "must be a module implementing"
      end
    end
  end

  defp setup_context do
    {:ok, table} = MemoryStore.start_link()

    %{
      table: table,
      opts: [
        store: MemoryStore,
        table: table,
        loaders: Fixtures.loaders(),
        context: :author,
        config: Config.resolve(access: Author)
      ]
    }
  end

  defp stored(table), do: table |> Agent.get(& &1.definitions) |> map_size()
end
