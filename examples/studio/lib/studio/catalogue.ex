defmodule Studio.Catalogue do
  @moduledoc """
  One definition carrying all fifteen field types, as the JSON a builder posts.

  It is a catalogue in shape and is not one in purpose. `docs/adr/0035` accepted
  this example to **execute claims the repository makes and nothing runs**, and
  covering the type set is how three of those get executed rather than a target
  of its own: six types were drawn by no example, and `attachment` is the one
  whose absence let `AttachmentStore` stay a fiction in two documents.

  ## Why it is a body rather than a struct

  `examples/kiosk` builds an `EhSurveys.Definition` and `examples/plain` builds
  one too. This one posts a map, because `EhSurveys.Authoring.Params`' moduledoc
  makes a claim nothing in the tree executes:

  > A definition posted and then read back carries the same two members, so a
  > builder edits what it was given.

  A builder screen that loads a definition, changes one question and posts it
  back **is** that round trip, so the body is the fixture and
  `Studio.Client` is how it travels.

  ## The three configs that are not decoration

  `ranking` declares `top_n`, `scale` declares a range that is not the default,
  and `grid` declares rows. All three were undrawable from a descriptor until
  `M39`, and they are here at their awkward values rather than their easy ones
  so that a screen reading `field.config` is doing something a screen reading
  `field.options` could not.

  ## `:signed`, and the warning that does not block

  `:signed` promises a captured signature, so a definition at that level must
  declare a `signature` question a route cannot pass unanswered. `notes` is
  `:required` without being `:blocking`, which means publication answers with a
  warning and publishes anyway — a terminal is reachable with it unanswered.
  That is deliberate and `Kiosk.Form` argues it: a form that cannot express a
  refusal either loses it or lies about it.
  """

  @slug "catalogue"

  # A classification is the host's own atom, and `EhSurveys.Authoring.Params`
  # will not create one from a request body: `String.to_existing_atom/1`, never
  # `String.to_atom/1`. This line is this host mentioning them.
  @kinds [:survey, :consent]

  @doc "The classifications this example may author, as atoms that exist."
  @spec kinds() :: [atom()]
  def kinds, do: @kinds

  @doc "The slug this example authors."
  @spec slug() :: String.t()
  def slug, do: @slug

  @doc "The order the respondent meets the fifteen types in."
  @spec keys() :: [String.t()]
  def keys, do: Enum.map(questions(), & &1["key"])

  @doc """
  Whether `assurance` is one of the five levels, as a string.

  A level reaches this module from a screen, which means from a browser, so it
  is checked before it is used rather than trusted.
  """
  @spec level?(String.t()) :: boolean()
  def level?(assurance), do: Enum.any?(levels(), fn {level, _profile} -> level == assurance end)

  # Below `:signed` the library refuses a definition that promises a captured
  # signature, so the promise moves with the level rather than the question.
  #
  # The comparison converts the library's atoms **to** strings and never the
  # other way. `String.to_existing_atom/1` raises for a string that is not
  # already an atom, and this value came from a `phx-value-level` on a page
  # that may be a deploy old — which is the mistake `StudioWeb.FillLive` warns
  # about two files away, citing trap 90.
  defp signature_required(assurance) do
    proving =
      Enum.filter(EhSurveys.Assurance.levels(), fn level ->
        EhSurveys.Assurance.rank(level) >= EhSurveys.Assurance.rank(:signed)
      end)

    if assurance in Enum.map(proving, &Atom.to_string/1), do: "handwritten", else: "none"
  end

  @doc """
  The five levels, each with what `EhSurveys.Assurance` says it costs.

  Read from the library rather than listed here. `docs/design.md` §1 already
  carries this table and a second copy in an example is the thing `M38` spent a
  milestone removing: `cost_profile/1` is the one place that knows, so the
  screen asks it.
  """
  @spec levels() :: [{String.t(), map()}]
  def levels do
    for level <- EhSurveys.Assurance.levels() do
      {Atom.to_string(level), EhSurveys.Assurance.cost_profile(level)}
    end
  end

  @doc """
  The create body: fifteen questions, four pages, one guard.

  `assurance` defaults to `"signed"`, the level this example was written at.

  ## The form's promises move with the level, and that is the lesson

  `signature_required` is **not** the signature question's gate. It is the
  definition promising that a handwritten signature will be captured and
  provable, and `EhSurveys.Definition.publish/2` refuses the pair below
  `:signed`: *"`:plain` cannot capture a signature; `:handwritten` needs at
  least `:signed`"*. So a reader who drops this form to `:plain` is not
  lowering a setting, they are offering a **different promise**, and the body
  says so by dropping to `"none"`.

  The `signature` question stays and stays `:blocking` at every level. A form
  that asks for a signature asks for one whether or not the record can prove
  it; what changes is what the record claims about it afterwards.
  """
  @spec create(String.t()) :: map()
  def create(assurance \\ "signed") do
    %{
      "slug" => @slug,
      "kind" => "consent",
      "assurance" => assurance,
      "signature_required" => signature_required(assurance),
      # Plain integers over JSON: `Authoring.Params` tags them itself, `:days`
      # for one and `:statutory` for the other. They are different vocabularies
      # because they are different obligations, and `{:statutory, 2920}` would
      # be a retention lapsing in the year 4946 rather than the eight years
      # somebody meant.
      "validity" => 180,
      "retention" => 8,
      "entry" => "leaflet",
      "sections" => sections(),
      "questions" => questions(),
      "edges" => edges()
    }
  end

  @doc """
  Four pages, which is `EhSurveys.Section` and not a renderer's grouping.

  There are four rather than two because of a rule `M36` enforces and this
  example met the hard way: **a page is well defined only where no edge inside
  it decides whether the next question is asked.** The guard on `first_visit`
  chooses between `department` and `symptoms`, so those three cannot share a
  page — publication refuses it, by name, with the two nodes it reaches
  listed. A branch is a page boundary, and a form that wants both wants two
  pages.
  """
  @spec sections() :: [map()]
  def sections do
    [
      %{"title" => "About you", "description" => "Please read the leaflet first."},
      %{"title" => "Where you were seen", "description" => "Only on a first visit."},
      %{"title" => "How it went", "description" => "Four questions."},
      %{"title" => "Finishing", "description" => "A file, then your signature."}
    ]
  end

  @doc "One question per field type, in the order they are asked."
  @spec questions() :: [map()]
  def questions do
    [
      q("leaflet", "Please read the information leaflet.", "statement", 0,
        gate: "required",
        hint: "A copy is on the counter."
      ),
      q("name", "What name should we use?", "text", 0,
        config: %{"min_length" => 1, "max_length" => 60}
      ),
      q("notes", "Anything we should know?", "long_text", 0,
        gate: "required",
        config: %{"max_length" => 400},
        hint: "You may decline, and the record will say you did."
      ),
      q("waited", "How long did you wait, in minutes?", "number", 0,
        config: %{"min" => 0, "max" => 600}
      ),
      q("seen_on", "What date were you seen?", "date", 0,
        config: %{"min" => "2020-01-01", "max" => "2030-12-31"}
      ),
      q("seen_at", "At roughly what time?", "time", 0),
      q("first_visit", "Is this your first visit?", "boolean", 0, gate: "blocking"),
      q("department", "Which department?", "select_one", 1,
        config: %{
          "options" => [
            %{"value" => "triage", "label" => "Triage"},
            %{"value" => "imaging", "label" => "Imaging"},
            %{"value" => "pharmacy", "label" => "Pharmacy"}
          ]
        }
      ),
      q("symptoms", "What brought you in?", "select_many", 2,
        config: %{
          "options" => [
            %{"value" => "fever", "label" => "Fever"},
            %{"value" => "ache", "label" => "Aches"},
            %{"value" => "cough", "label" => "Cough"}
          ],
          "min_selected" => 1
        }
      ),
      # A range that is not the default, so a screen showing 1..5 is visibly
      # wrong rather than accidentally right.
      q("pain", "How uncomfortable was it?", "scale", 2,
        config: %{
          "min" => 0,
          "max" => 10,
          "min_label" => "Not at all",
          "max_label" => "Unbearable"
        }
      ),
      # The rows are what is asked and reach a screen only through `config`.
      q("doses", "When did you take it?", "grid", 2,
        config: %{
          "rows" => [
            %{"value" => "morning", "label" => "Morning"},
            %{"value" => "evening", "label" => "Evening"}
          ],
          "columns" => [
            %{"value" => "yes", "label" => "Yes"},
            %{"value" => "no", "label" => "No"}
          ],
          "mode" => "select_one"
        }
      ),
      # `top_n` below the option count, so a screen that asks for all four
      # collects an answer `cast/2` refuses.
      q("priorities", "Pick the two that matter most.", "ranking", 2,
        config: %{
          "options" => [
            %{"value" => "speed", "label" => "Being seen quickly"},
            %{"value" => "cost", "label" => "Cost"},
            %{"value" => "warmth", "label" => "Being listened to"},
            %{"value" => "hours", "label" => "Opening hours"}
          ],
          "top_n" => 2
        }
      ),
      q("referral", "Attach your referral letter.", "attachment", 3,
        hint: "The file is the host's; the record keeps only a reference."
      ),
      q("consent", "Do you consent to us keeping this record?", "consent", 3, gate: "blocking"),
      q("signature", "Please sign here.", "signature", 3, gate: "blocking")
    ]
  end

  @doc """
  The ordered edges: a chain, with one guard.

  Saying this is not your first visit skips the department question, which is
  the whole of the graph this example needs — `examples/branching` is where
  guards, `unknown` and rerouting are the subject.
  """
  @spec edges() :: %{String.t() => [map()]}
  def edges do
    chain = [
      "leaflet",
      "name",
      "notes",
      "waited",
      "seen_on",
      "seen_at",
      "first_visit",
      "department",
      "symptoms",
      "pain",
      "doses",
      "priorities",
      "referral",
      "consent",
      "signature"
    ]

    linear =
      chain
      |> Enum.zip(tl(chain))
      |> Map.new(fn {from, to} -> {from, [%{"target" => %{"node" => to}}]} end)

    linear
    |> Map.put("first_visit", [
      %{"guard" => ["eq", "first_visit", false], "target" => %{"node" => "symptoms"}},
      %{"target" => %{"node" => "department"}}
    ])
    |> Map.put("signature", [%{"target" => %{"terminal" => "recorded"}}])
  end

  defp q(key, label, type, section, opts \\ []) do
    %{
      "key" => key,
      "label" => label,
      "hint" => Keyword.get(opts, :hint),
      "gate" => Keyword.get(opts, :gate, "optional"),
      "section" => section,
      "type" => type,
      "config" => Keyword.get(opts, :config, %{})
    }
  end
end
