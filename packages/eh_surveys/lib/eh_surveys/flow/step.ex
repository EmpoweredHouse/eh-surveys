defmodule EhSurveys.Flow.Step do
  @moduledoc """
  One entry on the recorded path: a node that was presented, what happened at
  it, and which of its edges was taken.

  The three members are `spec/canon-v1.md` §6.6.1's, and each carries something
  no other member does. The `question` says what was shown; the `outcome` says
  what the respondent did about it; the `edge` ordinal says where the fill went
  next, and is the only thing that distinguishes one terminal from another
  (`flow-v1` §3.3.3).

  Only presented nodes appear. A node never reached has no step at all, which
  is a different fact from a step whose outcome is `:skipped` — shown and
  passed over — and §6.3.3 is blunt about why the distinction is kept:
  collapsing any two of absent, skipped and refused destroys the information
  the path exists to hold.
  """

  alias EhSurveys.Outcome

  @enforce_keys [:question, :edge, :outcome]

  defstruct [:question, :edge, :outcome]

  @type t :: %__MODULE__{
          question: String.t(),
          edge: non_neg_integer(),
          outcome: Outcome.t()
        }
end
