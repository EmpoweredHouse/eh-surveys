defmodule EhSurveys.Orphans.Report do
  @moduledoc """
  What an orphan sweep found: how many distinct references were resolved, and
  the ones the host no longer knows.

  `checked` counts references and not rows, so it is comparable with
  `length(orphans)`; `rows/1` is the other number, and it is the one that says
  how much is affected.
  """

  alias EhSurveys.Orphans.Reference

  defstruct checked: 0, orphans: []

  @type t :: %__MODULE__{checked: non_neg_integer(), orphans: [Reference.t()]}

  @doc """
  Whether every reference still resolves.

  ## Examples

      iex> EhSurveys.Orphans.Report.ok?(%EhSurveys.Orphans.Report{checked: 12})
      true

  """
  @spec ok?(t()) :: boolean()
  def ok?(%__MODULE__{orphans: orphans}), do: orphans == []

  @doc """
  How many rows carry an orphaned reference.

  ## Examples

      iex> alias EhSurveys.Orphans.{Reference, Report}
      iex> report = %Report{checked: 2, orphans: [%Reference{kind: :subject, ref: "s_1", submissions: 3}]}
      iex> Report.rows(report)
      3

  """
  @spec rows(t()) :: non_neg_integer()
  def rows(%__MODULE__{orphans: orphans}), do: Enum.reduce(orphans, 0, &(&2 + Reference.rows(&1)))

  @doc """
  How many orphans of each kind, in `EhSurveys.References.kinds/0` order.

  ## Examples

      iex> alias EhSurveys.Orphans.{Reference, Report}
      iex> report = %Report{orphans: [%Reference{kind: :device, ref: "kiosk_2"}]}
      iex> Report.by_kind(report)
      [subject: 0, operator: 0, device: 1]

  """
  @spec by_kind(t()) :: keyword(non_neg_integer())
  def by_kind(%__MODULE__{orphans: orphans}) do
    for kind <- EhSurveys.References.kinds() do
      {kind, Enum.count(orphans, &(&1.kind == kind))}
    end
  end
end
