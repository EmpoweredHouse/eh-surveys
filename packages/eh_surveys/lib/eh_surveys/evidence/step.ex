defmodule EhSurveys.Evidence.Step do
  @moduledoc """
  One node as it was presented: what was asked, how it was answered, and what
  the respondent was looking at when they answered it.

  A step is where `canon-v1`'s four keyed collections meet. `path` says a node
  was presented, with which outcome and by which edge; `questions` says what it
  looked like; `answers` holds its value; `ink` holds its geometry. All four
  are keyed by the same key, and §6.6.5 forbids a repeated one, so one step per
  path entry carries every fact in all four exactly once.

  ## Nothing here is converted

  Each member is the record's own, unchanged. `outcome` is an atom because
  `EhSurveys.Submission.path/1`'s step carries one; `gate`, `type`, `options`
  and `ink` are the strings and string-keyed maps
  `EhSurveys.Submission.questions/1` and `EhSurveys.Submission.ink/1` carry.
  Converting either direction would mean inventing a translation the record
  does not have — and turning a stored `gate` into an atom would mean calling
  `String.to_existing_atom/1` on a value that came out of a database.

  ## `value` is `nil`, and `nil` is never an answer

  `value` is absent for four different reasons, and `outcome` and `type`
  together say which: the node was `skipped`, it was `refused`, it was a
  `statement` and solicited nothing, or it was a `signature` whose geometry is
  in `ink` instead (§6.4.2). `canon-v1` §6.4 has no null answer value, so a
  `nil` here always means *no value was stored*, never *the answer was empty*.
  Distinguishing those four is the reason the path is recorded at all (§6.6.2),
  which is why this struct keeps them apart rather than reporting a blank.

  ## Inspect redacts

  `value` and `ink` are a respondent's answers. See
  `EhSurveys.Evidence.Bundle`.
  """

  alias EhSurveys.Outcome

  @enforce_keys [:question, :edge, :outcome, :type, :label, :gate]

  defstruct [
    :question,
    :edge,
    :outcome,
    :type,
    :label,
    :hint,
    :gate,
    :options,
    :value,
    :ink
  ]

  @type t :: %__MODULE__{
          question: String.t(),
          edge: non_neg_integer(),
          outcome: Outcome.t(),
          type: String.t() | nil,
          label: String.t() | nil,
          hint: String.t() | nil,
          gate: String.t() | nil,
          options: [%{optional(String.t()) => String.t()}] | nil,
          value: term() | nil,
          ink: map() | nil
        }

  defimpl Inspect do
    import Inspect.Algebra

    # The answer and the geometry never reach a log line, for the reason
    # `EhSurveys.Submission`'s `Inspect` gives: the likeliest leak of a
    # respondent's answers is an error tracker printing a struct, and a step
    # printed on its own is as much of a leak as a whole bundle.
    def inspect(step, opts) do
      fields = %{
        question: step.question,
        type: step.type,
        outcome: step.outcome,
        value: value(step),
        ink: ink(step)
      }

      concat(["#EhSurveys.Evidence.Step<", to_doc(fields, opts), ">"])
    end

    defp value(%{value: nil}), do: nil
    defp value(%{value: _value}), do: "redacted"

    defp ink(%{ink: nil}), do: nil
    defp ink(%{ink: _ink}), do: "redacted"
  end
end
