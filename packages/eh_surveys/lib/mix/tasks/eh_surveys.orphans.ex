defmodule Mix.Tasks.EhSurveys.Orphans do
  @shortdoc "Report host references the stored rows carry and the host no longer knows"

  @moduledoc """
  Reports references that no longer resolve.

      mix eh_surveys.orphans MyApp.Surveys

  `docs/design.md` §2.5 gives up foreign keys into the host's schema, which is
  what makes the library reusable, and promises this report in exchange. The
  named, trusted project module supplies the options —
  `EhSurveys.Deployment` — including the `EhSurveys.References` implementation
  that answers whether a reference still resolves. The library never reads a
  host table and never guesses the shape of a session.

  ## An orphan is not necessarily a defect

  It may be a deployment that deleted people without knowing these tables
  existed. It may equally be an **unlinking** — the ordinary answer to an
  erasure request against a sealed record (ADR 0022) — where the orphan is the
  intended outcome and this report is its audit trail. The command cannot tell
  the two apart, so **finding an orphan does not by itself fail the run**;
  `--strict` is for a host that treats any orphan as a defect, and a host that
  unlinks people would find such a check permanently red.

  ## What it prints

  How many references were resolved, how many orphans of each kind, and a line
  per orphan: the kind, the reference, and how many records and drafts carry
  it. It reads **no answer**, and it names references because that is the
  deliverable — a reference is a value whoever runs this could already `SELECT`
  from a column, and it is never anything a respondent wrote.

  It deletes nothing. An orphaned row is still a record.

  ## Exit status

  Non-zero when the report could not be produced — a store that could not be
  read, or a reference adapter that refused. A partial report read as a whole
  one is worse than no report, so it is abandoned rather than printed.

  With `--strict`, also non-zero when any orphan was found.

  ## Options

    * `--strict` — treat any orphan as a failure.
    * `--kind KIND` — sweep only `subject`, `operator` or `device`. Repeatable.
    * `--page N` — how many references to resolve per call.
  """
  use Mix.Task

  alias EhSurveys.Command
  alias EhSurveys.Orphans
  alias EhSurveys.Orphans.Reference
  alias EhSurveys.Orphans.Report
  alias EhSurveys.References

  @switches [strict: :boolean, kind: :keep, page: :integer]

  @doc "Runs an orphan report for a project module exporting options/0."
  @impl Mix.Task
  def run(args) do
    {switches, rest} = OptionParser.parse!(args, strict: @switches)

    name = deployment!(rest)
    strict? = Keyword.get(switches, :strict, false)
    Mix.Task.run("app.start")

    case Command.options(name) do
      {:ok, opts} -> report(Orphans.report(Keyword.merge(opts, sweep(switches))), strict?)
      {:error, sentence} -> Mix.raise(sentence)
    end
  end

  defp deployment!([name]), do: name
  defp deployment!(_args), do: Mix.raise("Usage: mix eh_surveys.orphans MyApp.Surveys")

  # `--kind` is matched against the three this library knows rather than turned
  # into an atom, so an unknown one is a sentence and never a new atom.
  defp sweep(switches) do
    kinds = for {:kind, given} <- switches, do: kind!(given)

    switches
    |> Keyword.take([:page])
    |> then(fn opts -> if kinds == [], do: opts, else: Keyword.put(opts, :kinds, kinds) end)
  end

  defp kind!(given) do
    case Enum.find(References.kinds(), &(Atom.to_string(&1) == given)) do
      nil -> Mix.raise("--kind must be one of #{Enum.map_join(References.kinds(), ", ", &"#{&1}")}")
      kind -> kind
    end
  end

  defp report({:error, error}, _strict?) do
    Mix.raise("The report could not be produced: #{Command.describe(error)}")
  end

  defp report({:ok, %Report{} = report}, strict?) do
    Mix.shell().info(summary(report))
    Enum.each(report.orphans, &Mix.shell().info(orphan(&1)))

    if strict? and not Report.ok?(report) do
      Mix.raise("#{length(report.orphans)} reference(s) no longer resolve")
    else
      :ok
    end
  end

  defp summary(%Report{} = report) do
    counts = Enum.map_join(Report.by_kind(report), " · ", fn {kind, n} -> "#{kind} #{n}" end)

    """
    checked #{report.checked} reference(s)
      orphaned  #{counts}
      rows      #{Report.rows(report)}\
    """
  end

  defp orphan(%Reference{} = reference) do
    "  #{reference.kind}  #{reference.ref}  " <>
      "#{reference.submissions} record(s), #{reference.drafts} draft(s)"
  end
end
