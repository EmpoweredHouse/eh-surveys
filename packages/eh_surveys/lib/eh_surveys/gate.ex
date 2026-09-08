defmodule EhSurveys.Gate do
  @moduledoc """
  How strongly a question is required: `:optional`, `:required` or `:blocking`.

  The three are a ladder, and the distinction between the top two is the one
  worth stating, because it is the one that gets collapsed:

    * `:optional` — the fill advances whether or not a value is given.
    * `:required` — a value is expected, and a respondent who declines is
      recorded as having declined. The fill still advances; the record says
      what happened.
    * `:blocking` — the fill cannot advance past this node unanswered. A
      blocking node therefore **must not** carry the outcome `skipped` or
      `refused` (`spec/flow-v1.md` §6.2.3), because recording it as passed over
      would contradict the reason it is blocking.

  `:required` without `:blocking` is what makes a truthful record possible: a
  refusal is information, and a form that cannot express one either loses it or
  lies about it. The gate travels into the record with the question it belongs
  to (`spec/canon-v1.md` §6.5), so a reader can tell an unanswered optional
  question from a refused required one years later.

  A gate constrains outcomes, never traversal: an edge out of a node is chosen
  by the flow graph, not by the gate. The outcome vocabulary itself is
  `EhSurveys.Outcome`, and the traversal that applies this rule at the moment
  an outcome is recorded is `EhSurveys.Flow.traverse/3`.
  """

  @gates [:optional, :required, :blocking]

  @ranks @gates |> Enum.with_index() |> Map.new()

  @forbidden_when_blocking [:skipped, :refused]

  # One source of truth for the vocabulary: `EhSurveys.Outcome` owns it, and
  # this is a compile-time read rather than a second copy of the list.
  @outcomes EhSurveys.Outcome.outcomes()

  @type t :: :optional | :required | :blocking

  @doc """
  Every gate, weakest first.

  ## Examples

      iex> EhSurveys.Gate.gates()
      [:optional, :required, :blocking]

  """
  @spec gates() :: [t()]
  def gates, do: @gates

  @doc """
  Whether `term` is one of the three gates.

  ## Examples

      iex> EhSurveys.Gate.gate?(:blocking)
      true

      iex> EhSurveys.Gate.gate?(:mandatory)
      false

  """
  @spec gate?(term()) :: boolean()
  def gate?(term), do: term in @gates

  @doc """
  The gate of a term: a gate itself, or anything carrying a `:gate` field.

  Raises `ArgumentError` on anything else. There is no default gate: a
  question that has not decided how strongly it is required has not been
  finished.

  ## Examples

      iex> EhSurveys.Gate.gate!(%{key: "consent", gate: :blocking})
      :blocking

  """
  @spec gate!(term()) :: t()
  def gate!(term) when is_atom(term) do
    if gate?(term) do
      term
    else
      raise ArgumentError, "not a gate: #{inspect(term)}"
    end
  end

  def gate!(term) when is_map(term) do
    case Map.fetch(term, :gate) do
      {:ok, gate} -> gate!(gate)
      :error -> raise ArgumentError, "no :gate field on #{inspect(term)}"
    end
  end

  def gate!(term), do: raise(ArgumentError, "not a gate: #{inspect(term)}")

  @doc """
  The position of a gate in the ladder, weakest at zero.

  An ordering device only; it is never stored and never encoded.

  ## Examples

      iex> EhSurveys.Gate.rank(:optional) < EhSurveys.Gate.rank(:blocking)
      true

  """
  @spec rank(t()) :: non_neg_integer()
  def rank(gate), do: Map.fetch!(@ranks, gate!(gate))

  @doc """
  Whether a value is expected at all.

  True for `:required` and `:blocking`. It does not say the fill stops without
  one — that is `blocking?/1`.

  ## Examples

      iex> EhSurveys.Gate.answer_expected?(:required)
      true

      iex> EhSurveys.Gate.answer_expected?(:optional)
      false

  """
  @spec answer_expected?(t()) :: boolean()
  def answer_expected?(gate), do: rank(gate) >= rank(:required)

  @doc """
  Whether the fill is unable to advance past this node without a value.

  ## Examples

      iex> EhSurveys.Gate.blocking?(:blocking)
      true

      iex> EhSurveys.Gate.blocking?(:required)
      false

  """
  @spec blocking?(t()) :: boolean()
  def blocking?(gate), do: gate!(gate) == :blocking

  @doc """
  Whether a gate permits an outcome, per `spec/flow-v1.md` §6.2.3.

  A blocking node refuses `:skipped` and `:refused`. Every other pair is
  permitted here; the outcome a *field type* permits is a separate question —
  a `statement` carries only `:presented` — and belongs with the type.

  ## Examples

      iex> EhSurveys.Gate.permits_outcome?(:blocking, :answered)
      true

      iex> EhSurveys.Gate.permits_outcome?(:blocking, :refused)
      false

      iex> EhSurveys.Gate.permits_outcome?(:required, :refused)
      true

  """
  @spec permits_outcome?(t(), EhSurveys.Outcome.t()) :: boolean()
  def permits_outcome?(gate, outcome) when outcome in @outcomes do
    not (blocking?(gate) and outcome in @forbidden_when_blocking)
  end
end
