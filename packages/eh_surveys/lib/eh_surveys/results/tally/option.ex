defmodule EhSurveys.Results.Tally.Option do
  @moduledoc """
  One declared option and how many records selected it.

  `value` is the option's stored value — the thing a record's
  `answer_selections` row names and the thing a filter compares against — and
  it is what a reader keys on. There is no label, for the reason
  `EhSurveys.Results.Answer` gives: an option's text belongs to a definition
  version, and a tally spanning three versions has three of them.

  `versions` names the spanned versions that declare this option, which is
  also what tells a reader that `selections` counts records answered against
  different offers of it.

  A `selections` of zero is a real answer: the option was offered and nobody
  took it. `EhSurveys.Results.Tally.Question` says why that has to be
  distinguishable from an option nobody was offered.
  """

  @type t :: %__MODULE__{
          value: String.t(),
          versions: [pos_integer()],
          selections: non_neg_integer()
        }

  @enforce_keys [:value]

  defstruct [:value, versions: [], selections: 0]
end
