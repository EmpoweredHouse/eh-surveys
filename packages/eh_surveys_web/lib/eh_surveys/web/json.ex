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
  authority from `{:complete, id}` and a different milestone (`M35`). A
  completion echoing the record would be a read nobody authorised, through the
  one route that is certain to be called.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Descriptor
  alias EhSurveys.Question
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
      "validity" => tagged(definition.validity),
      "retention" => tagged(definition.retention),
      "checksum" => definition.checksum,
      "published_at" => moment(definition.published_at),
      "published_by" => definition.published_by,
      "entry" => definition.entry,
      "questions" => Enum.map(definition.questions, &question/1),
      "edges" => edges(definition.edges)
    }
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

  @doc """
  One field of a descriptor, with its options in the author's order.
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

  defp action(%{action: name, question: key}),
    do: %{"action" => Atom.to_string(name), "question" => key}

  defp action(%{action: name}), do: %{"action" => Atom.to_string(name), "question" => nil}

  defp tagged(nil), do: nil
  defp tagged({_unit, amount}), do: amount

  defp moment(nil), do: nil
  defp moment(%DateTime{} = at), do: DateTime.to_iso8601(at)

  defp supersedes(record) do
    case Submission.supersedes(record) do
      nil -> nil
      {id, reason} -> %{"id" => id, "reason" => reason}
    end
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
