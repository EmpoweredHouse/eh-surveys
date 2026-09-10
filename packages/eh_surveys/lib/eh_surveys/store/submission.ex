defmodule EhSurveys.Store.Submission do
  @moduledoc """
  A record as normalised rows, and back again.

  The canonical bytes are **not** the record here and the rows are not either:
  `canon-v1` §10.3 says both are written in one transaction from the same
  in-memory struct, and that the queryable projection is never a source for
  verification. This module is the projection half. The bytes travel beside it
  as opaque binary (§10.1, §10.2) and are read back unaltered.

  ## The pinned definition is required, in both directions

  A record carries the question text it was answered against (§6.5.1), so it is
  verifiable without any table. That does not make the snapshot arbitrary:
  ADR 0012 requires a stored record's presentation to be reconstructed from its
  immutable pinned definition and its path, and a supplied snapshot that does
  not match to be rejected. So `to_rows/3` is handed the definition version the
  record pinned, rebuilds what the respondent must have been shown, and refuses
  a record claiming anything else — which is the only moment a definition and a
  record can be compared at all, because after this the definition is not
  consulted again.

  `from_rows/3` rebuilds the snapshot from the same two things, which is why no
  table stores it twice.

  ## What is written, and what is not

  `submission_ink.captured_with` is left null. It describes the equipment
  rather than the geometry, so `canon-v1` §6.7 keeps it out of the payload and
  the record struct carries no field for it — a column this contract wrote
  would be a column nothing could read back. It waits for the milestone that
  owns capture.

  One `submission_hashes` row is written: the record's own digest. §7.5 makes a
  second algorithm over the same immutable bytes additive, and a store that
  reads a record whose rows carry several prefers one it can actually compute,
  so an older release meeting a newer algorithm reports "cannot be checked"
  rather than "corrupt".

  ## One response per person is a constraint, not a check

  `dedup_key` is what `EhSurveys.Grant`'s `one_per` produced, and a store's job
  is to make it **unique per definition slug** — not per version, because a
  person answers "the intake form" once rather than once per version of it, and
  not with a query, because two concurrent writes both find nothing.

  A correction carries no key: the record it supersedes holds the slot, and a
  chain is one response. `EhSurveys.Submission.correct/3` clears it, and
  `load/1` refuses a stored successor that carries one.

  ## A stored record names the flow specification, at every level

  `EhSurveys.Submission.complete/2` requires a flow version from `:sealed` up,
  because §6.3 puts it in the payload. Storing one asks for it at `:plain` too,
  and the reason is the same clause read the other way round: a `:plain` record
  has no bytes to be self-describing, so the column is the *only* place its
  path can say which specification produced it — and §11.3 obliges a reader to
  apply the version the record names. A record with no flow version is
  therefore a validation error rather than a null column.
  """

  alias EhSurveys.Assurance
  alias EhSurveys.Definition
  alias EhSurveys.FieldType
  alias EhSurveys.FieldType.Loader
  alias EhSurveys.Integrity
  alias EhSurveys.Outcome
  alias EhSurveys.Question
  alias EhSurveys.Results.Answer
  alias EhSurveys.Results.Summary
  alias EhSurveys.Store.Normalize
  alias EhSurveys.Store.Scope
  alias EhSurveys.Submission
  alias EhSurveys.Timestamp.Candidate
  alias EhSurveys.Verification.Seal

  @typedoc "One `submission_path` row, in presentation order."
  @type path_row :: %{
          position: non_neg_integer(),
          question_key: String.t(),
          edge_position: non_neg_integer(),
          outcome: Outcome.t()
        }

  @typedoc """
  One `answers` row and the `answer_selections` rows projected from it. The
  selections are a projection over declared options and exist only where the
  question's options are stored as rows; a grid keeps its answer in the
  permitted heterogeneous `value` rather than inventing a grid query model.
  """
  @type answer_row :: %{
          question_key: String.t(),
          question_type: String.t(),
          value: term(),
          selections: [%{position: non_neg_integer(), option_value: String.t()}]
        }

  @typedoc "One `submission_ink` row: the §6.7 geometry as its own columns."
  @type ink_row :: %{
          question_key: String.t(),
          strokes: list(),
          w: pos_integer(),
          h: pos_integer()
        }

  @typedoc "One `submission_hashes` row: an algorithm, raw digest bytes, and when."
  @type hash_row :: %{algo: String.t(), digest: binary(), computed_at: DateTime.t()}

  @type t :: %{
          id: String.t(),
          definition_slug: String.t(),
          definition_version: pos_integer(),
          assurance: Assurance.level(),
          state: :complete | :withdrawn,
          subject_ref: String.t() | nil,
          operator_ref: String.t() | nil,
          device_ref: String.t() | nil,
          scope: binary() | nil,
          channel: String.t(),
          identity_method: String.t(),
          signer_role: String.t() | nil,
          submitted_at: DateTime.t(),
          received_at: DateTime.t(),
          supersedes_id: String.t() | nil,
          superseded_reason: String.t() | nil,
          dedup_key: String.t() | nil,
          signed_payload: binary() | nil,
          canon_version: String.t(),
          flow_version: String.t() | nil,
          path: [path_row()],
          answers: [answer_row()],
          ink: [ink_row()],
          hashes: [hash_row()]
        }

  @doc """
  Turns a record into rows, or says why it is not storable.

  Refuses a record with no id: `submissions.id` is the primary key and this
  library mints no identifiers, so an unidentified record has nothing to be
  stored under and nothing could ever reference it.

  ## Options

    * `:loaders` — host `EhSurveys.FieldType.Loader` modules, in order. Read to
      decide which questions keep their options as rows, and therefore which
      answers project a selection.
  """
  @spec to_rows(Submission.t(), Definition.t(), keyword()) ::
          {:ok, t()} | {:error, [Submission.error()]}
  def to_rows(submission, definition, opts \\ [])

  def to_rows(submission, %Definition{} = definition, opts) do
    loaders = Keyword.get(opts, :loaders, [])

    context = Submission.context(submission)
    superseded = superseded(submission)

    with :ok <- identified(submission),
         :ok <- flow_named(submission),
         {:ok, questions} <- pinned(submission, definition),
         {:ok, submitted_at} <-
           Normalize.moment(Submission.submitted_at(submission), :submitted_at),
         {:ok, received_at} <- Normalize.moment(Submission.received_at(submission), :received_at),
         {:ok, scope} <- encoded_scope(context.scope),
         {:ok, answers} <- answer_rows(submission, questions, loaders),
         {:ok, ink} <- ink_rows(submission),
         {:ok, hashes} <- hash_rows(submission, received_at) do
      {:ok,
       %{
         id: Submission.id(submission),
         definition_slug: Submission.definition_slug(submission),
         definition_version: Submission.definition_version(submission),
         assurance: Submission.assurance(submission),
         state: if(Submission.withdrawn?(submission), do: :withdrawn, else: :complete),
         subject_ref: context.subject_ref,
         operator_ref: context.operator_ref,
         device_ref: context.device_ref,
         scope: scope,
         channel: context.channel,
         identity_method: context.identity_method,
         signer_role: context.signer_role,
         submitted_at: submitted_at,
         received_at: received_at,
         supersedes_id: superseded.id,
         superseded_reason: superseded.reason,
         dedup_key: Submission.dedup_key(submission),
         signed_payload: Submission.bytes(submission),
         canon_version: Submission.versions(submission).canon,
         flow_version: Submission.versions(submission).flow,
         path: path_rows(submission),
         answers: answers,
         ink: ink,
         hashes: hashes
       }}
    end
  end

  def to_rows(_submission, _definition, _opts) do
    {:error, [definition: {"must be an %{struct}", [struct: Definition]}]}
  end

  @doc """
  Rebuilds a record from rows and the definition version it pinned.

  The question snapshot is rebuilt from the definition and the path rather than
  read from a table, and the record is then handed to
  `EhSurveys.Submission.load/1`, which re-encodes it and compares the result to
  the stored bytes. So a projection that has drifted from the bytes it was
  written beside is refused here rather than returned.

  ## Options

    * `:loaders` — host `EhSurveys.FieldType.Loader` modules, in order.
  """
  @spec from_rows(t(), Definition.t(), keyword()) ::
          {:ok, Submission.t()} | {:error, [Submission.error()]}
  def from_rows(rows, definition, opts \\ [])

  def from_rows(rows, %Definition{} = definition, _opts) when is_map(rows) do
    with :ok <- same_version(rows, definition),
         {:ok, assurance} <- Normalize.member(rows.assurance, Assurance.levels(), :assurance),
         {:ok, state} <- Normalize.member(rows.state, [:complete, :withdrawn], :state),
         {:ok, path} <- path_from_rows(rows.path),
         {:ok, submitted_at} <- Normalize.moment(rows.submitted_at, :submitted_at),
         {:ok, received_at} <- Normalize.moment(rows.received_at, :received_at),
         {:ok, scope} <- decoded_scope(rows.scope),
         {:ok, digest} <- digest_from_rows(rows.hashes) do
      Submission.load(%{
        id: rows.id,
        definition_slug: rows.definition_slug,
        definition_version: rows.definition_version,
        assurance: assurance,
        state: state,
        channel: rows.channel,
        identity_method: rows.identity_method,
        signer_role: rows.signer_role,
        subject_ref: rows.subject_ref,
        operator_ref: rows.operator_ref,
        device_ref: rows.device_ref,
        scope: scope,
        submitted_at: submitted_at,
        received_at: received_at,
        answers: Map.new(rows.answers, &{&1.question_key, &1.value}),
        path: path,
        ink:
          Map.new(
            rows.ink,
            &{&1.question_key, %{"h" => &1.h, "strokes" => &1.strokes, "w" => &1.w}}
          ),
        questions: snapshot(definition, path),
        signed_payload: rows.signed_payload,
        digest: digest,
        canon_version: rows.canon_version,
        flow_version: rows.flow_version,
        supersedes_id: rows.supersedes_id,
        superseded_reason: rows.superseded_reason,
        dedup_key: rows.dedup_key
      })
    end
  end

  def from_rows(_rows, _definition, _opts) do
    {:error, [definition: {"must be an %{struct}", [struct: Definition]}]}
  end

  @doc """
  The question snapshot `canon-v1` §6.5 puts in the payload, rebuilt from a
  definition and a path.

  Public because it is the one thing a record and a definition have to agree
  about, and both directions of this module compare against it.

  The per-question projection is `EhSurveys.Question.snapshot/1` and this
  assembles it over a path. It has to be that function and not a copy of it:
  this comparison is what `EhSurveys.Submission.load/1` uses to decide that
  stored rows still describe the record, and `EhSurveys.Delta` uses the same
  projection to decide whether two versions are the same question. Two
  implementations of `canon-v1` §6.5 would have to be wrong *together* to be
  noticed, so a drift between them would be invisible while making both
  answers wrong (ADR 0029).
  """
  @spec snapshot(Definition.t(), [Submission.step()]) :: map()
  def snapshot(%Definition{} = definition, path) do
    by_key = Map.new(definition.questions, &{&1.key, &1})

    for %{question: key} <- path, question = Map.get(by_key, key), into: %{} do
      {key, Question.snapshot(question)}
    end
  end

  # --- the pin ---------------------------------------------------------------

  defp flow_named(submission) do
    case Submission.versions(submission).flow do
      version when is_binary(version) and version != "" ->
        :ok

      _absent ->
        {:error,
         [
           flow_version:
             {"is absent, and a stored record names the specification its path " <>
                "was produced under at every level", []}
         ]}
    end
  end

  defp identified(submission) do
    case Submission.id(submission) do
      id when is_binary(id) and id != "" ->
        :ok

      _absent ->
        {:error, [id: {"is absent, and a stored record is identified by whatever stores it", []}]}
    end
  end

  defp pinned(submission, definition) do
    with :ok <- same_version(as_rows(submission), definition),
         :ok <- published(definition),
         :ok <- same_level(submission, definition) do
      expected = snapshot(definition, Submission.path(submission))

      if expected == Submission.questions(submission) do
        {:ok, definition.questions |> Map.new(&{&1.key, &1})}
      else
        {:error,
         [
           questions:
             {"do not match %{slug} v%{version}; a stored record's presentation is " <>
                "reconstructed from its pinned definition and its path",
              [slug: definition.slug, version: definition.version]}
         ]}
      end
    end
  end

  defp as_rows(submission) do
    %{
      definition_slug: Submission.definition_slug(submission),
      definition_version: Submission.definition_version(submission)
    }
  end

  defp same_version(rows, definition) do
    if rows.definition_slug == definition.slug and
         rows.definition_version == definition.version do
      :ok
    else
      {:error,
       [
         definition:
           {"is %{slug} v%{version}, and the record pinned %{pinned}",
            [
              slug: definition.slug,
              version: definition.version,
              pinned: "#{rows.definition_slug} v#{rows.definition_version}"
            ]}
       ]}
    end
  end

  defp published(%Definition{status: :published}), do: :ok

  defp published(%Definition{}) do
    {:error, [definition: {"must be published; a record is pinned to a frozen version", []}]}
  end

  defp same_level(submission, definition) do
    if Submission.assurance(submission) == definition.assurance do
      :ok
    else
      {:error,
       [
         assurance:
           {"is %{level}, and %{slug} v%{version} is %{declared}",
            [
              level: Submission.assurance(submission),
              slug: definition.slug,
              version: definition.version,
              declared: definition.assurance
            ]}
       ]}
    end
  end

  # --- children, out ---------------------------------------------------------

  defp path_rows(submission) do
    submission
    |> Submission.path()
    |> Enum.with_index()
    |> Enum.map(fn {step, position} ->
      %{
        position: position,
        question_key: step.question,
        edge_position: step.edge,
        outcome: step.outcome
      }
    end)
  end

  defp answer_rows(submission, questions, loaders) do
    submission
    |> Submission.answers()
    |> Enum.sort_by(&elem(&1, 0))
    |> Normalize.collect(fn {key, value} -> answer_row(key, value, questions, loaders) end)
  end

  # `Map.fetch!`, because `pinned/2` has just established that every answered
  # key on the path is a question of this definition: the reconstructed
  # snapshot and the record's own agreed. A miss here is a defect in this
  # module rather than a row somebody stored.
  defp answer_row(key, value, questions, loaders) do
    question = Map.fetch!(questions, key)

    {:ok,
     [
       %{
         question_key: key,
         question_type: Question.type_name(question),
         value: value,
         selections: selection_rows(value, question, loaders)
       }
     ]}
  end

  # A selection row references a declared option, so it is projected only where
  # the options are stored as rows for the foreign key to reach. A host type
  # keeping its options inside `questions.config` has nothing to reference and
  # its answer stays in `value` alone.
  defp selection_rows(value, question, loaders) do
    with {:ok, %{choice: _key}} <- Loader.option_keys(Question.type_name(question), loaders),
         values when is_list(values) <- FieldType.options(question.type),
         declared = Enum.map(values, & &1.value),
         selected when selected != [] <- selected(value, declared) do
      selected
      |> Enum.with_index()
      |> Enum.map(fn {option, position} -> %{position: position, option_value: option} end)
    else
      _none -> []
    end
  end

  defp selected(value, declared) when is_binary(value) do
    if value in declared, do: [value], else: []
  end

  defp selected(value, declared) when is_list(value) do
    if Enum.all?(value, &(is_binary(&1) and &1 in declared)), do: value, else: []
  end

  defp selected(_value, _declared), do: []

  defp ink_rows(submission) do
    submission
    |> Submission.ink()
    |> Enum.sort_by(&elem(&1, 0))
    |> Normalize.collect(fn {key, geometry} -> ink_row(key, geometry) end)
  end

  defp ink_row(key, %{"h" => h, "strokes" => strokes, "w" => w})
       when is_integer(h) and h > 0 and is_integer(w) and w > 0 and is_list(strokes) do
    {:ok, [%{question_key: key, strokes: strokes, w: w, h: h}]}
  end

  defp ink_row(key, _geometry) do
    {:error, [{key, {"is not the %{shape} of canon-v1 §6.7", [shape: "h, strokes, w"]}}]}
  end

  # `computed_at` is the moment the record was received, which is when the
  # digest was taken: `complete/2` encodes and digests in one step, server-side.
  # A digest whose hexadecimal half cannot be decoded is refused rather than
  # dropped — a sealed record silently stored without its digest row is exactly
  # the kind of quiet loss this schema exists to prevent.
  defp hash_rows(submission, received_at) do
    case Submission.digest(submission) do
      nil ->
        {:ok, []}

      tagged ->
        with {:ok, algorithm, hex} <- Integrity.split(tagged),
             {:ok, digest} <- Base.decode16(hex, case: :lower) do
          {:ok, [%{algo: algorithm, digest: digest, computed_at: received_at}]}
        else
          _unreadable ->
            {:error,
             [
               digest:
                 {"is %{digest}, and a stored digest is an algorithm and lowercase " <>
                    "hexadecimal", [digest: tagged]}
             ]}
        end
    end
  end

  # --- children, in ----------------------------------------------------------

  defp path_from_rows(rows) when is_list(rows) do
    rows
    |> Enum.sort_by(& &1.position)
    |> Normalize.collect(fn row ->
      with {:ok, outcome} <- Normalize.member(row.outcome, Outcome.outcomes(), row.question_key) do
        {:ok, [%{question: row.question_key, edge: row.edge_position, outcome: outcome}]}
      end
    end)
  end

  defp path_from_rows(_rows), do: {:error, [path: {"must be a list of stored rows", []}]}

  @typedoc """
  The columns a seal is built from: the identity, the level, the versions, the
  bytes and the hash rows. A subset of `t/0`, named so that a store reading only
  these can say so in a specification.
  """
  @type seal_rows :: %{
          id: String.t(),
          assurance: Assurance.level(),
          canon_version: String.t(),
          flow_version: String.t() | nil,
          signed_payload: binary() | nil,
          hashes: [hash_row()]
        }

  @doc """
  Builds the verification seal of a stored record.

  Here rather than in each store, because *which* hash row is the record's
  digest is a rule with a §7.5 reading in it — prefer one this release can
  compute, and never call an unknown algorithm corruption — and two
  implementations answering that separately is two places to get it wrong. It
  is the same rule `from_rows/3` applies, reached from the same function.

  A store reads six columns for this and no others: no answers, no path and no
  ink. `EhSurveys.Verification.Seal` says why the bytes are among them and how
  far they travel.
  """
  @spec to_seal(seal_rows()) :: {:ok, Seal.t()} | {:error, [Submission.error()]}
  def to_seal(rows) do
    with {:ok, assurance} <-
           Normalize.member(rows.assurance, Assurance.levels(), :assurance),
         {:ok, digest} <- digest_from_rows(rows.hashes) do
      {:ok,
       %Seal{
         id: rows.id,
         assurance: assurance,
         canon_version: rows.canon_version,
         flow_version: rows.flow_version,
         digest: digest,
         bytes: rows.signed_payload
       }}
    end
  end

  @typedoc """
  The columns a stamp candidate is built from: the identity, the moment, and
  the hash rows. The smallest subset in this module, because a stamp needs the
  digest and nothing else.
  """
  @type candidate_rows :: %{
          id: String.t(),
          submitted_at: DateTime.t() | nil,
          hashes: [hash_row()]
        }

  @doc """
  Builds one `EhSurveys.Timestamp.Candidate` — a record that is owed a token.

  Here for the reason `to_seal/1` is here: *which* hash row is the record's
  digest is a `canon-v1` §7.5 rule with a reading in it, and two store
  implementations answering that separately is two places to get it wrong. A
  stamp taken over the wrong one of a record's digests would be a token binding
  to bytes nobody asked about.

  A candidate with no digest is an error rather than a candidate: a record at
  `:timestamped` has canonical bytes by definition, so a row that reaches here
  without a hash is a store that has lost one.
  """
  @spec to_candidate(candidate_rows()) :: {:ok, Candidate.t()} | {:error, [Submission.error()]}
  def to_candidate(rows) do
    case digest_from_rows(rows.hashes) do
      {:ok, nil} ->
        {:error, [digest: {"is stored with no digest bytes", []}]}

      {:ok, digest} ->
        {:ok, %Candidate{id: rows.id, digest: digest, submitted_at: rows.submitted_at}}

      {:error, errors} ->
        {:error, errors}
    end
  end

  @typedoc """
  The columns a page row is built from: the record's own, plus the id of the
  successor that supersedes it, which is a fact about another row.

  A subset of `t/0` with the children and the bytes left out, named so that a
  store reading only these can say so in a specification —
  `EhSurveys.Results.Summary` says why no byte is among them.
  """
  @type summary_rows :: %{
          id: String.t(),
          definition_slug: String.t(),
          definition_version: pos_integer(),
          assurance: Assurance.level() | String.t(),
          state: :complete | :withdrawn | String.t(),
          channel: String.t(),
          identity_method: String.t(),
          signer_role: String.t() | nil,
          subject_ref: String.t() | nil,
          operator_ref: String.t() | nil,
          device_ref: String.t() | nil,
          scope: binary() | nil,
          submitted_at: DateTime.t(),
          received_at: DateTime.t() | nil,
          canon_version: String.t(),
          flow_version: String.t() | nil,
          supersedes_id: String.t() | nil,
          superseded_reason: String.t() | nil,
          superseded_by: String.t() | nil
        }

  @doc """
  Builds one page row of a read.

  Here rather than in each store for the reason `to_seal/1` is: the scope has
  to be decoded, the level and the state have to become the atoms the library
  uses, and an implementation that did its own would be a second answer to
  what a stored row means. A row that will not decode is a validation error
  and never an exception (`EhSurveys.Store`).

  The record's projection is **not** rebuilt: no answers, no path, no pinned
  question snapshot and no canonical bytes. `EhSurveys.Results.Summary` says
  why, and `from_rows/3` is the read that does rebuild one.
  """
  @spec to_summary(summary_rows()) :: {:ok, Summary.t()} | {:error, [Submission.error()]}
  def to_summary(rows) do
    with {:ok, assurance} <- Normalize.member(rows.assurance, Assurance.levels(), :assurance),
         {:ok, state} <- Normalize.member(rows.state, [:complete, :withdrawn], :state),
         {:ok, scope} <- decoded_scope(rows.scope),
         {:ok, submitted_at} <- Normalize.moment(rows.submitted_at, :submitted_at),
         {:ok, received_at} <- Normalize.moment(rows.received_at, :received_at) do
      {:ok,
       %Summary{
         id: rows.id,
         definition_slug: rows.definition_slug,
         definition_version: rows.definition_version,
         assurance: assurance,
         state: state,
         channel: rows.channel,
         identity_method: rows.identity_method,
         signer_role: rows.signer_role,
         subject_ref: rows.subject_ref,
         operator_ref: rows.operator_ref,
         device_ref: rows.device_ref,
         scope: scope,
         submitted_at: submitted_at,
         received_at: received_at,
         canon_version: rows.canon_version,
         flow_version: rows.flow_version,
         supersedes_id: rows.supersedes_id,
         superseded_reason: rows.superseded_reason,
         superseded_by: rows.superseded_by
       }}
    end
  end

  @typedoc """
  The columns one answer row of a read is built from: the answer's own, and the
  four the record it belongs to contributes.
  """
  @type answer_rows :: %{
          submission_id: String.t(),
          definition_slug: String.t(),
          definition_version: pos_integer(),
          state: :complete | :withdrawn | String.t(),
          question_key: String.t(),
          question_type: String.t(),
          value: term(),
          submitted_at: DateTime.t(),
          superseded_by: String.t() | nil
        }

  @doc """
  Builds one answer row of a read.

  The value is handed back as it is stored, and deliberately not cast through
  the field type: `answers.value` is one of the five permitted `jsonb` columns
  precisely because answer values are heterogeneous (design §2.4), and a read
  that put every value through a type would need the definition of every
  version on the page to do it. `question_type` is on the row so a reader
  knows what it is holding.
  """
  @spec to_answer(answer_rows()) :: {:ok, Answer.t()} | {:error, [Submission.error()]}
  def to_answer(rows) do
    with {:ok, state} <- Normalize.member(rows.state, [:complete, :withdrawn], :state),
         {:ok, submitted_at} <- Normalize.moment(rows.submitted_at, :submitted_at) do
      {:ok,
       %Answer{
         submission_id: rows.submission_id,
         definition_slug: rows.definition_slug,
         definition_version: rows.definition_version,
         state: state,
         question_key: rows.question_key,
         question_type: rows.question_type,
         value: rows.value,
         submitted_at: submitted_at,
         superseded_by: rows.superseded_by
       }}
    end
  end

  # §7.5 and §8.1: a record names the algorithm it was written with, and a
  # release meeting one it cannot compute must say so rather than call the
  # record broken. Where several rows digest the same bytes, one this version
  # can actually verify is chosen, so that answer is as informative as possible.
  defp digest_from_rows([]), do: {:ok, nil}

  defp digest_from_rows(rows) when is_list(rows) do
    computable = Enum.filter(rows, &(&1.algo in Integrity.algorithms()))
    preferred = Enum.find(computable, &(&1.algo == Integrity.algorithm()))

    case preferred || List.first(computable) || Enum.min_by(rows, & &1.algo) do
      %{algo: algorithm, digest: digest} when is_binary(digest) and digest != "" ->
        {:ok, algorithm <> ":" <> Base.encode16(digest, case: :lower)}

      _malformed ->
        {:error, [digest: {"is stored with no digest bytes", []}]}
    end
  end

  defp digest_from_rows(_rows), do: {:error, [hashes: {"must be a list of stored rows", []}]}

  defp superseded(submission) do
    case Submission.supersedes(submission) do
      nil -> %{id: nil, reason: nil}
      {id, reason} -> %{id: id, reason: reason}
    end
  end

  # --- scope -----------------------------------------------------------------

  defp encoded_scope(scope) do
    case Scope.encode(scope) do
      {:ok, encoded} -> {:ok, encoded}
      {:error, error} -> {:error, [scope: error]}
    end
  end

  defp decoded_scope(encoded) do
    case Scope.decode(encoded) do
      {:ok, scope} -> {:ok, scope}
      {:error, error} -> {:error, [scope: error]}
    end
  end
end
