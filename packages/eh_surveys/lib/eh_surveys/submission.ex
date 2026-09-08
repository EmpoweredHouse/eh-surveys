defmodule EhSurveys.Submission do
  @moduledoc """
  A completed fill: the record.

  A draft is working state; this is what a draft becomes and never changes
  again. Completion is the one moment where three things have to happen
  together, which is why they are one function:

    * the answers are **pruned** to what was actually asked (`flow-v1` §6.4.2)
    * the payload is **canonicalised** into bytes (`canon-v1` §2 to §6)
    * the bytes are **digested**, tagged with the algorithm (§7.3)

  Doing any of them without the others produces something worse than none of
  them: pruning without a digest is a truthful record nobody can prove, and a
  digest without pruning is a proof of a record that misstates what was asked.

  ## Only the levels that need bytes pay for them

  At `:plain` there are no canonical bytes and no digest, because `:plain`
  promises only that an answer was stored. From `:sealed` up, the bytes are
  produced and digested here. That is the zero-cost claim made concrete: a
  satisfaction survey does not canonicalise anything.

  ## Nobody builds one of these by hand

  `t/0` is `@opaque`, `complete/2` and `correct/3` are the only ways a record
  comes into existence, and every field it carries is either copied from a
  published definition, taken from a draft, or supplied as an option that is
  validated first. A hand-built struct would be a record with a digest over
  bytes nobody encoded.

  ## Supersession is recorded on the successor

  A correction never edits the record it corrects — sealed rows are never
  updated, and altering the content would break the digest that is the reason
  the record exists. So `correct/3` writes a **new** record carrying
  `supersedes_id` and `superseded_reason`, and both remain readable and both
  keep verifying. Finding out that a record was superseded is a query for its
  successor, not a column on it.
  """

  alias EhSurveys.Assurance
  alias EhSurveys.Canonical
  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.Integrity
  alias EhSurveys.Outcome
  alias EhSurveys.Question

  @enforce_keys [
    :definition_slug,
    :definition_version,
    :assurance,
    :channel,
    :identity_method,
    :submitted_at,
    :received_at,
    :answers,
    :path,
    :ink,
    :questions,
    :canon_version
  ]

  defstruct [
    :id,
    :definition_slug,
    :definition_version,
    :assurance,
    :channel,
    :identity_method,
    :signer_role,
    :subject_ref,
    :operator_ref,
    :device_ref,
    :scope,
    :submitted_at,
    :received_at,
    :answers,
    :path,
    :ink,
    :questions,
    :signed_payload,
    :digest,
    :canon_version,
    :flow_version,
    :supersedes_id,
    :superseded_reason,
    state: :complete
  ]

  @typedoc """
  One node as presented, in presentation order: the question's key, the
  zero-based ordinal of the edge taken out of it, and its outcome. An
  `EhSurveys.Flow.Step` is one, so a traversal's path is handed to `complete/2`
  unchanged.
  """
  @type step :: %{question: String.t(), edge: non_neg_integer(), outcome: Outcome.t()}

  @typedoc "An error, in the shape the rest of the library uses."
  @type error :: {atom() | String.t(), {String.t(), keyword()}}

  @opaque t :: %__MODULE__{
            id: String.t() | nil,
            definition_slug: String.t(),
            definition_version: pos_integer(),
            assurance: Assurance.level(),
            channel: String.t(),
            identity_method: String.t(),
            signer_role: String.t() | nil,
            subject_ref: String.t() | nil,
            operator_ref: String.t() | nil,
            device_ref: String.t() | nil,
            scope: map() | nil,
            submitted_at: DateTime.t(),
            received_at: DateTime.t(),
            answers: %{optional(String.t()) => term()},
            path: [step()],
            ink: map(),
            questions: map(),
            signed_payload: binary() | nil,
            digest: Integrity.tagged() | nil,
            canon_version: String.t(),
            flow_version: String.t() | nil,
            supersedes_id: String.t() | nil,
            superseded_reason: String.t() | nil,
            state: :complete | :withdrawn
          }

  @doc """
  Completes a draft into a record.

  ## Options

    * `:definition` — the published definition the draft was opened against.
      Required, and its slug and version must match what the draft pinned.
    * `:path` — the nodes presented, in order, as `step/0`. Required: the path
      is what makes a blank answer meaningful, and it comes from
      `EhSurveys.Flow.traverse/3` rather than from the draft, because an edge
      ordinal is a property of the graph.
    * `:channel` — the medium the form was presented through (`canon-v1`
      §6.2.1). Required, and never null: a host with one medium still names it.
    * `:identity_method` — how the host identified the respondent. Required,
      with no default at any level, because a library cannot supply a process
      but it can refuse to let the field be forgotten.
    * `:signer_role` — the capacity in which the respondent signed, or `nil`.
    * `:ink` — captured geometry, keyed by question key. Defaults to `%{}`;
      populated in `M12`.
    * `:submitted_at`, `:received_at` — default to now, in UTC.
    * `:id` — an opaque reference from whatever stores the record.
    * `:flow_version` — the flow specification the path was produced under.
      Required from `:sealed` up: §6.3 puts it in the payload so a reader
      holding only the bytes can render them without consulting any table, and
      §11.3 obliges an implementation to apply the version the record names.
  """
  @spec complete(Draft.t(), keyword()) :: {:ok, t()} | {:error, [error()]}
  def complete(%Draft{} = draft, opts) do
    with {:ok, definition} <- take_definition(draft, opts),
         {:ok, path} <- take_path(draft, opts),
         {:ok, strings} <- take_strings(opts),
         {:ok, _flow} <- take_flow_version(definition, opts),
         {:ok, answers} <- prune(draft, path),
         {:ok, ink} <- take_ink(opts) do
      build(draft, definition, path, answers, ink, strings, opts)
    end
  end

  @doc """
  Corrects a record by superseding it with a new one.

  The record being corrected is not touched and keeps verifying. Takes the same
  options as `complete/2`, plus a required `:reason` — because a correction
  whose ground is not recorded is indistinguishable from a contradiction.
  """
  @spec correct(t(), Draft.t(), keyword()) :: {:ok, t()} | {:error, [error()]}
  def correct(%__MODULE__{} = previous, %Draft{} = draft, opts) do
    with {:ok, reason} <- take_reason(opts),
         :ok <- identified(previous),
         :ok <- same_document(previous, draft),
         {:ok, corrected} <- complete(draft, opts) do
      {:ok, %{corrected | supersedes_id: previous.id, superseded_reason: reason}}
    end
  end

  @doc """
  Verifies a record against its own stored bytes, per `canon-v1` §8.

  Reads the bytes and the digest and nothing else. It cannot reach the answer
  projection, the definition or a database, because §8.2 forbids verifying
  against a reconstruction: one that has drifted produces a false failure, or
  worse a false success.

  Three failures, and they mean different things. `:not_sealed` is a `:plain`
  record, which has no bytes to check. `:unknown_algorithm` is a record written
  under an algorithm this version cannot compute — §7.5 makes adding one
  additive, so an older release will meet one, and calling that corruption
  would start an incident over a record that is fine. `:digest_mismatch` is the
  one that means the record is broken.
  """
  @spec verify(t()) ::
          :ok | {:error, :digest_mismatch | :not_sealed | :unknown_algorithm}
  def verify(%__MODULE__{signed_payload: nil}), do: {:error, :not_sealed}
  def verify(%__MODULE__{digest: nil}), do: {:error, :not_sealed}

  def verify(%__MODULE__{} = submission) do
    with {:ok, algorithm, _hex} <- Integrity.split(submission.digest),
         true <- algorithm in Integrity.algorithms() do
      if Integrity.verify(submission.signed_payload, submission.digest) do
        :ok
      else
        {:error, :digest_mismatch}
      end
    else
      _unreadable -> {:error, :unknown_algorithm}
    end
  end

  @doc """
  Whether this record is sealed: it carries canonical bytes and a digest.
  """
  @spec sealed?(t()) :: boolean()
  def sealed?(%__MODULE__{} = submission) do
    not is_nil(submission.signed_payload) and not is_nil(submission.digest)
  end

  @doc """
  The canonical bytes of a sealed record, or `nil` at `:plain`.

  These bytes are the record. Everything else this struct carries is a
  projection of them (§10.3), kept for querying and never a source for
  verification.
  """
  @spec bytes(t()) :: binary() | nil
  def bytes(%__MODULE__{} = submission), do: submission.signed_payload

  @doc "The tagged digest of a sealed record, or `nil` at `:plain`."
  @spec digest(t()) :: Integrity.tagged() | nil
  def digest(%__MODULE__{} = submission), do: submission.digest

  @doc """
  The answer projection: keys to canonical values, pruned to the path.
  """
  @spec answers(t()) :: %{optional(String.t()) => term()}
  def answers(%__MODULE__{} = submission), do: submission.answers

  @doc "The path, in presentation order."
  @spec path(t()) :: [step()]
  def path(%__MODULE__{} = submission), do: submission.path

  @doc """
  The record's own identity and pin, read through functions because `t/0` is
  opaque: a module that reached into these fields would be coupled to the
  struct's shape, and the shape is this module's business.
  """
  @spec id(t()) :: String.t() | nil
  def id(%__MODULE__{} = submission), do: submission.id

  @doc """
  Whether a term is a record.

  Other modules ask through this rather than matching `%Submission{}`: `t/0` is
  opaque, so a pattern match on it from outside couples that module to this
  struct's shape — and Dialyzer says so.

  ## Examples

      iex> EhSurveys.Submission.submission?(~U[2026-09-07 09:00:00Z])
      false

  """
  @spec submission?(term()) :: boolean()
  def submission?(term), do: is_struct(term, __MODULE__)

  @doc "The slug of the definition version this record was made against."
  @spec definition_slug(t()) :: String.t()
  def definition_slug(%__MODULE__{} = submission), do: submission.definition_slug

  @doc "The version of the definition this record was made against."
  @spec definition_version(t()) :: pos_integer()
  def definition_version(%__MODULE__{} = submission), do: submission.definition_version

  @doc "The level this record was sealed at."
  @spec assurance(t()) :: Assurance.level()
  def assurance(%__MODULE__{} = submission), do: submission.assurance

  @doc "The moment of completion, as observed by the producer (`canon-v1` §6.8.1)."
  @spec submitted_at(t()) :: DateTime.t()
  def submitted_at(%__MODULE__{} = submission), do: submission.submitted_at

  @doc "The moment this record was received, which may differ from the fill."
  @spec received_at(t()) :: DateTime.t()
  def received_at(%__MODULE__{} = submission), do: submission.received_at

  @doc """
  Whether this record has been withdrawn.

  A withdrawn record is still a record of what happened; what it is not is
  operative. See `EhSurveys.Policy`.
  """
  @spec withdrawn?(t()) :: boolean()
  def withdrawn?(%__MODULE__{} = submission), do: submission.state == :withdrawn

  @doc """
  Marks an unsealed record as withdrawn.

  **The only mutation any record permits, and only below `:sealed`.** A
  `:plain` record is ordinary data, so a withdrawal is a state change on it.
  From `:sealed` up this refuses: the row cannot be touched without breaking
  the digest that is the reason it exists, and a withdrawal there is a new
  record — `EhSurveys.Policy.withdraw/2` produces the right one either way.
  """
  @spec withdraw(t()) :: {:ok, t()} | {:error, [error()]}
  def withdraw(%__MODULE__{} = submission) do
    cond do
      sealed?(submission) ->
        {:error,
         [
           state:
             {"a %{level} record cannot be altered; a withdrawal of one is a new record",
              [level: submission.assurance]}
         ]}

      submission.state == :withdrawn ->
        {:error, [state: {"is already withdrawn", []}]}

      true ->
        {:ok, %{submission | state: :withdrawn}}
    end
  end

  @doc """
  What this record supersedes, and why, or `nil` for a record that corrects
  nothing.

  There is deliberately no example here: writing one would mean building a
  record by hand, which is the thing this module says nobody does, and a host
  copying it would get an opaque-type violation from Dialyzer. See
  `EhSurveys.SubmissionTest` for the worked correction.
  """
  @spec supersedes(t()) :: {String.t() | nil, String.t()} | nil
  def supersedes(%__MODULE__{superseded_reason: nil}), do: nil

  def supersedes(%__MODULE__{} = submission) do
    {submission.supersedes_id, submission.superseded_reason}
  end

  # --- completion ------------------------------------------------------------

  defp build(draft, definition, path, answers, ink, strings, opts) do
    now = fn -> DateTime.utc_now() end
    submitted_at = Keyword.get_lazy(opts, :submitted_at, now)
    received_at = Keyword.get_lazy(opts, :received_at, now)

    with :ok <- moment(submitted_at, :submitted_at),
         :ok <- moment(received_at, :received_at) do
      questions = presented_questions(draft, path)

      seal(%__MODULE__{
        id: Keyword.get(opts, :id),
        definition_slug: draft.definition_slug,
        definition_version: draft.definition_version,
        assurance: definition.assurance,
        channel: strings.channel,
        identity_method: strings.identity_method,
        signer_role: strings.signer_role,
        subject_ref: draft.subject_ref,
        operator_ref: draft.operator_ref,
        device_ref: draft.device_ref,
        scope: draft.scope,
        submitted_at: submitted_at,
        received_at: received_at,
        answers: answers,
        path: path,
        ink: ink,
        questions: questions,
        canon_version: Canonical.V1.canon_version(),
        flow_version: Keyword.get(opts, :flow_version)
      })
    end
  end

  # §1.2 of the design: `:plain` stores answers as ordinary data and produces no
  # canonical bytes. From `:sealed` up, the bytes are produced here and the
  # digest is taken over them — never over a projection, and never later.
  defp seal(%__MODULE__{assurance: :plain} = submission), do: {:ok, submission}

  defp seal(%__MODULE__{} = submission) do
    bytes =
      submission
      |> payload()
      |> Canonical.V1.encode_payload()
      |> IO.iodata_to_binary()

    {:ok, %{submission | signed_payload: bytes, digest: Integrity.digest(bytes)}}
  rescue
    error in Canonical.Error ->
      # The encoder is the single place §6 is enforced, and it raises because
      # §2.4 makes every rejection a hard error. `complete/2` promises an error
      # list, and `ink` is caller-supplied data the checks above do not cover,
      # so the rejection is translated rather than duplicated here — where two
      # copies of the ink rules would eventually disagree.
      {:error, [payload: {error.message, [clause: error.clause]}]}
  end

  # The fifteen members of §6.1, assembled from what the record already holds.
  # Nothing is computed here that is not already a field: the payload is a view
  # of the record, so the bytes and the projection cannot disagree.
  defp payload(%__MODULE__{} = submission) do
    %{
      "answers" => submission.answers,
      "assurance" => Atom.to_string(submission.assurance),
      "canon" => submission.canon_version,
      "channel" => submission.channel,
      "device_ref" => submission.device_ref,
      "flow" => submission.flow_version,
      "identity_method" => submission.identity_method,
      "ink" => submission.ink,
      "operator_ref" => submission.operator_ref,
      "path" => Enum.map(submission.path, &payload_step/1),
      "questions" => submission.questions,
      "signer_role" => submission.signer_role,
      "subject_ref" => submission.subject_ref,
      "submitted_at" => encode_moment(submission.submitted_at),
      "template" => %{
        "slug" => submission.definition_slug,
        "version" => submission.definition_version
      }
    }
  end

  defp payload_step(step) do
    %{
      "edge" => step.edge,
      "outcome" => Atom.to_string(step.outcome),
      "question" => step.question
    }
  end

  # §6.8: exactly three fractional digits, always UTC, always the literal Z.
  # Truncation is the producer's obligation, so it happens here rather than
  # being discovered by the encoder.
  defp encode_moment(%DateTime{} = moment) do
    moment
    |> DateTime.shift_zone!("Etc/UTC")
    |> DateTime.truncate(:millisecond)
    |> DateTime.to_iso8601()
    |> String.replace_suffix("Z", "")
    |> pad_milliseconds()
    |> Kernel.<>("Z")
  end

  defp pad_milliseconds(text) do
    case String.split(text, ".") do
      [seconds] -> seconds <> ".000"
      [seconds, millis] -> seconds <> "." <> String.pad_trailing(millis, 3, "0")
    end
  end

  # §6.5: what the respondent was shown. Only the nodes on the path appear —
  # a question nobody was presented is not part of what happened.
  defp presented_questions(draft, path) do
    Map.new(path, fn step ->
      question = Map.fetch!(draft.questions, step.question)

      {step.question,
       %{
         "gate" => Atom.to_string(question.gate),
         "hint" => question.hint,
         "label" => question.label,
         "options" => payload_options(question),
         "type" => Question.type_name(question)
       }}
    end)
  end

  defp payload_options(question) do
    case Question.options(question) do
      nil -> nil
      options -> Enum.map(options, &%{"label" => &1.label, "value" => &1.value})
    end
  end

  # `flow-v1` §6.4.2: the answer set is pruned to exactly the keys on the path
  # with outcome `answered` whose type solicits a value. §6.4.3 says why this is
  # not an optimisation — a retained answer to a question nobody was shown
  # inflates a denominator in analysis and, in a dispute, asserts that
  # something was asked when it was not.
  defp prune(draft, path) do
    answered =
      for step <- path,
          step.outcome == :answered,
          question = Map.fetch!(draft.questions, step.question),
          Question.solicits_answer?(question),
          do: {step.question, question}

    missing = for {key, _q} <- answered, not Map.has_key?(draft.answers, key), do: key

    if missing == [] do
      {:ok,
       Map.new(answered, fn {key, question} ->
         {key, Question.canonical_value(question, Map.fetch!(draft.answers, key))}
       end)}
    else
      {:error,
       for key <- missing do
         {key, {"is answered on the path, and the draft holds no value for it", []}}
       end}
    end
  end

  defp take_definition(draft, opts) do
    case Keyword.get(opts, :definition) do
      %Definition{status: :published} = definition ->
        if definition.slug == draft.definition_slug and
             definition.version == draft.definition_version do
          {:ok, definition}
        else
          {:error,
           [
             definition:
               {"is %{slug} v%{version}, and the draft was opened against %{pinned}",
                [
                  slug: definition.slug,
                  version: definition.version,
                  pinned: "#{draft.definition_slug} v#{draft.definition_version}"
                ]}
           ]}
        end

      %Definition{} ->
        {:error, [definition: {"must be published", []}]}

      _other ->
        {:error, [definition: {"must be an %{struct}", [struct: Definition]}]}
    end
  end

  defp take_path(draft, opts) do
    case Keyword.get(opts, :path) do
      steps when is_list(steps) and steps != [] -> validate_steps(draft, steps)
      _other -> {:error, [path: {"must be a non-empty list of %{shape}", [shape: "step/0"]}]}
    end
  end

  defp validate_steps(draft, steps) do
    errors = Enum.flat_map(steps, &step_errors(draft, &1)) ++ repeated_keys(steps)

    if errors == [], do: {:ok, steps}, else: {:error, errors}
  end

  defp step_errors(draft, %{question: key, edge: edge, outcome: outcome}) do
    cond do
      not Map.has_key?(draft.questions, key) ->
        [{key, {"is on the path and is not a question of this definition", []}}]

      not (is_integer(edge) and edge >= 0) ->
        [{key, {"has edge %{edge}, and an edge is a non-negative ordinal", [edge: edge]}}]

      not Outcome.outcome?(outcome) ->
        [{key, {"has outcome %{outcome}, which is not one of the four", [outcome: outcome]}}]

      true ->
        []
    end
  end

  defp step_errors(_draft, step) do
    [{:path, {"a step is %{shape}, and %{given} is not", [shape: "step/0", given: inspect(step)]}}]
  end

  defp repeated_keys(steps) do
    keys = for %{question: key} <- steps, do: key

    case keys -- Enum.uniq(keys) do
      [] -> []
      [key | _rest] -> [{key, {"appears twice on the path; this version has no loops", []}}]
    end
  end

  defp take_strings(opts) do
    channel = Keyword.get(opts, :channel)
    identity_method = Keyword.get(opts, :identity_method)
    signer_role = Keyword.get(opts, :signer_role)

    errors =
      required_string(:channel, channel) ++
        required_string(:identity_method, identity_method) ++
        optional_string(:signer_role, signer_role)

    if errors == [] do
      {:ok, %{channel: channel, identity_method: identity_method, signer_role: signer_role}}
    else
      {:error, errors}
    end
  end

  defp required_string(_field, value) when is_binary(value) and value != "", do: []

  defp required_string(field, _value) do
    [{field, {"is required, and is never null", []}}]
  end

  defp optional_string(_field, nil), do: []
  defp optional_string(_field, value) when is_binary(value) and value != "", do: []

  defp optional_string(field, _value) do
    [{field, {"must be text, or absent", []}}]
  end

  # §6.3 and §11.3: the flow version is inside the payload so the bytes are
  # self-describing. `""` would name no specification, so it is refused rather
  # than defaulted — at `:plain` there are no bytes and nothing to name.
  defp take_flow_version(%Definition{assurance: :plain}, _opts), do: {:ok, nil}

  defp take_flow_version(_definition, opts) do
    case Keyword.get(opts, :flow_version) do
      version when is_binary(version) and version != "" ->
        {:ok, version}

      _other ->
        {:error,
         [
           flow_version:
             {"is required from %{level} up: the bytes name the specification " <>
                "the path was produced under", [level: :sealed]}
         ]}
    end
  end

  defp take_ink(opts) do
    case Keyword.get(opts, :ink, %{}) do
      ink when is_map(ink) and not is_struct(ink) -> {:ok, ink}
      _other -> {:error, [ink: {"must be a map keyed by question key", []}]}
    end
  end

  defp take_reason(opts) do
    case Keyword.get(opts, :reason) do
      reason when is_binary(reason) and reason != "" ->
        {:ok, reason}

      _other ->
        {:error,
         [
           reason:
             {"is required: a correction whose ground is not recorded cannot be told " <>
                "from a contradiction", []}
         ]}
    end
  end

  # Supersession is recorded only on the successor, so a correction that
  # references nothing cannot be linked from either side. This library mints no
  # identifiers, which makes an unstored record exactly the case to refuse.
  defp identified(%__MODULE__{id: id}) when is_binary(id) and id != "", do: :ok

  defp identified(%__MODULE__{}) do
    {:error,
     [
       previous:
         {"carries no id, so nothing could reference it; store it before " <>
            "correcting it", []}
     ]}
  end

  defp same_document(previous, draft) do
    if previous.definition_slug == draft.definition_slug do
      :ok
    else
      {:error,
       [
         previous:
           {"is a record of %{slug}, and this draft is of %{other}",
            [slug: previous.definition_slug, other: draft.definition_slug]}
       ]}
    end
  end

  defp moment(%DateTime{}, _field), do: :ok

  defp moment(_value, field), do: {:error, [{field, {"must be a %{struct}", [struct: DateTime]}}]}

  defimpl Inspect do
    import Inspect.Algebra

    # `answers`, `ink` and `signed_payload` never reach a log line. The
    # likeliest leak of a respondent's health answers is an error tracker
    # printing a struct, and this is a record: it cannot be un-leaked.
    def inspect(submission, opts) do
      fields = %{
        template: "#{submission.definition_slug} v#{submission.definition_version}",
        assurance: submission.assurance,
        answers: "#{map_size(submission.answers)} redacted",
        ink: "#{map_size(submission.ink)} redacted",
        signed_payload: signed_payload(submission),
        digest: submission.digest,
        submitted_at: submission.submitted_at
      }

      concat(["#EhSurveys.Submission<", to_doc(fields, opts), ">"])
    end

    defp signed_payload(%{signed_payload: nil}), do: nil
    defp signed_payload(%{signed_payload: bytes}), do: "#{byte_size(bytes)} bytes redacted"
  end
end
