defmodule EhSurveys.Store.Conformance.Fixtures do
  @moduledoc """
  The definition, draft and record `EhSurveys.Store.Conformance` stores.

  One definition, carrying **every built-in field type and one host type**,
  because the round trip a store has to survive is the whole type set rather
  than a text field: an option group, two option groups, a grid, a decimal, a
  date, a time, a type that solicits nothing, and a type this library has never
  heard of. A store that carries a `text` and a `boolean` has proved almost
  nothing.

  The graph is a chain with one guarded branch and two terminals, so the edge
  ordinals on the recorded path distinguish which ending was reached
  (`canon-v1` §6.6.1.1) and the guard's dependency reaches `flow_edge_deps`.

  Two of the questions are grouped into one `EhSurveys.Section` and three into
  another, with the rest in none — so a store has to carry a section, a
  membership and an absent membership, and the round trip proves it carried all
  three. Both sections are runs no guard interrupts, which is what publication
  requires of one.

  These functions **raise** on failure. They build fixtures from the library's
  own constructors, so a failure is a defect in the library or in this module
  and not something a test should be asked to interpret.
  """

  alias EhSurveys.Assurance
  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.FieldType
  alias EhSurveys.Flow
  alias EhSurveys.Ink
  alias EhSurveys.Question
  alias EhSurveys.Store.Conformance.HostLoader
  alias EhSurveys.Store.Conformance.HostType
  alias EhSurveys.Submission
  alias EhSurveys.Timestamp

  @chain ~w(consent terms full_name notes age rating seen_on seen_at agree colour
    symptoms priorities times report clinic sign)

  @doc """
  The host loaders a store needs to read this definition back.

  ## Examples

      iex> EhSurveys.Store.Conformance.Fixtures.loaders()
      [EhSurveys.Store.Conformance.HostLoader]

  """
  @spec loaders() :: [module()]
  def loaders, do: [HostLoader]

  @doc """
  A definition draft using every type.

  ## Options

    * `:slug` — defaults to `"conformance"`.
    * `:version` — defaults to `1`.
    * `:assurance` — defaults to `:sealed`.
    * `:signature_required` — defaults to `:none`.
    * `:kind` — defaults to `:survey`.
    * `:retention` — defaults to `{:statutory, 7}`. `nil` is what an erasure
      check needs: the default declares an obligation that has not lapsed, so
      a record made against it cannot be erased at all.
  """
  @spec definition(keyword()) :: Definition.t()
  def definition(opts \\ []) do
    # One reading of the level, because the questions depend on it: the
    # signature question's gate is chosen from it below.
    assurance = Keyword.get(opts, :assurance, :sealed)

    {:ok, definition} =
      Definition.new(
        slug: Keyword.get(opts, :slug, "conformance"),
        version: Keyword.get(opts, :version, 1),
        kind: Keyword.get(opts, :kind, :survey),
        assurance: assurance,
        signature_required: Keyword.get(opts, :signature_required, :none),
        subject_required: Keyword.get(opts, :subject_required, :either),
        validity: {:days, 30},
        retention: Keyword.get(opts, :retention, {:statutory, 7}),
        questions: questions(assurance),
        entry: hd(@chain),
        edges: edges(),
        sections: sections()
      )

    definition
  end

  @doc "The keys of the questions, in the order the definition declares them."
  @spec keys() :: [String.t()]
  def keys, do: @chain

  @doc """
  The sections the definition declares, in the order their ordinals name them.

  ## Examples

      iex> EhSurveys.Store.Conformance.Fixtures.sections() |> Enum.map(& &1.title)
      ["About you", "The visit"]

  """
  @spec sections() :: [EhSurveys.Section.t()]
  def sections do
    for {title, description} <- [
          {"About you", "Your name and anything you would like to add."},
          {"The visit", nil}
        ] do
      {:ok, section} = EhSurveys.Section.new(%{title: title, description: description})
      section
    end
  end

  @doc """
  Which section each question is in, keyed by question key. A key absent from
  it is a question in no section.

  ## Examples

      iex> EhSurveys.Store.Conformance.Fixtures.membership()["full_name"]
      0

  """
  @spec membership() :: %{optional(String.t()) => non_neg_integer()}
  def membership do
    %{"full_name" => 0, "notes" => 0, "rating" => 1, "seen_on" => 1, "seen_at" => 1}
  end

  @doc """
  A draft against a published definition, holding one answer of every
  answerable type.

  ## Options

    * `:id` — the draft's identifier. Defaults to `"draft-1"`.
    * `:answers` — a map merged over the default answers, so a test can change
      one without restating fourteen.
    * `:grant` — an `EhSurveys.Grant` to open the draft with. It supplies the
      subject, the operator and the scope, so the three defaults below are
      dropped when it is given: attribution is supplied once.
    * `:expires_at`, `:started_at`, `:subject_ref`, `:operator_ref`,
      `:device_ref`, `:scope` — passed through.
  """
  @spec draft(Definition.t(), keyword()) :: Draft.t()
  def draft(%Definition{} = definition, opts \\ []) do
    started_at = Keyword.get(opts, :started_at, ~U[2026-09-07 08:00:00.000000Z])

    attribution =
      case Keyword.get(opts, :grant) do
        nil ->
          %{
            subject_ref: Keyword.get(opts, :subject_ref, "subject-1"),
            operator_ref: Keyword.get(opts, :operator_ref, "operator-1"),
            scope: Keyword.get(opts, :scope, %{"tenant" => "acme", "site" => 3})
          }

        grant ->
          %{grant: grant}
      end

    {:ok, draft} =
      Draft.new(
        Map.merge(attribution, %{
          id: Keyword.get(opts, :id, "draft-1"),
          definition: definition,
          questions: definition.questions,
          started_at: started_at,
          expires_at: Keyword.get(opts, :expires_at, DateTime.add(started_at, 7200, :second)),
          device_ref: Keyword.get(opts, :device_ref, "device-1")
        })
      )

    answers = Map.merge(answers(), Keyword.get(opts, :answers, %{}))

    draft =
      Enum.reduce(answers, draft, fn {key, raw}, draft ->
        {:ok, draft} = Draft.put_answer(draft, key, raw, now: started_at)
        draft
      end)

    {:ok, draft} = Draft.put_outcome(draft, "terms", :presented, now: started_at)
    draft
  end

  @doc """
  A completed record from a draft, traversed through the definition's own
  compiled graph.

  The signature's outcome is supplied to the traversal rather than held in the
  draft: a `signature` solicits no answer (`canon-v1` §6.4.2), so its geometry
  is in `ink` and the draft has nothing to put in `answers` for it.

  ## Options

    * `:id` — the record's identifier. Defaults to `"record-1"`.
    * `:draft` — an existing draft to complete. Defaults to `draft/2`.
    * `:grant` — the grant the fill was authorised with. It supplies
      `identity_method`, so the default below is dropped when it is given, and
      it opens the default draft too — attribution is supplied once, so a
      record completed with a grant that did not open its draft is refused.
    * `:ink` — the §6.7 geometry map. Defaults to one stroke.
    * everything `EhSurveys.Submission.complete/2` takes.
  """
  @spec record(Definition.t(), keyword()) :: Submission.t()
  def record(%Definition{} = definition, opts \\ []) do
    # A default draft is opened with the same grant, because attribution is
    # supplied once: a record completed with a grant that did not open its
    # draft is exactly what `complete/2` refuses.
    draft =
      Keyword.get_lazy(opts, :draft, fn ->
        draft(definition, Keyword.take(opts, [:grant]))
      end)

    {:ok, traversal} = traverse(definition, draft)

    identity =
      if Keyword.has_key?(opts, :grant),
        do: [],
        else: [identity_method: "operator_witnessed"]

    {:ok, record} =
      Submission.complete(
        draft,
        Keyword.merge(
          [
            id: Keyword.get(opts, :id, "record-1"),
            definition: definition,
            path: traversal.path,
            channel: "kiosk",
            signer_role: "subject",
            ink: Keyword.get(opts, :ink, %{"sign" => ink()}),
            submitted_at: ~U[2026-09-07 08:30:00.123456Z],
            received_at: ~U[2026-09-07 08:30:01.000000Z],
            flow_version: "flow-v1"
          ] ++ identity,
          Keyword.drop(opts, [:draft, :ink])
        )
      )

    record
  end

  @doc """
  A timestamp over a record, for a store to append beside it.

  The token and the certificates are **not real DER**, and that is deliberate
  rather than lazy: a store must not parse a token. Whether these bytes are a
  CMS `SignedData` over this digest is `EhSurveys.Tsa.verify/3`'s question, in
  the optional package, and a store that answered it would be a second verifier
  nobody could keep in step with the first. What a store checks is that the
  timestamp names the record it is being filed against — so the digest here is
  the record's own, and a test that wants the other case passes a different
  one.

  ## Options

    * `:digest` — the tagged digest the token binds to. Defaults to the
      record's.
    * `:token`, `:anchors`, `:certificates` — the archived material.
    * `:gen_time`, `:stamped_at` — the two moments. `gen_time` is what an
      authority asserted; `stamped_at` is when this library obtained the token,
      and it is what `EhSurveys.Store.list_timestamps/2` orders by.
  """
  @spec timestamp(Submission.t(), keyword()) :: Timestamp.t()
  # The record is not matched as `%Submission{}` in the head: `t/0` is opaque,
  # and matching the struct here would make every `EhSurveys.Submission`
  # accessor below a call through the opacity rather than across it —
  # `EhSurveys.Erasure.Tombstone.of/3` takes one the same way.
  def timestamp(record, opts \\ []) do
    {:ok, timestamp} =
      Timestamp.new(
        submission_id: Submission.id(record),
        digest: Keyword.get_lazy(opts, :digest, fn -> Submission.digest(record) end),
        token: Keyword.get(opts, :token, "not-a-token-1"),
        anchors: Keyword.get(opts, :anchors, ["not-an-anchor"]),
        certificates: Keyword.get(opts, :certificates, ["not-a-certificate"]),
        gen_time: Keyword.get(opts, :gen_time, ~U[2026-09-07 08:31:00.000000Z]),
        stamped_at: Keyword.get(opts, :stamped_at, ~U[2026-09-07 08:31:02.000000Z])
      )

    timestamp
  end

  @doc """
  The traversal a draft produces against a definition's compiled graph.

  Public because a test correcting a record needs the same path twice, and
  because a store's own suite may want to see the terminal that was reached.
  """
  @spec traverse(Definition.t(), Draft.t()) ::
          {:ok, Flow.Traversal.t()} | {:error, [Definition.error()]}
  def traverse(%Definition{} = definition, %Draft{} = draft) do
    analysis = Flow.Analysis.run(definition)
    Flow.traverse(analysis.graph, draft.answers, Map.put(draft.outcomes, "sign", :answered))
  end

  @doc """
  The §6.7 geometry the record fixture signs with.

  ## Examples

      iex> EhSurveys.Store.Conformance.Fixtures.ink()["w"]
      400

  """
  @spec ink() :: map()
  def ink do
    {:ok, ink} =
      Ink.new(%{strokes: [[[0.0, 0.0], [0.5, 0.25], [1.0, 1.0]]], w: 400, h: 200})

    Ink.to_payload(ink)
  end

  @doc """
  The default answers, keyed by question key.

  A decimal, a date, a time, an unsorted `select_many`, an ordered `ranking`
  and a grid are all here on purpose: each is a way a store can quietly change
  a value on the way through.
  """
  @spec answers() :: %{optional(String.t()) => term()}
  def answers do
    %{
      "consent" => true,
      "full_name" => "Ada Lovelace",
      "notes" => "a note long enough to pass the minimum",
      "age" => 37.5,
      "rating" => 4,
      "seen_on" => "2026-09-07",
      "seen_at" => "09:05",
      "agree" => false,
      "colour" => "red",
      "symptoms" => ["fever", "cough"],
      "priorities" => ["speed", "cost"],
      "times" => %{"morning" => ["yes"], "evening" => []},
      "report" => "store://report/1.pdf",
      "clinic" => "north"
    }
  end

  # --- the content -----------------------------------------------------------

  # The signature question is `:blocking` exactly when the level requires it:
  # `:signed` and above promise a captured signature, and only a blocking node
  # is one a route cannot pass unanswered. At the fixture's default `:sealed`
  # it stays `:optional`, so every record this suite stores keeps the bytes it
  # had — a gate is a payload member (`canon-v1` §6.5).
  defp questions(assurance) do
    [
      question("consent", "Do you consent?", :blocking, %FieldType.Consent{},
        hint: "You may withdraw at any time."
      ),
      question("terms", "Please read the terms.", :optional, %FieldType.Statement{}),
      question(
        "full_name",
        "Your name",
        :optional,
        type!(FieldType.Text, %{
          "min_length" => 2,
          "max_length" => 80,
          "pattern" => "(?i)[a-z ]+"
        })
      ),
      question(
        "notes",
        "Anything else?",
        :optional,
        type!(FieldType.LongText, %{
          "min_length" => 10
        })
      ),
      question(
        "age",
        "Your age",
        :optional,
        type!(FieldType.Number, %{
          "min" => 0,
          "max" => 120
        })
      ),
      question(
        "rating",
        "How was it?",
        :optional,
        type!(FieldType.Scale, %{
          "min" => 1,
          "max" => 5,
          "min_label" => "Poor",
          "max_label" => "Excellent"
        })
      ),
      question(
        "seen_on",
        "Date seen",
        :optional,
        type!(FieldType.Date, %{
          "min" => "2020-01-01",
          "max" => "2030-12-31"
        })
      ),
      question("seen_at", "Time seen", :optional, %FieldType.Time{}),
      question("agree", "Do you agree?", :optional, %FieldType.Boolean{}),
      question(
        "colour",
        "Favourite colour",
        :optional,
        type!(FieldType.SelectOne, %{
          "options" => [option("red", "Red"), option("blue", "Blue")]
        })
      ),
      question(
        "symptoms",
        "Any of these?",
        :optional,
        type!(FieldType.SelectMany, %{
          "options" => [option("cough", "Cough"), option("fever", "Fever"), option("ache", "Ache")],
          "min_selected" => 0,
          "max_selected" => 2
        })
      ),
      question(
        "priorities",
        "Rank two",
        :optional,
        type!(FieldType.Ranking, %{
          "options" => [option("cost", "Cost"), option("speed", "Speed"), option("care", "Care")],
          "top_n" => 2
        })
      ),
      question(
        "times",
        "When are you free?",
        :optional,
        type!(FieldType.Grid, %{
          "rows" => [option("morning", "Morning"), option("evening", "Evening")],
          "columns" => [option("yes", "Yes"), option("no", "No")],
          "mode" => "select_many"
        })
      ),
      question("report", "Attach a report", :optional, %FieldType.Attachment{}),
      question(
        "clinic",
        "Which site?",
        :optional,
        type!(HostType, %{
          "options" => [option("north", "North"), option("south", "South")],
          "allow_other" => false
        })
      ),
      question("sign", "Sign here", signature_gate(assurance), %FieldType.Signature{})
    ]
  end

  defp signature_gate(assurance) do
    if Assurance.level?(assurance) and Assurance.satisfies?(assurance, :signed) do
      :blocking
    else
      :optional
    end
  end

  defp question(key, label, gate, type, opts \\ []) do
    {:ok, question} =
      Question.new(%{
        key: key,
        label: label,
        hint: Keyword.get(opts, :hint),
        gate: gate,
        type: type,
        section: Map.get(membership(), key)
      })

    question
  end

  defp type!(module, config) do
    {:ok, type} = module.from_config(config)
    type
  end

  defp option(value, label), do: %{"value" => value, "label" => label}

  # A chain, with one guarded branch out of the entry so that a declined
  # consent reaches a different terminal from a completed fill — which is what
  # makes the edge ordinal on the path load-bearing (§6.6.1.1).
  defp edges do
    [first, second | _tail] = @chain
    rest = tl(@chain)

    chained =
      rest
      |> Enum.chunk_every(2, 1, [])
      |> Map.new(fn
        [key, next] -> {key, [%{target: {:node, next}}]}
        [key] -> {key, [%{target: {:terminal, "done"}}]}
      end)

    Map.put(chained, first, [
      %{guard: ["eq", "consent", false], target: {:terminal, "declined"}},
      %{target: {:node, second}}
    ])
  end
end
