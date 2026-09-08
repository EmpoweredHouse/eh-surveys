defmodule EhSurveys.Flow.Traversal do
  @moduledoc """
  What a fill produced: the path, the terminal it ended at, and the answers
  that survive completion.

  The path is ordered by presentation (`spec/flow-v1.md` §6.1.3), which is what
  makes a shuffled order recordable without a member to record it (§7.3) and
  what a renderer showing several nodes at once must still respect (§10.3).

  `answers` is **pruned**, per §6.4.2: exactly the keys on the path whose
  outcome is `:answered` and whose question solicits a value. §6.4.3 says why
  that is not an optimisation — retaining an answer to a question the
  respondent was not shown at completion misstates the record, inflating a
  denominator for analysis and asserting in a dispute that something was asked
  when it was not.

  The terminal is a name, not a node: it carries no question and no outgoing
  edges (§3.3.1). Which one was reached is also recoverable from the last
  step's key and edge ordinal, which is why nothing else records it (§3.3.3).
  """

  alias EhSurveys.Flow.Step

  @enforce_keys [:path, :terminal, :answers]

  defstruct [:path, :terminal, :answers]

  @type t :: %__MODULE__{
          path: [Step.t()],
          terminal: String.t(),
          answers: %{optional(String.t()) => term()}
        }
end
