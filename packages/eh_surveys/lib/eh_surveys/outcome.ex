defmodule EhSurveys.Outcome do
  @moduledoc """
  What happened at a node: `:answered`, `:skipped`, `:refused` or `:presented`.

  The four are exhaustive and mutually exclusive (`spec/canon-v1.md` §6.6.0),
  and the reason there are four rather than a value-or-nothing is that a blank
  answer is otherwise ambiguous. These are four different facts:

  | Outcome | What it says |
  |---|---|
  | `:answered` | a value was given |
  | `:skipped` | the node was shown and passed over |
  | `:refused` | the respondent declined to answer |
  | `:presented` | the node solicits nothing and was displayed |

  `:skipped` and `:refused` are the pair that gets collapsed, and collapsing
  them loses the more informative half: a refusal is a decision the respondent
  made, and a record that cannot express one either drops it or misreports it
  as an oversight.

  `:presented` is narrower than it sounds. It is the **only** outcome a
  `statement` may carry, and the only outcome that may be recorded for one
  (§6.6.0). A `signature` is `:answered` — its geometry is in `ink`, and
  §6.6.4 ties `ink` to that outcome.

  Two rules constrain which outcome may be recorded where, and both are
  enforced by `EhSurveys.Draft`:

    * a `:blocking` node must not receive `:skipped` or `:refused`
      (`spec/flow-v1.md` §6.2.3) — see `EhSurveys.Gate.permits_outcome?/2`
    * `:presented` belongs to a `statement` and to nothing else

  A node that was never reached carries no outcome at all: it is **absent**
  from the path rather than skipped (`flow-v1` §6.3).
  """

  @outcomes [:answered, :skipped, :refused, :presented]

  @type t :: :answered | :skipped | :refused | :presented

  @doc """
  The four outcomes.

  ## Examples

      iex> EhSurveys.Outcome.outcomes()
      [:answered, :skipped, :refused, :presented]

  """
  @spec outcomes() :: [t()]
  def outcomes, do: @outcomes

  @doc """
  Whether `term` is one of the four.

  ## Examples

      iex> EhSurveys.Outcome.outcome?(:refused)
      true

      iex> EhSurveys.Outcome.outcome?(:abandoned)
      false

  """
  @spec outcome?(term()) :: boolean()
  def outcome?(term), do: term in @outcomes

  @doc """
  Whether a value accompanies this outcome, per `canon-v1` §6.4.2 and §6.4.3.

  Only `:answered` carries one. Recording a value beside any other outcome
  would destroy the distinction the outcomes exist to draw.

  ## Examples

      iex> EhSurveys.Outcome.carries_value?(:answered)
      true

      iex> EhSurveys.Outcome.carries_value?(:skipped)
      false

  """
  @spec carries_value?(t()) :: boolean()
  def carries_value?(outcome) when outcome in @outcomes, do: outcome == :answered
end
