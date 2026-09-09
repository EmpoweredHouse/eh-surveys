defmodule Mix.Tasks.EhSurveys.Verify do
  @shortdoc "Verify stored records against their own bytes"

  @moduledoc """
  Verifies stored records and reports what it found.

      mix eh_surveys.verify MyApp.Surveys

  The named, trusted project module supplies the options —
  `EhSurveys.Deployment` says what it looks like and why a command takes a
  module rather than flags. It is invoked after project compilation, and the
  host's application is started so that the store's repo is available.

  ## Two questions, reported separately

  Per record: whether the stored bytes still hash to the stored digest, and —
  separately — whether the normalised rows still encode to those bytes.
  `EhSurveys.Verification.Verdict` documents both sets of answers. Conflating
  them would report "fine" for a record whose bytes were replaced and whose
  tables were left alone, which is the case worth catching.

  ## What it prints, and what it never prints

  Counts, and a line per failing record naming its id, its level and the two
  answers. **No answer value and no canonical byte reaches the output**: a
  verdict carries neither, and a projection disagreement names members and a
  canon clause. Record ids are printed because a report of failures that does
  not say which records failed is not a report.

  ## Exit status

  Non-zero when a record fails verification, and non-zero when the sweep could
  not be run at all. Those are different sentences and the same exit code,
  which is what a scheduled check needs.

  ## Options

    * `--after ID` — resume after this record id.
    * `--limit N` — stop after this many records.
    * `--page N` — how many seals to read per round trip.
    * `--concurrency N` — how many records to check at once. It must not exceed
      the store's connection pool; the default is deliberately small for that
      reason.

  A sweep over a large table is resumable: the last id examined is printed, and
  passing it back as `--after` continues from there.
  """
  use Mix.Task

  alias EhSurveys.Command
  alias EhSurveys.Verification
  alias EhSurveys.Verification.Report

  @switches [after: :string, limit: :integer, page: :integer, concurrency: :integer]

  @doc "Runs a verification sweep for a project module exporting options/0."
  @impl Mix.Task
  def run(args) do
    {switches, rest} = OptionParser.parse!(args, strict: @switches)

    name = deployment!(rest)
    Mix.Task.run("app.start")

    case Command.options(name) do
      {:ok, opts} -> report(Verification.sweep(Keyword.merge(opts, switches)))
      {:error, sentence} -> Mix.raise(sentence)
    end
  end

  defp deployment!([name]), do: name
  defp deployment!(_args), do: Mix.raise("Usage: mix eh_surveys.verify MyApp.Surveys")

  defp report({:error, error}), do: Mix.raise("The sweep could not run: #{Command.describe(error)}")

  defp report({:ok, %Report{} = report}) do
    Mix.shell().info(summary(report))
    Enum.each(report.failures, &Mix.shell().info(failure(&1)))

    if Report.ok?(report) do
      :ok
    else
      Mix.raise("#{Report.failed(report)} record(s) did not verify")
    end
  end

  defp summary(%Report{} = report) do
    """
    checked #{report.checked} record(s)#{resume(report)}
      verified  #{report.verified}
      plain     #{report.not_sealed}
      unchecked #{report.unchecked}
      failed    #{Report.failed(report)}\
    """
  end

  defp resume(%Report{last_id: nil}), do: ""
  defp resume(%Report{last_id: id}), do: ", last #{id}"

  defp failure(verdict) do
    "  #{verdict.id}  #{verdict.assurance}  seal #{verdict.seal}  " <>
      "projection #{projection(verdict.projection)}"
  end

  defp projection({:disagrees, errors}) do
    "disagrees (" <> Enum.map_join(errors, "; ", &Command.render/1) <> ")"
  end

  defp projection(answer), do: to_string(answer)
end
