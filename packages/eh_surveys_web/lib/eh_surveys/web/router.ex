defmodule EhSurveys.Web.Router do
  @moduledoc """
  The JSON API: a `Plug` router the host mounts in its own endpoint.

  **A router, not a server** (ADR 0019). Nothing here starts an endpoint, an
  acceptor, a socket or a pool — the same rule that keeps the `Repo` the
  host's. The host keeps its TLS, its logging, its rate limiting and its error
  tracker, and keeps them configured in one place rather than two.

      forward "/surveys",
        to: EhSurveys.Web.Router,
        init_opts: [
          store: MyApp.Surveys.Store,
          draft_store: MyApp.Surveys.Store,
          channel: "web",
          mint_id: &MyApp.ids/0,
          ttl: {:hours, 4},
          repo: MyApp.Repo,
          prefix: "public"
        ]

  A plain `Plug.Router` application mounts it the same way. There is no
  framework in the package's name because there is no framework in the package
  (ADR 0019).

  ## It adds no capability the Elixir API lacks

  Every route is one call to `EhSurveys.Authoring`, `EhSurveys.Fill` or
  `EhSurveys.Results` and nothing else. That is not modesty: it is the only
  thing that keeps two surfaces over one domain from drifting apart, and the
  suite checks it by running the same scenario through both and comparing what
  came out.

  ## The conn is the context, and this package never looks at who is calling

  Authorisation reaches `EhSurveys.Access.authorize/2` with the `Plug.Conn` as
  its `context`, which the library never inspects. So this package carries no
  notion of identity, no session and no token — which is precisely what lets a
  host put its own authentication in front of the router and change it later
  without touching anything here. A host with an actor in `conn.assigns`
  supplies `:context` and reaches for it (`EhSurveys.Web.Options`).

  ## The routes

  | Method | Path | Action asked | Answers |
  |---|---|---|---|
  | `POST` | `/definitions` | `{:create_definition, slug}` | `201` the definition |
  | `PATCH` | `/definitions/:slug/:version` | `{:edit_definition, slug}` | `200` the definition, at the version that was written |
  | `POST` | `/definitions/:slug/:version/publish` | `{:publish_definition, slug}` | `200` the definition and its warnings |
  | `DELETE` | `/definitions/:slug/:version` | `{:edit_definition, slug}` | `204` |
  | `POST` | `/definitions/:slug/fills` | `{:open_draft, slug}` | `201` the descriptor |
  | `GET` | `/fills/:id` | `{:continue_draft, id}` | `200` the descriptor |
  | `GET` | `/fills/:id/pages/:question` | `{:continue_draft, id}` | `200` the descriptor for a page already passed |
  | `POST` | `/fills/:id/answers` | `{:continue_draft, id}` | `200` the descriptor |
  | `POST` | `/fills/:id/outcomes` | `{:continue_draft, id}` | `200` the descriptor |
  | `POST` | `/fills/:id/signatures` | `{:continue_draft, id}` | `200` the descriptor |
  | `POST` | `/fills/:id/complete` | `{:complete, id}` | `201` the record's identity |
  | `POST` | `/submissions/:id/corrections` | `{:correct, id}` | `201` the record's identity |
  | `GET` | `/definitions/:slug/:version` | `{:edit_definition, slug}` | `200` the definition, at that version, draft or published |
  | `GET` | `/definitions/:slug` | `{:edit_definition, slug}` | `200` the **published** definition; `404` when only drafts exist |
  | `GET` | `/definitions/:slug/submissions` | `{:read, slug}` | `200` one page of records |
  | `GET` | `/definitions/:slug/answers` | `{:read, slug}` | `200` one page of answers |
  | `GET` | `/definitions/:slug/tally` | `{:read, slug}` | `200` the counts |
  | `GET` | `/submissions/:id` | `{:read, id}` | `200` one record, whole |
  | `GET` | `/submissions/:id/evidence` | `{:export_evidence, id}` | `200` the bytes, the digest and the projection |

  ## The four reads

  Each is one call to `EhSurveys.Results` and adds nothing to it (ADR 0019).
  What that means in practice is worth stating, because it is the part a
  reader assumes rather than checks:

    * **a superseded record is excluded by default**, and every body says
      which it is — `"include": "current"` or `"superseded"` (design §2.7).
    * **the grant's scope is the read's scope.** There is no `scope`
      parameter, so no client can widen a read by editing a URL, and a record
      outside the scope is a `404` rather than a `403`: saying anything else
      would disclose that a record with that id exists.
      `EhSurveys.Store.Filters` documents the rule.
    * **filters are query parameters, and an unknown one is a `422`.**
      `EhSurveys.Web.Query` is the vocabulary. A misspelt parameter that was
      ignored would widen the read silently.
    * **a page carries no label and no canonical byte.** A label belongs to a
      definition version; `GET /submissions/:id` carries the record's own
      pinned snapshot, which is the text that respondent actually saw.

  ## The export is not a fifth read

  `GET /submissions/:id/evidence` is one call to `EhSurveys.Evidence.export/2`
  and asks `{:export_evidence, id}` — **not** `{:read, id}`, and not both.
  That module says why one question rather than two, and
  `EhSurveys.Access` says what a yes to it hands out: the answers, the pinned
  question text, the signature geometry and the canonical bytes, base64
  encoded. It is the widest yes in the vocabulary, both shipped adapters refuse
  it, and the grant's scope applies exactly as it does to a read.

  Erasure has no route, deliberately, and ADR 0023 says why: it is
  irreversible, is carried out on a determination somebody made about one
  person's request, and is not a self-service operation.

  ## Request and response shapes

  Every request body is JSON, and a body that is not is `400`. Every response
  is JSON.

      POST /definitions
      {"slug": "intake", "kind": "survey", "assurance": "sealed",
       "signature_required": "none", "entry": "agree",
       "questions": [{"key": "agree", "label": "Do you agree?",
                      "gate": "required", "type": "boolean"}],
       "edges": {"agree": [{"target": {"terminal": "done"}}]}}

      PATCH /definitions/intake/1
      {"assurance": "signed"}

      POST /definitions/intake/fills
      {"device_ref": "tablet_3"}          -- optional

      POST /fills/:id/answers
      {"question": "agree", "value": true}

      POST /fills/:id/outcomes
      {"question": "notes", "outcome": "skipped"}

      POST /fills/:id/signatures
      {"question": "sign", "ink": {"h": 200, "strokes": [[[0.0, 0.5]]], "w": 400}}

      POST /fills/:id/complete
      {"signer_role": "subject"}          -- optional

      POST /submissions/:id/corrections
      {"draft_id": "d_92", "reason": "the name was wrong"}

      GET /definitions/intake/submissions?limit=50&include=superseded
      GET /definitions/intake/answers?keys=colour,age&answer[]=age:gte:number:18
      GET /definitions/intake/tally?version=2
      GET /definitions/intake/submissions
        ?after_submitted_at=2026-09-07T08:30:00.123456Z&after_id=r_41

  Identifiers are minted by the host's `:mint_id`, never by the client: with
  `EhSurveys.Access.Public` the draft's id is the only thing between one
  respondent and another's answers, and a client that chose it could choose
  somebody else's.

  ## Error mapping

  | Outcome | Status | Body |
  |---|---|---|
  | `{:unauthorized, refusal}` | `403` | `{"error": "forbidden"}` |
  | `:not_found` | `404` | `{"error": "not_found"}` |
  | `{:conflict, reason}` | `409` | `{"error": "conflict", "reason": "stale"}` |
  | `{:validation, errors}` | `422` | `{"error": "validation", "errors": [...]}` |
  | `{:reprompt, errors}` | `422` | `{"error": "reprompt", "errors": [...]}` |
  | a body that is not JSON | `400` | `{"error": "malformed_body"}` |
  | a body larger than the limit | `413` | `{"error": "body_too_large"}` |
  | no such route | `404` | `{"error": "no_route"}` |

  **A refusal says only that it was refused.** The reason `EhSurveys.Access`
  carries is the *host's* own term, and it may be a struct, a changeset or an
  internal explanation nobody meant a client to read. A host that wants to tell
  a client why has the reason and its own error handler.

  A reprompt and a validation error share a status and are told apart by
  `"error"`, because they are the same HTTP situation and two different
  application ones: a reprompt means ask the respondent again, and a validation
  error means fix the request.

  ## A host must keep body parsers off this router's path

  Every route with a body reads it **raw**, with `Plug.Conn.read_body/2`, and a
  body can be read once. `Plug.Parsers` consumes it, so a host that runs parsers
  in front of this router hands it an empty body — and the answer is a `422`
  naming every required member of a request that carried all of them, which
  sends you looking at your JSON rather than at your pipeline.

  A bare `Plug.Router` host meets this never, because it has no parsers. A
  **Phoenix** host meets it immediately, because a generated endpoint runs
  `Plug.Parsers` above its router: skip them for the forwarded path, or give
  that path an endpoint of its own.

  The router says so rather than leaving you to it. A body that reads empty
  while `conn.body_params` holds something is a body somebody else has already
  read, and the answer is `400` with `"body_already_read"` — which names the
  pipeline instead of the JSON. It cannot repair the request: the bytes are
  gone by then, and a router that guessed at the parsed params would be
  accepting whatever parser a host happened to mount.

  """

  use Plug.Router

  alias EhSurveys.Authoring
  alias EhSurveys.Evidence
  alias EhSurveys.Fill
  alias EhSurveys.Results
  alias EhSurveys.Web.Json
  alias EhSurveys.Web.Options
  alias EhSurveys.Web.Query

  # A megabyte, which is a definition with a great many questions and no
  # attachment — this package moves no files (`docs/design.md` §6).
  @body_limit 1_000_000

  plug(:match)
  plug(:dispatch)

  @impl Plug
  def init(opts), do: Options.validate!(opts)

  @impl Plug
  def call(conn, opts) do
    conn
    |> put_private(:eh_surveys, opts)
    |> super(opts)
  end

  post "/definitions" do
    with_body(conn, fn conn, body ->
      answer(conn, 201, Authoring.create_definition(body, call_opts(conn)), &Json.definition/1)
    end)
  end

  patch "/definitions/:slug/:version" do
    with_version(conn, version, fn conn, version ->
      with_body(conn, fn conn, body ->
        answer(
          conn,
          200,
          Authoring.update_definition(slug, version, body, call_opts(conn)),
          &Json.definition/1
        )
      end)
    end)
  end

  post "/definitions/:slug/:version/publish" do
    with_version(conn, version, fn conn, version ->
      case Authoring.publish_definition(slug, version, call_opts(conn)) do
        {:ok, definition, warnings} ->
          send_json(conn, 200, %{
            "definition" => Json.definition(definition),
            "warnings" => Json.errors(warnings)
          })

        {:error, error} ->
          send_error(conn, error)
      end
    end)
  end

  delete "/definitions/:slug/:version" do
    with_version(conn, version, fn conn, version ->
      case Authoring.delete_definition(slug, version, call_opts(conn)) do
        :ok -> send_resp(conn, 204, "")
        {:error, error} -> send_error(conn, error)
      end
    end)
  end

  post "/definitions/:slug/fills" do
    with_body(conn, fn conn, body ->
      opts =
        conn
        |> call_opts()
        |> Keyword.put(:id, Options.mint_id(options(conn)))
        |> put_optional(:device_ref, body["device_ref"])

      answer(conn, 201, Fill.open(slug, opts), &Json.descriptor/1)
    end)
  end

  get "/fills/:id" do
    answer(conn, 200, Fill.descriptor(id, call_opts(conn)), &Json.descriptor/1)
  end

  # Going back is a read of a page, so it is a `GET` at a path that names the
  # page rather than a parameter that changes what `/fills/:id` means. It asks
  # `{:continue_draft, id}` like every other route on a fill, and it writes
  # nothing: the draft is where it was before the request and after it.
  get "/fills/:id/pages/:question" do
    answer(conn, 200, Fill.page_at(id, question, call_opts(conn)), &Json.descriptor/1)
  end

  post "/fills/:id/answers" do
    with_body(conn, fn conn, body ->
      with_question(conn, body, fn conn, key ->
        answer(
          conn,
          200,
          Fill.answer(id, key, body["value"], call_opts(conn)),
          &Json.descriptor/1
        )
      end)
    end)
  end

  post "/fills/:id/outcomes" do
    with_body(conn, fn conn, body ->
      with_question(conn, body, fn conn, key ->
        with_outcome(conn, body, fn conn, outcome ->
          answer(
            conn,
            200,
            Fill.outcome(id, key, outcome, call_opts(conn)),
            &Json.descriptor/1
          )
        end)
      end)
    end)
  end

  post "/fills/:id/signatures" do
    with_body(conn, fn conn, body ->
      with_question(conn, body, fn conn, key ->
        answer(
          conn,
          200,
          Fill.sign(id, key, body["ink"], call_opts(conn)),
          &Json.descriptor/1
        )
      end)
    end)
  end

  post "/fills/:id/complete" do
    with_body(conn, fn conn, body ->
      opts =
        conn
        |> call_opts()
        |> Keyword.put(:id, Options.mint_id(options(conn)))
        |> put_optional(:signer_role, body["signer_role"])

      answer(conn, 201, Fill.complete(id, opts), &Json.submission/1)
    end)
  end

  post "/submissions/:id/corrections" do
    with_body(conn, fn conn, body ->
      with_member(conn, body, :draft_id, fn conn, draft_id ->
        with_member(conn, body, :reason, fn conn, reason ->
          opts =
            conn
            |> call_opts()
            |> Keyword.merge(id: Options.mint_id(options(conn)), reason: reason)
            |> put_optional(:signer_role, body["signer_role"])

          answer(conn, 201, Fill.correct(draft_id, id, opts), &Json.submission/1)
        end)
      end)
    end)
  end

  get "/definitions/:slug/submissions" do
    with_filters(conn, fn conn, filters ->
      answer(
        conn,
        200,
        Results.submissions(slug, filters, call_opts(conn)),
        &Json.page(&1, "submissions")
      )
    end)
  end

  get "/definitions/:slug/answers" do
    with_filters(conn, fn conn, filters ->
      answer(
        conn,
        200,
        Results.answers(slug, filters, call_opts(conn)),
        &Json.page(&1, "answers")
      )
    end)
  end

  get "/definitions/:slug/tally" do
    with_filters(conn, fn conn, filters ->
      answer(conn, 200, Results.tally(slug, filters, call_opts(conn)), &Json.tally/1)
    end)
  end

  # These two are **after** `submissions`, `answers` and `tally` on purpose.
  # `Plug.Router` matches in declaration order, so `/definitions/:slug/:version`
  # declared above them would swallow `/definitions/x/tally` with a version of
  # "tally" and answer `422`.
  get "/definitions/:slug/:version" do
    with_version(conn, version, fn conn, version ->
      answer(
        conn,
        200,
        Authoring.fetch_definition(slug, version, call_opts(conn)),
        &Json.definition/1
      )
    end)
  end

  get "/definitions/:slug" do
    answer(
      conn,
      200,
      Authoring.fetch_published_definition(slug, call_opts(conn)),
      &Json.definition/1
    )
  end

  get "/submissions/:id" do
    answer(conn, 200, Results.submission(id, call_opts(conn)), &Json.record/1)
  end

  get "/submissions/:id/evidence" do
    answer(conn, 200, Evidence.export(id, call_opts(conn)), &Json.evidence/1)
  end

  match _ do
    send_json(conn, 404, %{"error" => "no_route"})
  end

  # --- the pieces ---------------------------------------------------------------

  defp options(conn), do: conn.private.eh_surveys

  defp call_opts(conn), do: Options.for_call(options(conn), conn)

  defp answer(conn, status, {:ok, value}, render), do: send_json(conn, status, render.(value))
  defp answer(conn, _status, {:error, error}, _render), do: send_error(conn, error)

  # The body is read and decoded here rather than by `Plug.Parsers`, because a
  # parser raises on a body that is not JSON and this package answers with a
  # status instead. Nothing in this library raises for data, and a request is
  # data.
  defp with_body(conn, continue) do
    case Plug.Conn.read_body(conn, length: @body_limit) do
      {:ok, "", conn} -> empty(conn, continue)
      {:ok, raw, conn} -> decoded(conn, raw, continue)
      {:more, _partial, conn} -> send_json(conn, 413, %{"error" => "body_too_large"})
      {:error, _reason} -> send_json(conn, 400, %{"error" => "malformed_body"})
    end
  end

  # An empty read is not always an empty body. A parser above this router has
  # already consumed it, and a body can be read once — so the request arrives
  # here looking like one that carried nothing, and the answer used to be a
  # `422` listing every required member of a request that carried all of them.
  # That names the wrong cause, and `docs/traps.md` 107 is what it cost.
  #
  # `body_params` is how the difference is visible: unfetched means nobody read
  # the body, and a map means somebody did. So the two are told apart here, and
  # a host that has kept its parsers off this path sees no change.
  #
  # The empty map is a **comparison** rather than a pattern, and that is not a
  # long way round: `%{}` as a pattern matches every map, so tidying the guard
  # into one would send every parsed body back down the "no body" branch and
  # quietly restore the 422 this exists to stop.
  defp empty(conn, continue) do
    case conn.body_params do
      %Plug.Conn.Unfetched{} ->
        continue.(conn, %{})

      params when params == %{} ->
        continue.(conn, %{})

      _parsed ->
        send_json(conn, 400, %{"error" => "body_already_read"})
    end
  end

  defp decoded(conn, raw, continue) do
    case Jason.decode(raw) do
      {:ok, body} when is_map(body) -> continue.(conn, body)
      {:ok, _other} -> send_json(conn, 400, %{"error" => "malformed_body"})
      {:error, _reason} -> send_json(conn, 400, %{"error" => "malformed_body"})
    end
  end

  # A version arrives as a path segment, so it is a string that has to become a
  # positive integer — and `"one"` is a malformed request rather than a
  # definition that is not stored.
  defp with_version(conn, given, continue) do
    case Integer.parse(given) do
      {version, ""} when version > 0 -> continue.(conn, version)
      _not_a_version -> send_validation(conn, version: {"must be a positive integer", []})
    end
  end

  # The query string is read into `EhSurveys.Results`' filters here, and a
  # parameter that will not read is a `422` rather than a page of the wrong
  # rows. `EhSurveys.Web.Query` is the whole vocabulary and says what a query
  # string deliberately cannot carry.
  defp with_filters(conn, continue) do
    conn = Plug.Conn.fetch_query_params(conn)

    case Query.read(conn.query_params) do
      {:ok, filters} -> continue.(conn, filters)
      {:error, errors} -> send_error(conn, {:validation, errors})
    end
  end

  defp with_question(conn, body, continue) do
    with_member(conn, body, :question, continue)
  end

  # The member is named by its atom and the body key is derived from it, and
  # not the other way round. `String.to_existing_atom/1` on a member name would
  # make rendering a "is required" error depend on some other module having
  # created that atom first — and the one place that must not raise is the code
  # answering a malformed request.
  defp with_member(conn, body, member, continue) do
    case Map.get(body, Atom.to_string(member)) do
      value when is_binary(value) and value != "" ->
        continue.(conn, value)

      _absent_or_wrong ->
        send_validation(conn, [{member, {"is required", []}}])
    end
  end

  # An outcome is matched against the library's own list rather than converted,
  # because this package creates no atom from a request body.
  defp with_outcome(conn, body, continue) do
    given = Map.get(body, "outcome")

    case Enum.find(EhSurveys.Outcome.outcomes(), &(Atom.to_string(&1) == given)) do
      nil ->
        send_validation(conn,
          outcome: {"must be one of %{options}", [options: EhSurveys.Outcome.outcomes()]}
        )

      outcome ->
        continue.(conn, outcome)
    end
  end

  defp put_optional(opts, _key, nil), do: opts
  defp put_optional(opts, key, value), do: Keyword.put(opts, key, value)

  defp send_validation(conn, errors) do
    send_error(conn, {:validation, errors})
  end

  @spec send_error(Plug.Conn.t(), Authoring.error()) :: Plug.Conn.t()
  defp send_error(conn, :not_found) do
    send_json(conn, 404, %{"error" => "not_found"})
  end

  defp send_error(conn, {:unauthorized, _refusal}) do
    send_json(conn, 403, %{"error" => "forbidden"})
  end

  defp send_error(conn, {:conflict, reason}) do
    send_json(conn, 409, %{"error" => "conflict", "reason" => Atom.to_string(reason)})
  end

  defp send_error(conn, {:validation, errors}) do
    send_json(conn, 422, %{"error" => "validation", "errors" => Json.errors(errors)})
  end

  defp send_error(conn, {:reprompt, errors}) do
    send_json(conn, 422, %{"error" => "reprompt", "errors" => Json.errors(errors)})
  end

  defp send_json(conn, status, body) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode_to_iodata!(body))
  end
end
