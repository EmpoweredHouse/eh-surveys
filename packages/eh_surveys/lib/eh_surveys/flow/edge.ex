defmodule EhSurveys.Flow.Edge do
  @moduledoc """
  One outgoing edge: where it goes, what has to hold for it to be taken, and
  where it sits in its node's ordered list.

  The ordinal is not a detail. `spec/canon-v1.md` §6.6.1.1 records it on the
  path, and `spec/flow-v1.md` §3.3.3 makes it the whole mechanism by which a
  reader tells which of several terminals a fill ended at — a screener that
  stopped early and one that ran to completion end at different endings, and
  that difference is part of the record. No separate member says so.

  A `nil` guard is the unguarded edge of §5.5.1, which is always selected when
  it is reached. §3.2.4 requires the last edge of every node to be one.
  """

  alias EhSurveys.Flow.Expr

  @enforce_keys [:ordinal, :target]

  defstruct [:ordinal, :target, guard: nil]

  @typedoc """
  Where an edge goes: another node in the same definition version, or a
  terminal, which ends the traversal and carries no question (§3.3.1).
  """
  @type target :: {:node, String.t()} | {:terminal, String.t()}

  @type t :: %__MODULE__{
          ordinal: non_neg_integer(),
          target: target(),
          guard: Expr.t() | nil
        }
end
