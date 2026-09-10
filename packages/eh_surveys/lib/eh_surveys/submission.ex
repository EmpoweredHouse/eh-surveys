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

  `t/0` is `@opaque`, and `complete/2`, `correct/3` and `load/1` are the only
  ways a record comes into existence. Every field the first two carry is either
  copied from a published definition, taken from a draft, or supplied as an
  option that is validated first. A hand-built struct would be a record with a
  digest over bytes nobody encoded.

  `load/1` is the third way and it is the store's: a record that was written to
  rows is rebuilt from them, and rebuilding **re-encodes** and compares. That
  is what keeps a projection from becoming a second, disagreeing source of
  truth (`canon-v1` §10.3) — a reconstruction that has drifted is refused at
  the moment it is read rather than believed.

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
  alias EhSurveys.FieldType.Loader
  alias EhSurveys.Grant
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
    :dedup_key,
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
            dedup_key: String.t() | nil,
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
    * `:grant` — the `EhSurveys.Grant` the fill was authorised with. Supplies
      `identity_method` and the slot the record occupies, and is checked
      against the attribution the draft was opened with. Attribution is
      supplied once, at draft open (`docs/design.md` §3); passing the grant
      here is how the rest of it arrives without the host restating it.
    * `:identity_method` — how the host identified the respondent. Required
      unless `:grant` supplies it, with no default at any level, because a
      library cannot supply a process but it can refuse to let the field be
      forgotten.
    * `:signer_role` — the capacity the respondent acted in. Required from
      `:signed` up, with no default, for the reason `identity_method` is: the
      library cannot supply it and can refuse to let it be forgotten. Optional
      below, where `nil` is a legitimate value.
    * `:ink` — captured geometry, keyed by question key. Defaults to `%{}`;
      populated in `M12`.
    * `:submitted_at`, `:received_at` — default to now, in UTC.
    * `:id` — an opaque reference from whatever stores the record.
    * `:flow_version` — the flow specification the path was produced under.
      Required from `:sealed` up: §6.3 puts it in the payload so a reader
      holding only the bytes can render them without consulting any table, and
      §11.3 obliges an implementation to apply the version the record names.
      Optional at `:plain`, which produces no bytes — though an
      `EhSurveys.Store` asks for it there too, since a stored path with no
      bytes has nowhere else to say what produced it.
  """
  @spec complete(Draft.t(), keyword()) :: {:ok, t()} | {:error, [error()]}
  def complete(%Draft{} = draft, opts) do
    with {:ok, definition} <- take_definition(draft, opts),
         {:ok, grant} <- take_grant(draft, definition, opts),
         {:ok, path} <- take_path(draft, opts),
         {:ok, strings} <- take_strings(definition, grant, opts),
         {:ok, flow_version} <- take_flow_version(definition, opts),
         {:ok, answers} <- prune(draft, path),
         {:ok, ink} <- take_ink(opts) do
      build(draft, definition, path, answers, ink, strings, flow_version, grant, opts)
    end
  end

  @doc """
  Corrects a record by superseding it with a new one.

  The record being corrected is not touched and keeps verifying. Takes the same
  options as `complete/2`, plus a required `:reason` — because a correction
  whose ground is not recorded is indistinguishable from a contradiction.

  **A correction occupies no slot.** Where a grant says `one_per: :subject`,
  the record being corrected already holds that subject's one place, and a
  chain is one response rather than two. So the successor's `dedup_key` is
  `nil` whatever the grant says — which is also what makes a correction
  storable at all, since a successor carrying the same key would collide with
  its own predecessor.
  """
  @spec correct(t(), Draft.t(), keyword()) :: {:ok, t()} | {:error, [error()]}
  def correct(%__MODULE__{} = previous, %Draft{} = draft, opts) do
    with {:ok, reason} <- take_reason(opts),
         :ok <- identified(previous),
         :ok <- same_document(previous, draft),
         {:ok, corrected} <- complete(draft, opts) do
      {:ok, %{corrected | supersedes_id: previous.id, superseded_reason: reason, dedup_key: nil}}
    end
  end

  @doc """
  Rebuilds a stored record, and refuses one the rows no longer describe.

  This is how an `EhSurveys.Store` returns a record: the normalised rows are
  turned back into the members of `t/0` and handed here, and this function
  decides whether what came back is the record that was written.

  Three things are checked, and the third is the one that matters:

    * the projection still satisfies the biconditionals of §6.4.2, §6.6.3 and
      §6.6.4 — every answer is a key answered on the path whose type solicits a
      value, every such key has an answer, and `ink` holds exactly the answered
      signatures. A row set can violate these; a record cannot. Deciding that
      needs each answered key's type, so a snapshot carrying something that is
      not a type name is refused before the biconditionals are asked about it.
    * `:plain` carries no bytes and no digest, and anything above it carries
      both. A sealed record whose bytes went missing is not a `:plain` record.
    * from `:sealed` up the payload is **encoded again** from the rebuilt
      members and compared to the stored bytes, and the stored digest is
      verified against those bytes. Both have to hold: equal bytes with a
      digest that does not match them means the digest row is wrong, and
      matching digest over bytes that the projection no longer reproduces means
      the projection is.

  A record naming an algorithm this version cannot compute loads. §7.5 makes
  adding one additive and §8.1 makes a record name its own, so an older release
  meeting a newer algorithm can say "this cannot be checked here" — which is
  what `verify/1` then answers — and must not say "this record is broken".

  A record naming a **canon version** this release cannot encode loads for the
  same reason, and is not re-encoded: comparing `canon-v2` bytes with what the
  `canon-v1` encoder produces would report a record that is fine as a
  disagreement. `EhSurveys.Canonical.encodable?/1` decides, its digest is still
  checked against its stored bytes, and `EhSurveys.Verification` is where the
  unanswered half is reported as `:not_checked` rather than lost.

  The comparison direction is deliberate. §8.2 forbids verifying a record
  against a reconstruction, and nothing here does: the digest is verified
  against the **stored** bytes. The re-encoding is a second, separate question
  — whether the queryable rows still say what the bytes say — and answering it
  at load time is the only moment anybody would notice.

  Raises `ArgumentError` when a member is missing altogether, and `KeyError`
  for a member that is not one of `t/0`'s: those are a defect in the store
  calling it rather than data it read. Everything a stored row can get wrong is
  an error tuple.
  """
  @spec load(map()) :: {:ok, t()} | {:error, [error()]}
  def load(attrs) when is_map(attrs) do
    submission = struct!(__MODULE__, attrs)

    with :ok <- loaded_enums(submission),
         :ok <- loaded_projection(submission),
         :ok <- loaded_bytes(submission) do
      {:ok, submission}
    end
  end

  defp loaded_enums(%__MODULE__{} = submission) do
    errors =
      Enum.concat([
        if(Assurance.level?(submission.assurance),
          do: [],
          else: [
            assurance:
              {"is %{level}, which is not one of %{levels}",
               [level: submission.assurance, levels: Assurance.levels()]}
          ]
        ),
        if(submission.state in [:complete, :withdrawn],
          do: [],
          else: [state: {"is %{state}, which is not a recorded state", [state: submission.state]}]
        ),
        # `withdraw/1` refuses a sealed record, so a stored one means either a
        # write that went around this module or a level that was edited after
        # the fact. Either way the row is not a record this module produced.
        dedup(submission),
        if(submission.state == :withdrawn and submission.assurance != :plain,
          do: [
            state:
              {"is withdrawn at %{level}, and only a %{plain} record is withdrawn in place",
               [level: submission.assurance, plain: :plain]}
          ],
          else: []
        )
      ])

    if errors == [], do: :ok, else: {:error, errors}
  end

  # A correction occupies no slot, because the record it supersedes holds it —
  # so a stored successor carrying one is a row that could not have been
  # written by `correct/3` and would collide with its own predecessor.
  defp dedup(%__MODULE__{supersedes_id: nil, dedup_key: key})
       when is_nil(key) or (is_binary(key) and key != ""),
       do: []

  defp dedup(%__MODULE__{supersedes_id: nil, dedup_key: key}) do
    [dedup_key: {"is %{given}, and a slot is an opaque key or absent", [given: inspect(key)]}]
  end

  defp dedup(%__MODULE__{dedup_key: nil}), do: []

  defp dedup(%__MODULE__{}) do
    [
      dedup_key:
        {"is present on a correction, and the record it supersedes already holds that slot", []}
    ]
  end

  # §6.4.2, §6.6.3 and §6.6.4 are biconditionals, so both directions are
  # checked. The encoder enforces them for a sealed record too, but a `:plain`
  # record has no bytes to encode and would otherwise be loaded unchecked —
  # and it is `:plain` records that a host is most likely to have written by
  # hand before its store existed.
  defp loaded_projection(%__MODULE__{} = submission) do
    with {:ok, steps} <- loaded_path(submission) do
      expected_answers = for {key, type} <- steps, Loader.solicits_value?(type), do: key
      expected_ink = for {key, "signature"} <- steps, do: key

      errors =
        member_errors(:answers, Map.keys(submission.answers), expected_answers) ++
          member_errors(:ink, Map.keys(submission.ink), expected_ink)

      if errors == [], do: :ok, else: {:error, errors}
    end
  end

  defp loaded_path(%__MODULE__{} = submission) do
    errors =
      Enum.flat_map(submission.path, fn
        %{question: key, edge: edge, outcome: outcome} ->
          cond do
            not is_map_key(submission.questions, key) ->
              [{key, {"is on the path and carries no question text", []}}]

            not (is_integer(edge) and edge >= 0) ->
              [{key, {"has edge %{edge}, and an edge is a non-negative ordinal", [edge: edge]}}]

            not Outcome.outcome?(outcome) ->
              [{key, {"has outcome %{outcome}, which is not one of the four", [outcome: outcome]}}]

            true ->
              []
          end

        step ->
          [
            {:path,
             {"a step is %{shape}, and %{given} is not", [shape: "step/0", given: inspect(step)]}}
          ]
      end) ++ repeated_keys(submission.path)

    if errors == [] do
      answered =
        for %{question: key, outcome: :answered} <- submission.path,
            do: {key, Map.fetch!(submission.questions, key)["type"]}

      typed(answered)
    else
      {:error, errors}
    end
  end

  # A snapshot's `type` decides whether the key belongs in `answers` and in
  # `ink`, so a stored one that is not a name cannot be read past — and it is a
  # row a store could hand over, which means an error rather than a
  # `FunctionClauseError` out of the registry that was asked about it.
  defp typed(answered) do
    case Enum.reject(answered, fn {_key, type} -> is_binary(type) end) do
      [] ->
        {:ok, answered}

      untyped ->
        {:error,
         for {key, type} <- untyped do
           {key,
            {"carries %{type} as its type, and a stored type is a name", [type: inspect(type)]}}
         end}
    end
  end

  defp member_errors(member, actual, expected) do
    Enum.concat([
      for key <- Enum.sort(actual -- expected) do
        {key, {"is in %{member} and is not answered on the path", [member: member]}}
      end,
      for key <- Enum.sort(expected -- actual) do
        {key, {"is answered on the path and is absent from %{member}", [member: member]}}
      end
    ])
  end

  defp loaded_bytes(%__MODULE__{assurance: :plain} = submission) do
    errors =
      Enum.concat([
        if(is_nil(submission.signed_payload),
          do: [],
          else: [signed_payload: {"is present, and a %{plain} record has none", [plain: :plain]}]
        ),
        if(is_nil(submission.digest),
          do: [],
          else: [digest: {"is present, and a %{plain} record has none", [plain: :plain]}]
        )
      ])

    if errors == [], do: :ok, else: {:error, errors}
  end

  defp loaded_bytes(%__MODULE__{} = submission) do
    cond do
      is_nil(submission.signed_payload) or is_nil(submission.digest) ->
        {:error,
         [
           signed_payload:
             {"a %{level} record carries canonical bytes and a digest, and this one is missing one",
              [level: submission.assurance]}
         ]}

      true ->
        reencoded(submission)
    end
  end

  # A record naming a canon version this release cannot encode is **not**
  # re-encoded: doing it with the `canon-v1` encoder would produce different
  # bytes and report a record that is fine as a disagreement, during exactly
  # the upgrade when nobody needs that. The digest is still verified against
  # the stored bytes, which needs no encoder — §7.5's reading of an unknown
  # algorithm, applied to the version (`EhSurveys.Canonical`).
  defp reencoded(%__MODULE__{} = submission) do
    if Canonical.encodable?(submission.canon_version) do
      compared(submission)
    else
      digest_readable(submission)
    end
  end

  defp compared(%__MODULE__{} = submission) do
    bytes = submission |> payload() |> Canonical.V1.encode_payload() |> IO.iodata_to_binary()

    if bytes == submission.signed_payload do
      digest_readable(submission)
    else
      {:error,
       [
         signed_payload:
           {"does not match the bytes the stored rows encode to; the projection " <>
              "and the record disagree", []}
       ]}
    end
  rescue
    # The **clause**, not the encoder's message. `complete/2` carries the whole
    # message because the caller just supplied the values it names; this is the
    # read path, where the values are somebody's stored answers and the reader
    # is not the person who wrote them — and `EhSurveys.Verification` reports
    # this error onward to an operator and a `mix` command. §2.4 rejections
    # interpolate the offending value, so passing the message on here is how an
    # answer reaches a terminal. The clause and the record's id are what a
    # reader needs, and the answer is one authorised read away.
    error in Canonical.Error ->
      {:error,
       [
         payload:
           {"cannot be encoded under canon-v1 §%{clause}, so the stored rows cannot be " <>
              "compared with the bytes", [clause: error.clause]}
       ]}
  end

  defp digest_readable(%__MODULE__{} = submission) do
    case verify(submission) do
      :ok -> :ok
      {:error, :unknown_algorithm} -> :ok
      _mismatch -> {:error, [digest: {"does not verify against the stored bytes", []}]}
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
  The circumstances of the fill: the medium it was presented through, how the
  host identified the respondent, the capacity they signed in, and the opaque
  host references the record carries.

  One function rather than seven, because nothing reads one of these alone: a
  store writes them together, and a reader rendering a record shows them
  together. They are read through a function because `t/0` is opaque.

  `channel` and `identity_method` are never null (`canon-v1` §6.2.1); the rest
  may be. `scope` is host metadata this library never interprets.
  """
  @spec context(t()) :: %{
          channel: String.t(),
          identity_method: String.t(),
          signer_role: String.t() | nil,
          subject_ref: String.t() | nil,
          operator_ref: String.t() | nil,
          device_ref: String.t() | nil,
          scope: map() | nil
        }
  def context(%__MODULE__{} = submission) do
    Map.take(submission, [
      :channel,
      :identity_method,
      :signer_role,
      :subject_ref,
      :operator_ref,
      :device_ref,
      :scope
    ])
  end

  @doc """
  What the respondent was shown, keyed by question key: the §6.5 snapshot, with
  the gate, hint, label, options and type as the payload spells them.

  It is inside the record rather than looked up, because §6.5.1 makes the
  record self-sufficient. A reader rendering a six-year-old record needs no
  definition table.
  """
  @spec questions(t()) :: map()
  def questions(%__MODULE__{} = submission), do: submission.questions

  @doc """
  The slot this record occupies, or `nil` for one that occupies none.

  `EhSurveys.Grant`'s `one_per` decides it and `EhSurveys.Store` constrains it.
  It is not in the payload: which of a host's respondents a record is
  deduplicated against is a fact about storage rather than about what was
  answered, and `canon-v1` §6.1 is exhaustive.
  """
  @spec dedup_key(t()) :: String.t() | nil
  def dedup_key(%__MODULE__{} = submission), do: submission.dedup_key

  @doc """
  The captured signature geometry, keyed by question key, in the §6.7 shape.
  `%{}` when nothing was signed (§6.7.5).
  """
  @spec ink(t()) :: map()
  def ink(%__MODULE__{} = submission), do: submission.ink

  @doc """
  The specification versions this record was produced under: `canon-v1` and,
  from `:sealed` up, the flow version the path was produced under (§6.3).

  `flow` is `nil` at `:plain`, which has no bytes to be self-describing about.
  """
  @spec versions(t()) :: %{canon: String.t(), flow: String.t() | nil}
  def versions(%__MODULE__{} = submission) do
    %{canon: submission.canon_version, flow: submission.flow_version}
  end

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

  defp build(draft, definition, path, answers, ink, strings, flow_version, grant, opts) do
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
        path: Enum.map(path, &plain_step/1),
        ink: ink,
        questions: questions,
        canon_version: Canonical.V1.canon_version(),
        flow_version: flow_version,
        dedup_key: grant && Grant.dedup_key(grant)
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

  # A traversal hands over `EhSurveys.Flow.Step` structs and a store hands over
  # plain maps, and `step/0` is both. They are flattened to the documented map
  # here so that a record is the same record however it arrived — otherwise a
  # freshly completed record and the same record read back out of a store are
  # unequal for a reason that is about neither of them.
  defp plain_step(%{question: question, edge: edge, outcome: outcome}) do
    %{question: question, edge: edge, outcome: outcome}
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

  # A grant is optional here and required by anything that enforces a slot. The
  # check is not a second authorisation: it is that the grant completing a fill
  # is the grant that opened it, because a record attributed to one subject and
  # deduplicated against another is a record that occupies somebody else's
  # place.
  defp take_grant(draft, definition, opts) do
    case Keyword.get(opts, :grant) do
      nil ->
        {:ok, nil}

      %Grant{} = grant ->
        with :ok <- valid_grant(grant),
             :ok <- granted_attribution(draft, grant),
             :ok <- Grant.check(grant, definition) do
          {:ok, grant}
        end

      _other ->
        {:error, [grant: {"must be an %{struct}, or absent", [struct: Grant]}]}
    end
  end

  # A struct can be assembled by hand, and the one that matters here is
  # `one_per: :subject` with no subject: it produces no slot, so the constraint
  # would not apply and the host would believe one response per person was
  # being enforced. `EhSurveys.Access` checks what an adapter returns for the
  # same reason; a grant arriving through the front door has been checked
  # twice and one arriving any other way at least once.
  defp valid_grant(grant) do
    case Grant.errors(grant) do
      [] -> :ok
      errors -> {:error, errors}
    end
  end

  defp granted_attribution(draft, grant) do
    mismatched =
      for {field, given} <- Grant.attribution(grant),
          Map.fetch!(draft, field) != given do
        {field,
         {"is %{given} on the grant and %{opened} on the draft it is completing",
          [given: inspect(given), opened: inspect(Map.fetch!(draft, field))]}}
      end

    if mismatched == [], do: :ok, else: {:error, mismatched}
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

  defp take_strings(%Definition{assurance: assurance}, grant, opts) do
    channel = Keyword.get(opts, :channel)
    identity_method = identity_method(grant, opts)
    signer_role = Keyword.get(opts, :signer_role)

    errors =
      required_string(:channel, channel) ++
        required_string(:identity_method, identity_method) ++
        signer_role_errors(assurance, signer_role)

    if errors == [] do
      {:ok, %{channel: channel, identity_method: identity_method, signer_role: signer_role}}
    else
      {:error, errors}
    end
  end

  # The grant is the authorisation, so its identity method wins over an option
  # that disagrees with it — but a caller passing both is a caller who thinks
  # one of them is being used, and only one is. Refusing is cheaper than
  # picking.
  defp identity_method(nil, opts), do: Keyword.get(opts, :identity_method)

  defp identity_method(%Grant{} = grant, opts) do
    granted = grant.identity_method

    case Keyword.fetch(opts, :identity_method) do
      :error -> granted
      {:ok, ^granted} -> granted
      {:ok, _other} -> :conflicting
    end
  end

  defp required_string(:identity_method = field, :conflicting) do
    [
      {field,
       {"was given both by %{option} and by the grant, and they disagree; " <>
          "the grant is the authorisation", [option: ":identity_method"]}}
    ]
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

  # `docs/design.md` §1.2: `:signed` requires a `signer_role`, for the reason
  # §1.1 gives for `identity_method` — a library cannot supply the fact, but it
  # can refuse to let the field be forgotten.
  #
  # Required whatever the route did, including on a fill that declined and
  # terminated before the signature. The capacity somebody is acting in —
  # patient, guardian, witness — is known when the fill opens rather than when
  # the pen touches the screen, and dropping the requirement on exactly the
  # routes that end in a refusal would drop it where it is worth most: a record
  # saying the guardian declined says more than one saying somebody did.
  #
  # A value that was given wrongly is not a value that was forgotten, and the
  # two get different messages: below `:signed` the second case is all there
  # is, and a level that says "is required" over a supplied `123` would send
  # the caller looking for a missing option.
  defp signer_role_errors(assurance, signer_role) do
    cond do
      not (Assurance.level?(assurance) and Assurance.satisfies?(assurance, :signed)) ->
        optional_string(:signer_role, signer_role)

      is_binary(signer_role) and signer_role != "" ->
        []

      is_nil(signer_role) ->
        [
          signer_role:
            {"is required from %{level} up: %{level} records the capacity somebody " <>
               "acted in, and no default can be supplied for it", [level: :signed]}
        ]

      true ->
        [
          signer_role:
            {"must be text: %{level} records the capacity somebody acted in", [level: :signed]}
        ]
    end
  end

  # §6.3 and §11.3: the flow version is inside the payload so the bytes are
  # self-describing. `""` would name no specification, so it is refused rather
  # than defaulted. At `:plain` there are no bytes and nothing to name, so it
  # is optional — but a value given there is still checked, because the option
  # reaches the record either way and an unchecked one would be a member of a
  # record that nobody validated.
  defp take_flow_version(%Definition{assurance: :plain}, opts) do
    case Keyword.get(opts, :flow_version) do
      nil ->
        {:ok, nil}

      version when is_binary(version) and version != "" ->
        {:ok, version}

      _other ->
        {:error,
         [
           flow_version:
             {"must name the specification the path was produced under, or be absent", []}
         ]}
    end
  end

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
