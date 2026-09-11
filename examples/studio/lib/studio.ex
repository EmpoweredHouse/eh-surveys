defmodule Studio do
  @moduledoc """
  Build a definition, fill it in, and check the record.

  `docs/adr/0035` accepted this example to **execute claims this repository
  makes and nothing runs**, rather than to display the type set. Three were
  named there and the run below is them, in order:

  1. **`EhSurveys.Authoring.Params`' round trip.** Its moduledoc says a
     definition posted and then read back carries the same members, so a
     builder edits what it was given. Nothing executed it. Steps 2 and 3 do.
  2. **Every field type, filled and sealed.** Six of the fifteen were drawn by
     no example. `attachment` is the one whose absence let
     `EhSurveys.AttachmentStore` be cited by two documents while existing
     nowhere, which is the finding that justified this directory.
  3. **A host posting a TSQ.** ADR 0030 put the RFC 3161 seam at transport and
     nothing here crossed it against a real authority.

  ## What the run walks through

  1. **A refusal at publication.** `:signed` promises a captured signature,
     so a definition at that level with no blocking `signature` question is
     refused — while it is still a draft somebody can fix, rather than at the
     counter. A **draft** may hold it, which is the part worth seeing: an
     author is allowed to be half way through.
  2. **The definition, posted over HTTP**, because the claim is about a decoded
     body and a builder holding structs would prove nothing.
  3. **Read back and compared**, questions and sections both.
  4. **Published, with a warning that does not block** — a terminal is
     reachable with `notes` unanswered, which is what `:required` without
     `:blocking` means and is deliberate.
  5. **Filled**, all fifteen types, through `EhSurveys.Fill` exactly as
     `StudioWeb.FillLive` does.
  6. **Sealed and verified**, and then **mutated and verified again**, because
     `:ok` from a verifier that checks nothing looks identical.
  7. **The signature redrawn** at two sizes, neither of them the one it was
     captured at.
  8. **Two refusals**: the author cannot read the record back, and the
     respondent cannot author.
  9. **A timestamp**, or the refusal that stands in for one when no authority
     is configured. Never a skip.
  """

  alias EhSurveys.Ink
  alias EhSurveys.Submission

  @subject "subject_from_the_host"

  @doc "Runs the example against the running application, and returns its checks."
  @spec run() :: [String.t()]
  def run do
    :ok = Studio.Schema.install()

    []
    |> refuse_unsigned()
    |> author()
    |> publish()
    |> fill()
    |> read_back()
    |> refusals()
    |> timestamp()
  end

  # ── 1 ──────────────────────────────────────────────────────────────────────
  defp refuse_unsigned(checks) do
    say("\n1. A :signed definition with no blocking signature is refused at publication.")

    body =
      Studio.Catalogue.create()
      |> Map.put("slug", "unsigned_attempt")
      |> Map.update!("questions", fn questions ->
        Enum.reject(questions, &(&1["type"] == "signature"))
      end)
      |> Map.update!("edges", fn edges ->
        edges
        |> Map.delete("signature")
        |> Map.put("consent", [%{"target" => %{"terminal" => "recorded"}}])
      end)

    {created, _draft} = Studio.Client.post("/definitions", body)
    {refused, refusal} = Studio.Client.post("/definitions/unsigned_attempt/1/publish", %{})

    say("  create: #{created}, publish: #{refused}")
    say("  #{inspect(refusal["errors"] || refusal)}")

    checks
    |> check("a draft may be saved at :signed with no signature question", created, 201)
    |> check("but publishing it is refused", refused, 422)
    |> check(
      "and the refusal names the signature rather than failing generically",
      inspect(refusal["errors"]) =~ "signature",
      true
    )
  end

  # ── 2 and 3 ────────────────────────────────────────────────────────────────
  defp author(checks) do
    say("\n2. The definition, posted over HTTP, and read back.")

    body = Studio.Catalogue.create()
    {201, created} = Studio.Client.post("/definitions", body)
    {200, fetched} = Studio.Client.get("/definitions/#{Studio.Catalogue.slug()}/1")

    say("  posted #{length(body["questions"])} questions, #{length(body["sections"])} sections")

    checks
    |> check(
      "a definition posted and read back over HTTP carries the same questions",
      fetched["questions"],
      created["questions"]
    )
    |> check(
      "and the same sections, which is the pair Authoring.Params names",
      fetched["sections"],
      created["sections"]
    )
    |> check(
      "every one of the fifteen field types survived the round trip",
      fetched["questions"] |> Enum.map(& &1["type"]) |> Enum.uniq() |> length(),
      15
    )
  end

  # ── 4 ──────────────────────────────────────────────────────────────────────
  defp publish(checks) do
    say("\n3. Published, with a warning that does not block.")

    {200, published} =
      Studio.Client.post("/definitions/#{Studio.Catalogue.slug()}/1/publish", %{})

    warnings = published["warnings"] || []

    say("  #{inspect(Map.keys(published))}, #{length(warnings)} warning(s)")
    Enum.each(warnings, &say("    #{inspect(&1)}"))

    check(
      checks,
      "a :required question that is not :blocking publishes with a warning",
      warnings != [],
      true
    )
  end

  # ── 5 and 6 ────────────────────────────────────────────────────────────────
  defp fill(checks) do
    say("\n4. Filled, all fifteen types, the way the LiveView fills it.")

    id = Studio.Ids.mint()
    opts = respondent_opts(id)

    {:ok, _descriptor} =
      EhSurveys.Fill.open(Studio.Catalogue.slug(), Keyword.merge(opts, id: id, ttl: {:hours, 1}))

    {:ok, reference} = Studio.Attachments.put("a referral letter", "referral.txt")

    :ok = EhSurveys.Fill.outcome(id, "leaflet", :presented, opts) |> ok()

    # In the order the graph asks them. A list built by `Keyword.put/3` would
    # be in the opposite order and the first answer would be refused with
    # "has not been presented", which is the flow telling the truth.
    reference
    |> answers()
    |> Enum.each(fn {key, value} ->
      :ok = EhSurveys.Fill.answer(id, Atom.to_string(key), value, opts) |> ok()
    end)

    # `M41`: going back is a **read**. The page a respondent has already
    # answered comes back with what the draft holds, and the fill is left
    # exactly where it was — which is asserted after rather than assumed,
    # because the whole decision in `docs/adr/0038` is that nothing moves.
    {:ok, standing} = EhSurveys.Fill.descriptor(id, opts)
    {:ok, back} = EhSurveys.Fill.page_at(id, "name", opts)
    {:ok, still_standing} = EhSurveys.Fill.descriptor(id, opts)

    say("  looked back at: #{Enum.map_join(back.questions, ", ", & &1.key)}")

    checks =
      checks
      |> check(
        "a page already answered draws again, carrying what was answered",
        Enum.find_value(back.questions, &if(&1.key == "name", do: &1.value)),
        "Alex"
      )
      |> check(
        "and looking at it moved the fill nowhere",
        still_standing.path == standing.path and
          still_standing.progress == standing.progress,
        true
      )
      |> check(
        "a key the fill has no step for is refused rather than guessed at",
        match?({:error, {:validation, _}}, EhSurveys.Fill.page_at(id, "leaflet2", opts)),
        true
      )

    {:ok, ink} = Studio.Pad.capture(strokes())
    {:ok, _descriptor} = EhSurveys.Fill.sign(id, "signature", ink, opts)

    # The record's identifier is its own and is not the draft's: the draft is
    # deleted at completion, and a record identified by a deleted thing would
    # be a record nobody can find. The library mints neither.
    record_id = Studio.Ids.mint()

    {:ok, record} =
      EhSurveys.Fill.complete(
        id,
        opts |> Keyword.put(:id, record_id) |> Keyword.put(:signer_role, "subject")
      )

    say("  sealed: #{Submission.digest(record)}")

    Process.put(:studio_record_id, record_id)
    Process.put(:studio_reference, reference)

    check(checks, "a fill answering all fifteen types seals", Submission.verify(record), :ok)
  end

  # ── 6, 7 ───────────────────────────────────────────────────────────────────
  defp read_back(checks) do
    say("\n5. Read back by a third party, verified, then mutated and verified again.")

    id = Process.get(:studio_record_id)
    reference = Process.get(:studio_reference)

    {:ok, record} =
      EhSurveys.Results.submission(id, Studio.Options.store(Studio.Access.verifier()))

    # The mutation has to touch `signed_payload`, and finding that out is
    # itself worth the line: `verify/1` compares the **stored bytes** with the
    # stored digest, so changing `channel` on the struct in memory changes
    # nothing it looks at and still answers `:ok`. The record is the bytes.
    mutated = %{record | signed_payload: String.replace(record.signed_payload, "Alex", "Alwx")}

    # `Submission.ink/1` is keyed by question key, because a definition may ask
    # for more than one signature.
    {:ok, geometry} = Ink.from_payload(Submission.ink(record)["signature"], Studio.Pad.method())
    small = Ink.to_svg_path(geometry, 120, 40)
    large = Ink.to_svg_path(geometry, 960, 320)

    say("  verified: #{inspect(Submission.verify(record))}")
    say("  one byte of the stored payload changed: #{inspect(Submission.verify(mutated))}")
    say("  redrawn at 120x40:  #{String.slice(small, 0, 40)}...")
    say("  redrawn at 960x320: #{String.slice(large, 0, 40)}...")

    answered = Submission.answers(record)

    checks
    |> check("the stored bytes still hash to the stored digest", Submission.verify(record), :ok)
    |> check(
      "and a record whose stored bytes were altered by one letter does not",
      match?({:error, _reason}, Submission.verify(mutated)),
      true
    )
    |> check("the signature redraws at a size nobody captured it at", small != large, true)
    |> check(
      "the attachment answer is the host's reference and not the file",
      answered["referral"],
      reference
    )
    |> check(
      "and the record carries no file bytes at all",
      Submission.bytes(record) =~ "a referral letter",
      false
    )
  end

  # ── 8 ──────────────────────────────────────────────────────────────────────
  defp refusals(checks) do
    say("\n6. Two refusals, and both are the point rather than the leftovers.")

    id = Process.get(:studio_record_id)

    author_reading =
      EhSurveys.Results.submission(id, Studio.Options.store(Studio.Access.author()))

    {authored, _body} =
      Studio.Client.post("/definitions", Map.put(Studio.Catalogue.create(), "slug", "sneaky"))

    # The respondent's half goes through the same function the router reaches,
    # with the context a fill screen holds — because `Studio.Access` is the one
    # file that knows either shape, and a check that only asked the author
    # would be checking the pipeline rather than the rule.
    respondent_authoring =
      Studio.Access.authorize({:create_definition, "sneaky"}, Studio.Access.respondent(@subject))

    respondent_filling =
      Studio.Access.authorize(
        {:open_draft, Studio.Catalogue.slug()},
        Studio.Access.respondent(@subject)
      )

    say("  author reading a record:      #{inspect(author_reading)}")
    say("  respondent authoring:         #{inspect(respondent_authoring)}")

    checks
    |> check(
      "the author who wrote the definition cannot read a record back",
      match?({:error, _reason}, author_reading),
      true
    )
    |> check(
      "a respondent may not author",
      respondent_authoring,
      {:error, :not_permitted_in_this_studio}
    )
    |> check(
      "and the same context may still open a fill, so that is a refusal and not a broken context",
      match?({:ok, _grant}, respondent_filling),
      true
    )
    |> check(
      "the authoring route works for the author, which is what makes the first two refusals",
      authored,
      201
    )
  end

  # ── 9 ──────────────────────────────────────────────────────────────────────
  defp timestamp(checks) do
    say("\n7. A timestamp, or the refusal that stands in for one.")

    case Studio.Timestamps.configured?() do
      false ->
        refusal = Studio.Timestamps.refusal()
        say("  no authority configured: #{inspect(refusal)}")

        checks
        |> check(
          "with no timestamp client, publishing a :timestamped definition is refused",
          match?({:error, _reason}, refusal),
          true
        )
        |> check(
          "and the refusal names the timestamp client rather than anything else",
          inspect(refusal) =~ "timestamp",
          true
        )

      true ->
        id = Process.get(:studio_record_id)
        {:ok, verdict, wall} = Studio.Timestamps.stamp_and_verify(id)
        say("  token verifies at genTime: #{inspect(verdict)}")
        say("  and fails under a wall clock: #{inspect(wall)}")

        checks
        |> check(
          "a token this host fetched verifies at its own genTime",
          match?({:ok, _v}, verdict),
          true
        )
        |> check("and the same token fails under a wall clock", match?({:error, _r}, wall), true)
    end
  end

  # ── the values, one per type ───────────────────────────────────────────────
  defp answers(reference) do
    [
      name: "Alex",
      notes: "Nothing in particular.",
      waited: "35",
      seen_on: "2026-09-07",
      seen_at: "09:05",
      first_visit: "true",
      department: "imaging",
      symptoms: ["fever", "ache"],
      pain: "7",
      doses: %{"morning" => "yes", "evening" => "no"},
      priorities: ["speed", "warmth"],
      referral: reference,
      consent: "true"
    ]
  end

  # A pen at sixty hertz gives far more points than the shape needs;
  # `Studio.Pad` reduces once, on the way in.
  defp strokes do
    points = for step <- 0..40, do: [step / 40, 0.5 + :math.sin(step / 4) / 6]
    %{"strokes" => [points], "w" => 600, "h" => 200, "question" => "signature"}
  end

  defp respondent_opts(_id) do
    Studio.Options.for(Studio.Access.respondent(@subject))
  end

  defp ok({:ok, _descriptor}), do: :ok
  defp ok(other), do: raise("a move the screen makes was refused: #{inspect(other)}")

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
