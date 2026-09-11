defmodule Headless do
  @moduledoc """
  A host with no frontend at all: the whole form is the JSON API.

  Every step below is an HTTP request to a port this example is listening on,
  answered by `EhSurveys.Web.Router` mounted inside `Headless.Endpoint`, backed
  by `EhSurveys.Postgres.Store` against a real database. Nothing is faked and
  no `Plug.Conn` is built by hand — a test that builds one proves the router,
  and this proves that the router is *mounted*.

  ## What the run walks through

  1. **Authoring over HTTP.** Create a definition, publish it, and see the
     checksum the publication froze.
  2. **A fill, by a respondent who may fill and may not read.** Open, answer,
     answer again, complete.
  3. **The guard, over the wire.** Saying "no, I was not seen" routes past the
     waiting-time question, and the descriptor says so.
  4. **The four reads, by a clerk.** Records, answers, a tally and one whole
     record.
  5. **The scope, which is the grant's.** A clerk from the other branch asks
     for the same record by id and is told `404`, not `403`.
  6. **An unknown filter is `422`.** A misspelt parameter that was ignored
     would widen a read silently.
  7. **The evidence export**, which is the widest yes in the vocabulary and is
     a separate action from a read.

  ## What is the host's here, and is therefore visible

  The Repo and its pool (`Headless.Repo`), the HTTP acceptor
  (`Headless.Application`), the mount (`Headless.Endpoint`), the identifiers
  (`Headless.Ids`) and the entire notion of who is calling
  (`Headless.Access`). The library starts none of them and inspects none of
  them.

  ## What it does not do

  No timestamp authority. `:timestamped` needs one, and an example that reached
  for it would put either a network call or a frozen token corpus into a
  directory that is allowed to be deleted. Its runnable proof lives where the
  cryptography does: `packages/eh_surveys_tsa`'s suite, and the spike in
  `spikes/m29-rfc-3161`. A host wiring one sets `:timestamp_client` in
  `config/config.exs` beside `:access`, and `EhSurveys.Definition.publish/2`
  refuses a `:timestamped` definition until it has.
  """

  alias Headless.Client
  alias Headless.Form

  @doc """
  Runs the example against the running endpoint, and returns the checks it made.
  """
  @spec run() :: [String.t()]
  def run do
    Headless.Schema.install()

    say(
      "Installed schema #{Headless.Schema.prefix()} and listening on #{Headless.Application.base_url()}."
    )

    {checks, version} = author([])
    {checks, record_id} = fill(checks, version)
    checks = read_back(checks, record_id)
    export(checks, record_id)
  end

  # ── 1. authoring ───────────────────────────────────────────────────────────
  defp author(checks) do
    {created, definition} = Client.post("/definitions", "author", Form.create())
    version = definition["version"]

    {published, body} =
      Client.post("/definitions/#{Form.slug()}/#{version}/publish", "author", %{})

    say("")
    say("1. Authored over HTTP: #{Form.slug()} v#{version}, #{body["definition"]["checksum"]}")

    checks =
      checks
      |> check(
        "a definition is created over the API",
        {created, definition["status"]},
        {201, "draft"}
      )
      |> check(
        "and published over it, which freezes it",
        {published, body["definition"]["status"]},
        {200, "published"}
      )
      |> check(
        "publication returns the checksum a record will be pinned to",
        is_binary(body["definition"]["checksum"]),
        true
      )

    # An author is not a respondent and not a clerk. The same request without a
    # token is refused, which is the fail-closed default doing its job rather
    # than a special case.
    {anonymous, _body} = Client.post("/definitions", nil, Form.create())
    checks = check(checks, "the same request with no token at all is 403", anonymous, 403)

    # A classification is the host's own atom and is never created from a
    # request body: an unbounded atom table is a way to bring a node down. So a
    # kind this node has never mentioned is a 422 naming it, and `Headless.Form`
    # carries the one line that makes `"survey"` work.
    {unknown, body} =
      Client.post("/definitions", "author", %{Form.create() | "kind" => "questionnaire"})

    checks =
      check(
        checks,
        "a classification this node has never heard of is refused, not invented",
        {unknown, Enum.map(body["errors"], & &1["field"])},
        {422, ["kind"]}
      )

    {checks, version}
  end

  # ── 2 and 3. the fill ──────────────────────────────────────────────────────
  defp fill(checks, _version) do
    say("")
    say("2. A respondent fills it in.")

    {opened, descriptor} =
      Client.post("/definitions/#{Form.slug()}/fills", "respondent", %{"device_ref" => "desk_1"})

    draft_id = descriptor["draft_id"]
    say("  draft #{String.slice(draft_id, 0, 8)}... asking #{asking(descriptor)}")

    checks =
      checks
      |> check("opening a fill answers 201 with a descriptor", opened, 201)
      |> check("and the descriptor says what to ask", asking(descriptor), "seen_today")
      |> check(
        "the draft id is the host's and is not guessable",
        String.length(draft_id) >= 20,
        true
      )

    {_status, descriptor} = answer(draft_id, "seen_today", true)
    checks = check(checks, "saying yes asks how long they waited", asking(descriptor), "waited")

    {_status, _descriptor} = answer(draft_id, "waited", 35)
    {_status, descriptor} = answer(draft_id, "notes", "The chairs by the window are broken.")

    checks =
      check(
        checks,
        "answering the last question reaches a terminal",
        descriptor["status"],
        "complete"
      )

    {completed, body} = Client.post("/fills/#{draft_id}/complete", "respondent", %{})
    record_id = body["id"]
    say("  completed as record #{String.slice(record_id, 0, 8)}...")

    checks =
      checks
      |> check("completing answers 201 with the record's identity", completed, 201)
      |> check(
        "and the record is sealed, so it carries a digest",
        is_binary(body["digest"]),
        true
      )

    # The same respondent may not read what anybody filled in — including
    # themselves. Public filling in is a product decision a host makes all the
    # time; public reading of everybody's answers is a different one.
    {refused, _body} = Client.get("/submissions/#{record_id}", "respondent")
    checks = check(checks, "a respondent may fill and may not read", refused, 403)

    say("")
    say("3. A second respondent, who was not seen.")
    {_status, second} = Client.post("/definitions/#{Form.slug()}/fills", "respondent", %{})
    {_status, descriptor} = answer(second["draft_id"], "seen_today", false)

    checks =
      check(
        checks,
        "saying no routes past the waiting-time question entirely",
        asking(descriptor),
        "rebook"
      )

    {_status, _descriptor} = answer(second["draft_id"], "rebook", true)
    {_status, _descriptor} = outcome(second["draft_id"], "notes", "skipped")
    {_status, _body} = Client.post("/fills/#{second["draft_id"]}/complete", "respondent", %{})

    {checks, record_id}
  end

  # ── 4, 5 and 6. the reads ──────────────────────────────────────────────────
  defp read_back(checks, record_id) do
    say("")
    say("4. A clerk reads the branch back.")

    {_status, page} = Client.get("/definitions/#{Form.slug()}/submissions", "clerk_north")

    {_status, answers} =
      Client.get("/definitions/#{Form.slug()}/answers?keys=waited", "clerk_north")

    {_status, tally} = Client.get("/definitions/#{Form.slug()}/tally", "clerk_north")
    {whole, record} = Client.get("/submissions/#{record_id}", "clerk_north")

    say("  #{length(page["submissions"])} records")
    say("  #{length(answers["answers"])} answers to 'waited', of #{tally["submissions"]} fills")

    say(
      "  'waited' was #{counted(tally, "waited", "answered")} answered, " <>
        "#{counted(tally, "waited", "unpresented")} never asked"
    )

    checks =
      checks
      |> check("the record page carries both fills", length(page["submissions"]), 2)
      |> check(
        "an answer page selects columns and not respondents",
        answers["answers"] |> Enum.map(& &1["question"]) |> Enum.uniq(),
        ["waited"]
      )
      # A tally counts **outcomes**, and `unpresented` is the count that makes
      # it honest: the second respondent was never asked how long they waited,
      # which is a different fact from waiting zero minutes and from declining
      # to say.
      |> check(
        "the tally tells never-asked apart from answered",
        {counted(tally, "waited", "answered"), counted(tally, "waited", "unpresented")},
        {1, 1}
      )
      |> check(
        "and a skipped optional question apart from both",
        counted(tally, "notes", "skipped"),
        1
      )
      |> check(
        "one whole record carries the text that respondent saw, in traversal order",
        {whole, labels(record)},
        {200,
         [
           "Were you seen today?",
           "How long did you wait, in minutes?",
           "Anything we should know?"
         ]}
      )

    say("")
    say("5. A clerk from the other branch asks for the same record.")
    {other, body} = Client.get("/submissions/#{record_id}", "clerk_south")
    say("  #{other} #{inspect(body["error"])}")

    checks =
      check(
        checks,
        "a record outside the grant's scope is 404, because 403 would disclose it exists",
        {other, body["error"]},
        {404, "not_found"}
      )

    say("")
    say("6. A misspelt filter.")

    {unknown, body} =
      Client.get("/definitions/#{Form.slug()}/submissions?limitt=5", "clerk_north")

    say("  #{unknown} #{inspect(body["error"])}")

    check(
      checks,
      "an unknown query parameter is 422, because one silently ignored widens a read",
      {unknown, body["error"]},
      {422, "validation"}
    )
  end

  # ── 7. the export ──────────────────────────────────────────────────────────
  defp export(checks, record_id) do
    say("")
    say("7. The evidence export.")

    {status, bundle} = Client.get("/submissions/#{record_id}/evidence", "clerk_north")
    bytes = Base.decode64!(bundle["bytes"])
    say("  #{byte_size(bytes)} canonical bytes, #{bundle["digest"]}")

    checks
    |> check("the export answers with the bytes, the digest and the projection", status, 200)
    |> check(
      "the bytes are what the digest is over, checked here rather than trusted",
      "sha256:" <> Base.encode16(:crypto.hash(:sha256, bytes), case: :lower),
      bundle["digest"]
    )
    |> check(
      "the seal was checked on the way out, and says so",
      bundle["seal"],
      "ok"
    )
    |> check(
      "the projection is data: no markup, no classes, no framework",
      bundle["payload"]["steps"] |> Enum.map(& &1["label"]) |> List.first(),
      "Were you seen today?"
    )
    # Export is its own action and not a second read. A host granting `:read`
    # has not granted this, which is why both shipped adapters refuse it and
    # why `Headless.Access` names it separately.
    |> check(
      "a respondent who may complete a fill may not export its evidence",
      Client.get("/submissions/#{record_id}/evidence", "respondent") |> elem(0),
      403
    )
  end

  # ── plumbing ───────────────────────────────────────────────────────────────

  defp answer(draft_id, question, value) do
    say("  #{question} -> #{inspect(value)}")

    {status, descriptor} =
      Client.post("/fills/#{draft_id}/answers", "respondent", %{
        "question" => question,
        "value" => value
      })

    {status, descriptor}
  end

  defp outcome(draft_id, question, outcome) do
    say("  #{question} -> #{outcome}")

    Client.post("/fills/#{draft_id}/outcomes", "respondent", %{
      "question" => question,
      "outcome" => outcome
    })
  end

  defp asking(%{"questions" => questions, "path" => path}) do
    recorded = MapSet.new(path, & &1["question"])

    questions
    |> Enum.reject(&MapSet.member?(recorded, &1["key"]))
    |> Enum.map(& &1["key"])
    |> List.first()
  end

  # The path is the order, and `questions` is the text pinned to this record.
  # Neither comes from the definition table, which is the whole of what
  # `canon-v1` §6.5.1 bought.
  defp labels(record) do
    Enum.map(record["path"], &record["questions"][&1["question"]]["label"])
  end

  defp counted(tally, question, outcome) do
    tally["questions"]
    |> Enum.find(%{}, &(&1["key"] == question))
    |> Map.get(outcome)
  end

  defp check(checks, label, actual, expected) do
    if actual == expected do
      [label | checks]
    else
      raise """
      check failed: #{label}
        expected: #{inspect(expected)}
        actual:   #{inspect(actual)}
      """
    end
  end

  defp say(line), do: IO.puts(line)
end
