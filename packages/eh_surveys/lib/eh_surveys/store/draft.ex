defmodule EhSurveys.Store.Draft do
  @moduledoc """
  A fill in progress as one row, and back again.

  `docs/design.md` §2.4 puts a draft's answers and outcomes in `drafts.state` —
  the one place a whole document legitimately lives in `jsonb`, because that
  state is written on nearly every interaction, is never queried across rows,
  and becomes ordinary columns at completion. Everything a sweep or an operator
  queries is a column beside it, `expires_at` above all.

  ## The state is tagged, and the answers are re-cast

  `state` carries `"v"`, so a shape this version does not know is refused
  rather than half-read. Inside it, an answer is written in the form its field
  type **casts back to itself**: a `date` is `"2026-09-07"` and a `time` is
  `"09:05"`, because a `Date` struct is not something `jsonb` holds. Reading
  puts every answer back through `EhSurveys.Question.cast/2`, so a draft comes
  back holding exactly the values it held — and a stored answer the published
  definition would no longer accept is refused instead of resumed.

  ## `ink` is written, and its absence means none

  A signature drawn halfway through a fill is work the draft keeps, so `state`
  carries `"ink"` in the `canon-v1` §6.7 shape beside the answers. It is read
  as **optional**: a state written before this member existed has no ink rather
  than an unreadable shape, which is the additive rule the schema follows
  everywhere else. Reading puts each capture back through `EhSurveys.Ink`, so
  geometry a record would refuse cannot be resumed into one.

  A field type whose cast value is neither a `Date`, a `Time`, nor something
  `jsonb` carries directly cannot be held in a draft, and saying so at the
  write is better than discovering it when somebody tries to resume.

  ## Questions are reloaded, never stored

  `EhSurveys.Draft` says why: the questions belong to the published definition,
  which cannot change, so a resumed draft reloads them rather than trusting a
  copy. `from_row/3` therefore takes the definition, and `to_row/2` writes no
  question text at all.

  ## `lock_version` belongs to the store

  It is in the row because it is a column, but a `EhSurveys.DraftStore` decides
  what the next value is — that is the whole mechanism by which a stale write
  is refused. `to_row/2` passes through whatever the draft carries, and `nil`
  means a draft that has never been stored.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.Ink
  alias EhSurveys.Outcome
  alias EhSurveys.Question
  alias EhSurveys.Store.Normalize
  alias EhSurveys.Store.Scope

  @version 1

  @type t :: %{
          id: String.t() | nil,
          definition_slug: String.t(),
          definition_version: pos_integer(),
          subject_ref: String.t() | nil,
          operator_ref: String.t() | nil,
          device_ref: String.t() | nil,
          scope: binary() | nil,
          state: map(),
          lock_version: pos_integer() | nil,
          started_at: DateTime.t(),
          updated_at: DateTime.t(),
          expires_at: DateTime.t()
        }

  @doc """
  The `state` shape version this module writes.

  ## Examples

      iex> EhSurveys.Store.Draft.state_version()
      1

  """
  @spec state_version() :: pos_integer()
  def state_version, do: @version

  @doc "Turns a draft into a row, or says why it is not storable."
  @spec to_row(Draft.t(), keyword()) :: {:ok, t()} | {:error, [Draft.error()]}
  def to_row(draft, opts \\ [])

  def to_row(%Draft{} = draft, _opts) do
    with {:ok, answers} <- state_answers(draft),
         {:ok, outcomes} <- state_outcomes(draft),
         {:ok, ink} <- state_ink(draft),
         {:ok, scope} <- encoded_scope(draft.scope),
         {:ok, started_at} <- Normalize.moment(draft.started_at, :started_at),
         {:ok, updated_at} <- Normalize.moment(draft.updated_at, :updated_at),
         {:ok, expires_at} <- Normalize.moment(draft.expires_at, :expires_at) do
      {:ok,
       %{
         id: draft.id,
         definition_slug: draft.definition_slug,
         definition_version: draft.definition_version,
         subject_ref: draft.subject_ref,
         operator_ref: draft.operator_ref,
         device_ref: draft.device_ref,
         scope: scope,
         state: %{"v" => @version, "answers" => answers, "outcomes" => outcomes, "ink" => ink},
         lock_version: draft.lock_version,
         started_at: started_at,
         updated_at: updated_at,
         expires_at: expires_at
       }}
    end
  end

  @doc """
  Rebuilds a draft from its row and the published definition it was opened
  against.

  ## Options

    * `:loaders` — unused here and accepted for symmetry with the other row
      mappers: a draft stores no field configuration, so nothing needs loading.
  """
  @spec from_row(t(), Definition.t(), keyword()) :: {:ok, Draft.t()} | {:error, [Draft.error()]}
  def from_row(row, definition, opts \\ [])

  def from_row(row, %Definition{} = definition, _opts) when is_map(row) do
    with :ok <- same_version(row, definition),
         {:ok, state} <- state(row),
         {:ok, started_at} <- Normalize.moment(row.started_at, :started_at),
         {:ok, updated_at} <- Normalize.moment(row.updated_at, :updated_at),
         {:ok, expires_at} <- Normalize.moment(row.expires_at, :expires_at),
         {:ok, scope} <- decoded_scope(row.scope),
         {:ok, draft} <-
           Draft.new(%{
             id: row.id,
             lock_version: row.lock_version,
             definition: definition,
             questions: definition.questions,
             expires_at: expires_at,
             started_at: started_at,
             subject_ref: row.subject_ref,
             operator_ref: row.operator_ref,
             device_ref: row.device_ref,
             scope: scope
           }),
         {:ok, answers} <- cast_answers(draft, state["answers"]),
         {:ok, outcomes} <- cast_outcomes(draft, state["outcomes"]),
         {:ok, ink} <- cast_ink(draft, state["ink"]) do
      {:ok, %{draft | answers: answers, outcomes: outcomes, ink: ink, updated_at: updated_at}}
    end
  end

  def from_row(_row, _definition, _opts) do
    {:error, [definition: {"must be an %{struct}", [struct: Definition]}]}
  end

  defp same_version(row, definition) do
    if row.definition_slug == definition.slug and
         row.definition_version == definition.version do
      :ok
    else
      {:error,
       [
         definition:
           {"is %{slug} v%{version}, and the draft was opened against %{pinned}",
            [
              slug: definition.slug,
              version: definition.version,
              pinned: "#{row.definition_slug} v#{row.definition_version}"
            ]}
       ]}
    end
  end

  defp state(row) do
    case row.state do
      %{"v" => @version, "answers" => answers, "outcomes" => outcomes} = state
      when is_map(answers) and is_map(outcomes) ->
        state_ink_member(state, answers, outcomes)

      %{"v" => version} ->
        {:error,
         [
           state:
             {"was written in shape %{version}, and this version reads %{reads}",
              [version: version, reads: @version]}
         ]}

      _other ->
        {:error, [state: {"is not a stored draft state", []}]}
    end
  end

  # `"ink"` is optional on the way in and always written on the way out: a state
  # from before the member existed reads as no ink, and one carrying something
  # that is not a map of captures is refused rather than silently dropped.
  defp state_ink_member(state, answers, outcomes) do
    case Map.get(state, "ink", %{}) do
      ink when is_map(ink) ->
        {:ok, %{"answers" => answers, "outcomes" => outcomes, "ink" => ink}}

      _other ->
        {:error, [state: {"holds %{member}, which is not a map of captures", [member: "ink"]}]}
    end
  end

  # Checked on the way out as well as in. The struct is public and its own
  # documentation says a store may hold one it rebuilt, so an outcome that is
  # not one of the four reaches here — and writing it with `to_string/1` would
  # raise out of a function documented to return an error.
  defp state_outcomes(%Draft{} = draft) do
    draft.outcomes
    |> Enum.sort_by(&elem(&1, 0))
    |> Normalize.collect(fn {key, outcome} ->
      with {:ok, known} <- Normalize.member(outcome, Outcome.outcomes(), key) do
        {:ok, [{key, Atom.to_string(known)}]}
      end
    end)
    |> case do
      {:ok, pairs} -> {:ok, Map.new(pairs)}
      {:error, errors} -> {:error, errors}
    end
  end

  # --- answers, out ----------------------------------------------------------

  defp state_answers(%Draft{} = draft) do
    draft.answers
    |> Enum.sort_by(&elem(&1, 0))
    |> Normalize.collect(fn {key, value} ->
      case Map.fetch(draft.questions, key) do
        {:ok, question} -> state_answer(question, key, value)
        :error -> {:error, [{key, {"is answered and is not a question of this definition", []}}]}
      end
    end)
    |> case do
      {:ok, pairs} -> {:ok, Map.new(pairs)}
      {:error, errors} -> {:error, errors}
    end
  end

  # A `Date` and a `Time` are written in the textual form their own type casts
  # back to, which is the same form `canon-v1` §6.4 uses. Everything else has
  # to be something `jsonb` carries as itself, because reading is a cast of
  # exactly what was written.
  defp state_answer(question, key, %Date{} = value) do
    {:ok, [{key, Question.canonical_value(question, value)}]}
  end

  defp state_answer(question, key, %Time{} = value) do
    {:ok, [{key, Question.canonical_value(question, value)}]}
  end

  defp state_answer(_question, key, value) do
    if storable?(value) do
      {:ok, [{key, value}]}
    else
      {:error,
       [
         {key,
          {"casts to %{given}, which a draft's in-flight state cannot hold",
           [given: inspect(value)]}}
       ]}
    end
  end

  # What `jsonb` carries back as itself. An atom is excluded deliberately: it
  # would be written as a string and read back as one, so a draft would resume
  # holding a different value from the one it held.
  defp storable?(value) when is_nil(value) or is_boolean(value) or is_number(value), do: true
  defp storable?(value) when is_binary(value), do: true
  defp storable?(value) when is_list(value), do: Enum.all?(value, &storable?/1)

  defp storable?(value) when is_map(value) and not is_struct(value) do
    Enum.all?(value, fn {key, item} -> is_binary(key) and storable?(item) end)
  end

  defp storable?(_value), do: false

  # --- answers, in -----------------------------------------------------------

  defp cast_answers(draft, answers) do
    answers
    |> Enum.sort_by(&elem(&1, 0))
    |> Normalize.collect(fn {key, value} ->
      with {:ok, question} <- question(draft, key) do
        case Question.cast(question, value) do
          {:ok, cast} -> {:ok, [{key, cast}]}
          {:error, error} -> {:error, [{key, error}]}
        end
      end
    end)
    |> case do
      {:ok, pairs} -> {:ok, Map.new(pairs)}
      {:error, errors} -> {:error, errors}
    end
  end

  defp cast_outcomes(draft, outcomes) do
    outcomes
    |> Enum.sort_by(&elem(&1, 0))
    |> Normalize.collect(fn {key, value} ->
      with {:ok, _question} <- question(draft, key),
           {:ok, outcome} <- Normalize.member(value, Outcome.outcomes(), key) do
        {:ok, [{key, outcome}]}
      end
    end)
    |> case do
      {:ok, pairs} -> {:ok, Map.new(pairs)}
      {:error, errors} -> {:error, errors}
    end
  end

  defp question(draft, key) do
    case Map.fetch(draft.questions, key) do
      {:ok, question} ->
        {:ok, question}

      :error ->
        {:error,
         [
           {key,
            {"is held in a stored draft and is not a question of %{slug} v%{version}",
             [slug: draft.definition_slug, version: draft.definition_version]}}
         ]}
    end
  end

  # --- ink -------------------------------------------------------------------

  defp state_ink(%Draft{} = draft) do
    draft.ink
    |> Enum.sort_by(&elem(&1, 0))
    |> Normalize.collect(fn {key, payload} -> ink_pair(draft, key, payload) end)
    |> case do
      {:ok, pairs} -> {:ok, Map.new(pairs)}
      {:error, errors} -> {:error, errors}
    end
  end

  defp ink_pair(draft, key, payload) do
    with {:ok, _question} <- question(draft, key),
         {:ok, ink} <- capture(payload, key) do
      {:ok, [{key, Ink.to_payload(ink)}]}
    end
  end

  defp cast_ink(draft, ink) do
    ink
    |> Enum.sort_by(&elem(&1, 0))
    |> Normalize.collect(fn {key, payload} -> ink_pair(draft, key, payload) end)
    |> case do
      {:ok, pairs} -> {:ok, Map.new(pairs)}
      {:error, errors} -> {:error, errors}
    end
  end

  defp capture(payload, key) when is_map(payload) do
    case Ink.from_payload(payload) do
      {:ok, ink} -> {:ok, ink}
      {:error, [{_field, error} | _rest]} -> {:error, [{key, error}]}
    end
  end

  defp capture(_payload, key) do
    {:error, [{key, {"is not the %{shape} of canon-v1 §6.7", [shape: "h, strokes, w"]}}]}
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
