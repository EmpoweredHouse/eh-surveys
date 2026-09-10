defmodule EhSurveys.Results.Tally do
  @moduledoc """
  How many, and how many chose what — and nothing computed over either.

  ADR 0017 settled that this belongs in the library: the first question anyone
  asks of a completed survey is *how many, and how many chose what*, and a
  host left to write its own aggregate would get §2.7's superseded-record rule
  wrong, which is most dangerous in exactly an aggregate. So a tally is a
  `COUNT` grouped by a column that already exists, under the **same** filters,
  the same `EhSurveys.Access.authorize/2` call and the same supersession
  default as every other read.

  ## The line is counting versus computing

  Out of scope, deliberately and each for its own reason (ADR 0017):
  statistics beyond counts — mean, median, percentile, cross-tabulation —
  because the generated typed columns exist so that `AVG(value_number)` is the
  host's one line of SQL (design §2.2), and wrapping it starts an expression
  language; charts, because presentation is the host's; scheduled reports,
  because the library owns no scheduler; a CSV writer, because a CSV shape is
  a product decision and `EhSurveys.Results.stream/3` is the seam it is built
  on.

  The composition worth knowing, because it answers most of what looks
  missing: a filter selects respondents and this counts them. "How many
  consented" is `answers: [{"consent", :eq, true}]` and then `submissions`, not
  a statistic over a boolean column.

  ## What a tally holds

    * `submissions` — how many records matched, after supersession.
    * `by_version` — the same count split by the definition version the record
      pinned, ascending. `versions` is its keys, and is the whole span,
      because a tally has counted all of it.
    * `questions` — one `EhSurveys.Results.Tally.Question` per key **declared
      by a version in that span**, keyed on `questions.key` and never on a
      surrogate, which is what makes the count cross-version at all (§2.2).

  ## An empty tally is empty

  Nothing matched means `submissions: 0`, `versions: []` and `questions: []`.
  The span is what the *records* span, so with no records there is no span and
  no version's questions to report on — including when the read named a
  version. A reader that wants the question list of a definition reads the
  definition; a tally reports on what it counted.
  """

  alias EhSurveys.Results.Tally.Question

  @type t :: %__MODULE__{
          slug: String.t(),
          include: :current | :superseded,
          submissions: non_neg_integer(),
          versions: [pos_integer()],
          by_version: [%{version: pos_integer(), submissions: non_neg_integer()}],
          questions: [Question.t()]
        }

  @enforce_keys [:slug, :include]

  defstruct [:slug, :include, submissions: 0, versions: [], by_version: [], questions: []]

  @doc """
  The counts for one question key, or `nil` when the span declares no such
  key.

  ## Examples

      iex> alias EhSurveys.Results.Tally
      iex> question = %Tally.Question{key: "colour", answered: 3}
      iex> tally = %Tally{slug: "intake", include: :current, questions: [question]}
      iex> Tally.question(tally, "colour").answered
      3

      iex> alias EhSurveys.Results.Tally
      iex> Tally.question(%Tally{slug: "intake", include: :current}, "colour")
      nil

  """
  @spec question(t(), String.t()) :: Question.t() | nil
  def question(%__MODULE__{} = tally, key) when is_binary(key) do
    Enum.find(tally.questions, &(&1.key == key))
  end
end
