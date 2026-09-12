defmodule EhSurveys.Web.Json do
  @moduledoc """
  What the routes send back, and how an error becomes a body.

  Every shape here is built by hand from an explicit list of members rather
  than derived from a struct. That is the same rule `docs/design.md` §5 states
  for encoding: an allowlist, so that a member added to a struct later does not
  silently start being published. The likeliest real leak in this design is not
  an attacker, it is a convenience.

  ## A message is a template, and it is not interpolated

  Errors go out as `{"field", "message", "params"}` with the message exactly as
  the library wrote it — `"is above %{max}"` — and the values beside it. Nothing
  here renders it into English, because the library's whole convention is that
  messages are never pre-formatted so a host translates them in the host's own
  domain. A client that wants a sentence has the template and the values, which
  is what every translation library in every language takes.

  ## A completion answers with the record's identity, not its answers

  `POST /fills/:id/complete` returns the id, the version it pinned, the level,
  the moment and the digest. It does not return the answers, and that is not an
  oversight: reading answers back is `{:read, id}`, which is a different
  authority from `{:complete, id}`. A completion echoing the record would be a
  read nobody authorised, through the one route that is certain to be called —
  `record/1` is the body that does carry the answers, behind
  `GET /submissions/:id`.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Descriptor
  alias EhSurveys.Evidence
  alias EhSurveys.Question
  alias EhSurveys.Results
  alias EhSurveys.Section
  alias EhSurveys.Submission

  @typedoc "A body, as a map with string keys, ready for an encoder."
  @type body :: map()

  @doc """
  A definition and its content, as the store read it back.
  """
  @spec definition(Definition.t()) :: body()
  def definition(%Definition{} = definition) do
    %{
      "slug" => definition.slug,
      "version" => definition.version,
      "status" => Atom.to_string(definition.status),
      "kind" => Atom.to_string(definition.kind),
      "assurance" => Atom.to_string(definition.assurance),
      "signature_required" => Atom.to_string(definition.signature_required),
      "subject_required" => Atom.to_string(definition.subject_required),
      "validity" => tagged(definition.validity),
      "retention" => tagged(definition.retention),
      "checksum" => definition.checksum,
      "published_at" => moment(definition.published_at),
      "published_by" => definition.published_by,
      "entry" => definition.entry,
      "sections" => Enum.map(definition.sections, &section/1),
      "questions" => Enum.map(definition.questions, &question/1),
      "edges" => edges(definition.edges)
    }
  end

  @doc """
  One section of a definition, in the shape `EhSurveys.Authoring.Params` reads
  back. Its ordinal is its position in the list and is therefore not a member.
  """
  @spec section(Section.t()) :: body()
  def section(%Section{} = section) do
    %{"title" => section.title, "description" => section.description}
  end

  @doc """
  One question, in the shape `EhSurveys.Authoring.Params` reads back.

  The round trip is the point: what a `POST` sent and what a `GET` of the same
  definition would return are the same document, so a builder can edit what it
  was given.
  """
  @spec question(Question.t()) :: body()
  def question(%Question{} = question) do
    %{
      "key" => question.key,
      "label" => question.label,
      "hint" => question.hint,
      "gate" => Atom.to_string(question.gate),
      "section" => question.section,
      "type" => Question.type_name(question),
      "config" => jsonable(EhSurveys.FieldType.config(question.type))
    }
  end

  @doc """
  The descriptor a fill is drawn from.
  """
  @spec descriptor(Descriptor.t()) :: body()
  def descriptor(%Descriptor{} = descriptor) do
    %{
      "draft_id" => descriptor.draft_id,
      "definition" => %{
        "slug" => descriptor.definition.slug,
        "version" => descriptor.definition.version
      },
      "channel" => descriptor.channel,
      "status" => Atom.to_string(descriptor.status),
      "terminal" => descriptor.terminal,
      "questions" => Enum.map(descriptor.questions, &field/1),
      "section" => descriptor_section(descriptor.section),
      "path" => Enum.map(descriptor.path, &step/1),
      "errors" =>
        Map.new(descriptor.errors, fn {key, list} -> {key, Enum.map(list, &error/1)} end),
      "progress" => %{
        "questions" => descriptor.progress.questions,
        "recorded" => descriptor.progress.recorded,
        "answered" => descriptor.progress.answered,
        "fraction" => descriptor.progress.fraction
      },
      "actions" => Enum.map(descriptor.actions, &action/1)
    }
  end

  # The page's section, which carries text and is therefore version-pinned
  # presentation data — `EhSurveys.Descriptor` says why it is here and not in
  # the record. `nil` when the questions being asked are in no section.
  defp descriptor_section(nil), do: nil

  defp descriptor_section(section) do
    %{
      "position" => section.position,
      "title" => section.title,
      "description" => section.description
    }
  end

  @doc """
  One field of a descriptor, with its options in the author's order.

  `"config"` is the same thing `question/1` emits and comes from the same
  protocol function, because ADR 0019 means this surface may not carry less than
  the Elixir one: a client drawing a `grid` needs its rows, and a `scale` its
  range, and neither is in `"options"`. ADR 0036.
  """
  @spec field(Descriptor.Field.t()) :: body()
  def field(%Descriptor.Field{} = field) do
    %{
      "key" => field.key,
      "type" => field.type,
      "label" => field.label,
      "hint" => field.hint,
      "gate" => Atom.to_string(field.gate),
      "options" => options(field.options),
      "config" => jsonable(field.config),
      "value" => jsonable(field.value),
      "outcome" => field.outcome && Atom.to_string(field.outcome)
    }
  end

  @doc """
  A completed record's identity and proof. See the module documentation for
  what is deliberately not in it.
  """
  @spec submission(Submission.t()) :: body()
  def submission(record) do
    context = Submission.context(record)
    versions = Submission.versions(record)

    %{
      "id" => Submission.id(record),
      "definition" => %{
        "slug" => Submission.definition_slug(record),
        "version" => Submission.definition_version(record)
      },
      "assurance" => Atom.to_string(Submission.assurance(record)),
      "channel" => context.channel,
      "identity_method" => context.identity_method,
      "signer_role" => context.signer_role,
      "submitted_at" => moment(Submission.submitted_at(record)),
      "received_at" => moment(Submission.received_at(record)),
      "digest" => Submission.digest(record),
      "canon" => versions.canon,
      "flow" => versions.flow,
      "supersedes" => supersedes(record),
      "withdrawn" => Submission.withdrawn?(record)
    }
  end

  @doc """
  One page of a read: the rows, the cursor, and what was asked for.

  `include` is on the body rather than only in the request, for the reason
  `EhSurveys.Results.Page` gives: a number produced from a page of a correction
  chain and read as a number produced from a page of current records is wrong
  in the way nobody notices.

  `next` is the cursor of the following page, member by member, and `null` at
  the end of a result. Each member is the query parameter of the same name
  **prefixed with `after_`** — `submitted_at` and `id` are `after_submitted_at`
  and `after_id`, and an answer page's `question` is `after_question` — so a
  client asks for the next page by sending back what it was given under those
  names. `EhSurveys.Web.Query` is the other half of that.

  `member` is what the rows are called: `"submissions"` or `"answers"`. The
  **route** names it rather than this inferring it from the rows, because an
  empty page has no row to ask and the two reads answer with a differently
  shaped empty page otherwise.
  """
  @spec page(Results.Page.t(), String.t()) :: body()
  def page(%Results.Page{} = page, member) when is_binary(member) do
    %{
      "slug" => page.slug,
      "include" => Atom.to_string(page.include),
      "limit" => page.limit,
      "versions" => page.versions,
      "next" => cursor(page.next),
      member => Enum.map(page.rows, &row/1)
    }
  end

  @doc """
  One record as a page row: its own columns, and the successor that supersedes
  it.

  No answers and no bytes — `EhSurveys.Results.Summary` says why — so a client
  showing a list asks for one page and a client showing a record asks for it by
  id.
  """
  @spec summary(Results.Summary.t()) :: body()
  def summary(%Results.Summary{} = row) do
    %{
      "id" => row.id,
      "definition" => %{"slug" => row.definition_slug, "version" => row.definition_version},
      "assurance" => Atom.to_string(row.assurance),
      "state" => Atom.to_string(row.state),
      "channel" => row.channel,
      "identity_method" => row.identity_method,
      "signer_role" => row.signer_role,
      "subject_ref" => row.subject_ref,
      "operator_ref" => row.operator_ref,
      "device_ref" => row.device_ref,
      "scope" => jsonable(row.scope),
      "submitted_at" => moment(row.submitted_at),
      "received_at" => moment(row.received_at),
      "canon" => row.canon_version,
      "flow" => row.flow_version,
      "supersedes" => supersedes_row(row),
      "superseded_by" => row.superseded_by
    }
  end

  @doc """
  One stored answer: which record, which key, which version asked, and what was
  given.

  There is no label, and `EhSurveys.Results.Answer` says why: a label belongs
  to a definition version, and a page spanning three of them would be printing
  one of three. `question_type` is what tells a client what the value is.
  """
  @spec answer(Results.Answer.t()) :: body()
  def answer(%Results.Answer{} = row) do
    %{
      "submission_id" => row.submission_id,
      "definition" => %{"slug" => row.definition_slug, "version" => row.definition_version},
      "state" => Atom.to_string(row.state),
      "question" => row.question_key,
      "type" => row.question_type,
      "value" => jsonable(row.value),
      "submitted_at" => moment(row.submitted_at),
      "superseded_by" => row.superseded_by
    }
  end

  @doc """
  The counts: how many, and how many chose what.

  Counts and nothing computed over them (ADR 0017). The five outcomes per key
  sum to `submissions`, and an option nobody selected is reported with zero —
  `EhSurveys.Results.Tally.Question` says why both of those are properties
  rather than coincidences.
  """
  @spec tally(Results.Tally.t()) :: body()
  def tally(%Results.Tally{} = tally) do
    %{
      "slug" => tally.slug,
      "include" => Atom.to_string(tally.include),
      "submissions" => tally.submissions,
      "versions" => tally.versions,
      "by_version" =>
        Enum.map(tally.by_version, &%{"version" => &1.version, "submissions" => &1.submissions}),
      "questions" => Enum.map(tally.questions, &tallied/1)
    }
  end

  @doc """
  One stored record, whole: its identity, its answers, the path it walked and
  the questions it was answered against.

  This is the one body in this package that carries question text, and the text
  is a **fact** rather than a guess: it is the record's own pinned snapshot
  (`canon-v1` §6.5.1), which is what that respondent saw, and it is why a page
  carries no label while this does.

  `ink` reports that geometry was captured and its dimensions, not the strokes.
  A read is not an evidence export: the geometry travels in `M22`'s bundle,
  and a page of coordinate pairs in a JSON list is nothing a dashboard was
  going to draw.
  """
  @spec record(Submission.t()) :: body()
  def record(record) do
    record
    |> submission()
    |> Map.merge(%{
      "state" => if(Submission.withdrawn?(record), do: "withdrawn", else: "complete"),
      "subject_ref" => Submission.context(record).subject_ref,
      "operator_ref" => Submission.context(record).operator_ref,
      "device_ref" => Submission.context(record).device_ref,
      "scope" => jsonable(Submission.context(record).scope),
      "answers" => jsonable(Submission.answers(record)),
      "path" => Enum.map(Submission.path(record), &step/1),
      "questions" => jsonable(Submission.questions(record)),
      "ink" => Map.new(Submission.ink(record), fn {key, ink} -> {key, captured(ink)} end)
    })
  end

  @doc """
  One record's evidence: the bytes, the digest and the projection.

  `EhSurveys.Evidence.Bundle` is the layout and says what each part is for.
  Three things about this body in particular:

    * **`bytes` is base64**, standard alphabet with padding, and `null` at
      `:plain`. JSON has no binary, so the one medium that needs an encoding
      applies it — the Elixir API hands out bytes. A reader decodes this,
      hashes it with the algorithm named in `digest`, and compares
      (`canon-v1` §8.1). That is the whole check, and it needs nothing from us.
    * **`seal` is what this library computed**, not a member of the record. It
      is a courtesy and the honest answer at `:plain`, where it is
      `"not_sealed"` rather than a failure — and it is not a substitute for the
      reader's own check.
    * **the strokes travel here, and only here.** `record/1` reports that
      geometry was captured and its dimensions, because a page of coordinate
      pairs is nothing a dashboard was going to draw. An evidence export is the
      one place they are the point.

  Everything under `payload` is covered by the digest; everything beside it is
  a column and is not.
  """
  @spec evidence(Evidence.Bundle.t()) :: body()
  def evidence(%Evidence.Bundle{} = bundle) do
    %{
      "id" => bundle.id,
      "state" => Atom.to_string(bundle.state),
      "received_at" => moment(bundle.received_at),
      "supersedes" => superseded(bundle.supersedes),
      "scope" => jsonable(bundle.scope),
      "bytes" => bundle.bytes && Base.encode64(bundle.bytes),
      "digest" => bundle.digest,
      "seal" => Atom.to_string(Evidence.verify(bundle)),
      "payload" => payload(bundle.payload)
    }
  end

  @doc """
  A changeset-shaped error, as a member of an `"errors"` array.

  ## Examples

      iex> EhSurveys.Web.Json.error({"age", {"is above %{max}", [max: 120]}})
      %{"field" => "age", "message" => "is above %{max}", "params" => %{"max" => 120}}

  """
  @spec error({atom() | String.t(), {String.t(), keyword()}} | {String.t(), keyword()}) :: body()
  def error({field, {message, params}}) when is_binary(message) do
    %{"field" => name(field), "message" => message, "params" => params(params)}
  end

  def error({message, params}) when is_binary(message) and is_list(params) do
    %{"field" => nil, "message" => message, "params" => params(params)}
  end

  @doc """
  A list of errors.
  """
  @spec errors([term()]) :: [body()]
  def errors(list) when is_list(list), do: Enum.map(list, &error/1)

  # A message's values are the library's own terms — an atom, a list of atoms,
  # a module, a moment — and JSON has none of those. Each is rendered the way a
  # reader would want to see it and nothing is dropped, because a template with
  # a value missing is worse than a value that came back as a string.
  defp params(list) when is_list(list),
    do: Map.new(list, fn {key, value} -> {name(key), jsonable(value)} end)

  # Everything published goes through this, and not only the error templates: a
  # field's value and a field type's configuration are both extensible — a host
  # adds a type with a struct and a `defimpl` and tells this library nothing —
  # so what comes back is whatever that type decided. Encoding it directly
  # would make a host type able to raise `Protocol.UndefinedError` out of a
  # route, which is a 500 for a definition the store was perfectly happy with.
  #
  # A `Date` and a `Time` are written in the textual form `canon-v1` §6.4 uses
  # and their own types cast back from, which is what the rest of this library
  # writes them as. `inspect/1` is the last resort, and it is a resort rather
  # than a failure: a value nobody anticipated comes back legible instead of
  # taking the response with it.
  defp jsonable(value) when is_binary(value) or is_number(value) or is_boolean(value), do: value
  defp jsonable(nil), do: nil
  defp jsonable(value) when is_atom(value), do: Atom.to_string(value)
  defp jsonable(value) when is_list(value), do: Enum.map(value, &jsonable/1)
  defp jsonable(%Date{} = value), do: Date.to_iso8601(value)
  defp jsonable(%Time{} = value), do: Time.to_iso8601(value)
  defp jsonable(%DateTime{} = value), do: DateTime.to_iso8601(value)
  defp jsonable(%NaiveDateTime{} = value), do: NaiveDateTime.to_iso8601(value)

  defp jsonable(%{} = value) when not is_struct(value) do
    Map.new(value, fn {key, item} -> {name(key), jsonable(item)} end)
  end

  defp jsonable(value), do: inspect(value)

  defp name(key) when is_binary(key), do: key
  defp name(key) when is_atom(key), do: Atom.to_string(key)
  defp name(key), do: inspect(key)

  defp options(nil), do: nil

  defp options(list) do
    Enum.map(list, fn option -> %{"value" => option.value, "label" => option.label} end)
  end

  defp step(step) do
    %{
      "question" => step.question,
      "edge" => step.edge,
      "outcome" => Atom.to_string(step.outcome)
    }
  end

  defp payload(%Evidence.Payload{} = payload) do
    %{
      "assurance" => Atom.to_string(payload.assurance),
      "canon" => payload.canon,
      "flow" => payload.flow,
      "channel" => payload.channel,
      "identity_method" => payload.identity_method,
      "signer_role" => payload.signer_role,
      "subject_ref" => payload.subject_ref,
      "operator_ref" => payload.operator_ref,
      "device_ref" => payload.device_ref,
      "submitted_at" => moment(payload.submitted_at),
      "template" => %{
        "slug" => payload.template.slug,
        "version" => payload.template.version
      },
      "steps" => Enum.map(payload.steps, &evidence_step/1)
    }
  end

  # `value` is `null` wherever the outcome or the type solicits no stored value,
  # and the two members beside it say which: `EhSurveys.Evidence.Step` has the
  # four reasons. `null` is never an answer.
  defp evidence_step(%Evidence.Step{} = step) do
    %{
      "question" => step.question,
      "edge" => step.edge,
      "outcome" => Atom.to_string(step.outcome),
      "type" => jsonable(step.type),
      "label" => jsonable(step.label),
      "hint" => jsonable(step.hint),
      "gate" => jsonable(step.gate),
      "options" => jsonable(step.options),
      "value" => jsonable(step.value),
      "ink" => jsonable(step.ink)
    }
  end

  defp superseded(nil), do: nil
  defp superseded({id, reason}), do: %{"id" => id, "reason" => reason}

  defp action(%{action: name, question: key}),
    do: %{"action" => Atom.to_string(name), "question" => key}

  defp action(%{action: name}), do: %{"action" => Atom.to_string(name), "question" => nil}

  defp tagged(nil), do: nil
  defp tagged({_unit, amount}), do: amount

  defp moment(nil), do: nil
  defp moment(%DateTime{} = at), do: DateTime.to_iso8601(at)

  defp supersedes(record), do: superseded(Submission.supersedes(record))

  defp cursor(nil), do: nil

  defp cursor(%{} = cursor) do
    %{
      "submitted_at" => moment(cursor.submitted_at),
      "id" => cursor.id,
      "question" => Map.get(cursor, :question_key)
    }
  end

  defp row(%Results.Summary{} = summary), do: summary(summary)
  defp row(%Results.Answer{} = answer), do: answer(answer)

  defp supersedes_row(%Results.Summary{superseded_reason: nil}), do: nil

  defp supersedes_row(%Results.Summary{} = row) do
    %{"id" => row.supersedes_id, "reason" => row.superseded_reason}
  end

  defp tallied(%Results.Tally.Question{} = question) do
    %{
      "key" => question.key,
      "versions" => question.versions,
      "types" => question.types,
      "answered" => question.answered,
      "skipped" => question.skipped,
      "refused" => question.refused,
      "presented" => question.presented,
      "unpresented" => question.unpresented,
      "options" => question.options && Enum.map(question.options, &tallied_option/1)
    }
  end

  defp tallied_option(%Results.Tally.Option{} = option) do
    %{"value" => option.value, "versions" => option.versions, "selections" => option.selections}
  end

  # What was captured, and not the coordinates: `record/1` says why.
  defp captured(ink) do
    %{
      "w" => Map.get(ink, "w"),
      "h" => Map.get(ink, "h"),
      "strokes" => ink |> Map.get("strokes", []) |> length()
    }
  end

  # Edges carry a tuple target, which is the one shape JSON has no term for.
  # It goes out as `EhSurveys.Authoring.Params` reads it back in.
  defp edges(edges) do
    Map.new(edges, fn {from, list} -> {from, Enum.map(list, &edge/1)} end)
  end

  defp edge(attrs) do
    %{"guard" => Map.get(attrs, :guard), "target" => target(Map.fetch!(attrs, :target))}
  end

  defp target({:node, key}), do: %{"node" => key}
  defp target({:terminal, name}), do: %{"terminal" => name}
end
