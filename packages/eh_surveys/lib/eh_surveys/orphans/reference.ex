defmodule EhSurveys.Orphans.Reference do
  @moduledoc """
  One host reference as the store holds it: which column it came from, its
  value, and how many rows carry it.

  A store answers `EhSurveys.Store.list_references/4` with these — one per
  **distinct** value, not one per row, because a subject with forty records is
  one reference to resolve and forty rows to worry about, and both numbers are
  wanted.

  It carries no answer, no digest and no record id. That is what lets an orphan
  report be an unauthorised sweep (ADR 0023): the most it can tell a reader is
  something the reader could already `SELECT` from a column, and never anything
  a respondent wrote.
  """

  alias EhSurveys.References

  @enforce_keys [:kind, :ref]

  defstruct [:kind, :ref, submissions: 0, drafts: 0]

  @type t :: %__MODULE__{
          kind: References.kind(),
          ref: String.t(),
          submissions: non_neg_integer(),
          drafts: non_neg_integer()
        }

  @doc """
  How many rows carry this reference, across both tables.

  ## Examples

      iex> alias EhSurveys.Orphans.Reference
      iex> Reference.rows(%Reference{kind: :subject, ref: "s_1", submissions: 3, drafts: 1})
      4

  """
  @spec rows(t()) :: non_neg_integer()
  def rows(%__MODULE__{submissions: submissions, drafts: drafts})
      when is_integer(submissions) and is_integer(drafts) do
    submissions + drafts
  end
end
