defmodule EhSurveys.Verification.Report do
  @moduledoc """
  What a sweep found: four counts, the verdicts that failed, and where it got
  to.

  Every record examined falls into **exactly one** count, decided in this
  order, so the four add up to `checked` and an operator can read the line
  without doing arithmetic:

    1. `failed` — `EhSurveys.Verification.Verdict.ok?/1` said no. The verdict
       itself is in `failures`.
    2. `unchecked` — this release could not answer: a digest algorithm it
       cannot compute, or a canon version it cannot encode. Honest silence, not
       a failure.
    3. `not_sealed` — a `:plain` record, which has no bytes to check. Counted
       rather than ignored, because "nothing failed" over a store that turns out
       to be entirely `:plain` is a sentence somebody would misread.
    4. `verified` — the bytes hash to the digest and the rows re-encode to the
       bytes.

  `failures` holds verdicts and nothing else — no bytes, no answers, and error
  messages that name members (`EhSurveys.Verification.Verdict`). A store where
  every record fails produces a large list; the counts are right either way,
  and a caller that expects that runs the sweep in bounded pieces with
  `:after` and `:limit`.

  `last_id` is the id of the last record examined, or `nil` for an empty sweep.
  Passing it back as `:after` resumes, which is what makes a sweep over a large
  table something a host can spread across several runs of its worker.
  """

  alias EhSurveys.Verification.Verdict

  defstruct checked: 0,
            verified: 0,
            not_sealed: 0,
            unchecked: 0,
            failures: [],
            last_id: nil

  @type t :: %__MODULE__{
          checked: non_neg_integer(),
          verified: non_neg_integer(),
          not_sealed: non_neg_integer(),
          unchecked: non_neg_integer(),
          failures: [Verdict.t()],
          last_id: String.t() | nil
        }

  @doc """
  How many verdicts failed.

  ## Examples

      iex> EhSurveys.Verification.Report.failed(%EhSurveys.Verification.Report{})
      0

  """
  @spec failed(t()) :: non_neg_integer()
  def failed(%__MODULE__{failures: failures}), do: length(failures)

  @doc """
  Whether nothing needs anybody's attention.

  ## Examples

      iex> EhSurveys.Verification.Report.ok?(%EhSurveys.Verification.Report{checked: 3, verified: 3})
      true

  """
  @spec ok?(t()) :: boolean()
  def ok?(%__MODULE__{failures: failures}), do: failures == []

  @doc """
  Adds one verdict, into the one count it belongs in.

  Public because a host running its own loop over
  `EhSurveys.Store.list_seals/3` — a different page size, its own back-pressure,
  its own checkpointing — should accumulate the same way rather than inventing
  a second definition of "verified".
  """
  @spec add(t(), Verdict.t()) :: t()
  def add(%__MODULE__{} = report, %Verdict{} = verdict) do
    counted = %{report | checked: report.checked + 1, last_id: verdict.id}

    if Verdict.ok?(verdict) do
      Map.update!(counted, bucket(verdict), &(&1 + 1))
    else
      %{counted | failures: [verdict | counted.failures]}
    end
  end

  @doc """
  Puts the failures back into the order they were found in.

  `add/2` prepends, because a sweep over a million rows should not walk a list
  per record. Called once at the end of a sweep.
  """
  @spec finish(t()) :: t()
  def finish(%__MODULE__{} = report), do: %{report | failures: Enum.reverse(report.failures)}

  # `:failed` is not a member; it is `length(failures)`, so a verdict that
  # failed lands in the list rather than in a counter that could drift from it.
  # Called only for a verdict that passed.
  defp bucket(%Verdict{} = verdict) do
    cond do
      verdict.seal == :unknown_algorithm or verdict.projection == :not_checked -> :unchecked
      verdict.seal == :not_sealed -> :not_sealed
      true -> :verified
    end
  end
end
