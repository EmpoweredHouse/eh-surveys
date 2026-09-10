defmodule EhSurveys.Results.Tally.Question do
  @moduledoc """
  One question key's counts, across every definition version the tally spans.

  ## The five outcomes are five, and the fifth is not a path row

  `submission_path` records what happened to a question that was **presented**:
  `answered`, `skipped`, `refused`, or `presented` — the last being the node
  that solicits nothing, a statement or a notice, which was shown and has no
  answer to give (`EhSurveys.Outcome`).

  `unpresented` is the rest: matched records with no path row for this key at
  all, because the graph never reached it or because the version they were
  answered against did not declare it. It is counted rather than left implicit
  because "nobody was asked" and "nobody answered" are different findings and
  a report that cannot tell them apart is the report §2.7 exists to prevent.

  The five therefore sum to the tally's `submissions`, always, and that is a
  property worth checking rather than a coincidence.

  ## `versions` and `types` are lists, and that is the honest shape

  `versions` names the spanned versions that declare this key, and `types` the
  type names they declare it as — a list, because a version may change a
  question's type, and a single value would be one of them chosen silently.

  There is no label here, for the reason `EhSurveys.Results.Answer` gives: a
  label belongs to a version, and a tally spanning three of them has three.

  ## Options are the declared ones, zeros included

  `options` is `nil` for a question whose type declares none, and otherwise
  every option the span declares — including the ones nobody selected, because
  "nobody chose blue" and "blue was never offered" are the same distinction
  again.

  The order is the author's (design §4.1, ADR 0011). Where the span is one
  version, or where the versions agree, it *is* the author's order and nothing
  else. Where two versions order or offer options differently there is no
  single author order, and rather than pretend otherwise the order is the
  position the **newest** declaring version gives, then the option value;
  `versions` on each option says which versions offered it, so a reader can
  see that a merge happened.
  """

  alias EhSurveys.Results.Tally.Option

  @type t :: %__MODULE__{
          key: String.t(),
          versions: [pos_integer()],
          types: [String.t()],
          answered: non_neg_integer(),
          skipped: non_neg_integer(),
          refused: non_neg_integer(),
          presented: non_neg_integer(),
          unpresented: non_neg_integer(),
          options: [Option.t()] | nil
        }

  @enforce_keys [:key]

  defstruct [
    :key,
    :options,
    versions: [],
    types: [],
    answered: 0,
    skipped: 0,
    refused: 0,
    presented: 0,
    unpresented: 0
  ]

  @doc """
  How many matched records reached this question at all.

  The four path outcomes, which is the denominator a rate would use — and the
  library computes no rate (ADR 0017), which is why this returns the count and
  not the fraction.

  ## Examples

      iex> alias EhSurveys.Results.Tally.Question
      iex> question = %Question{key: "colour", answered: 8, skipped: 1, refused: 1, unpresented: 5}
      iex> Question.reached(question)
      10

  """
  # The guards are Dialyzer's, not the caller's: a struct pattern in a function
  # head carries no field types, so without them the sum is `any()` and every
  # caller's arithmetic loses its type.
  @spec reached(t()) :: non_neg_integer()
  def reached(%__MODULE__{answered: answered, skipped: skipped, refused: refused, presented: shown})
      when is_integer(answered) and is_integer(skipped) and is_integer(refused) and
             is_integer(shown) do
    answered + skipped + refused + shown
  end
end
