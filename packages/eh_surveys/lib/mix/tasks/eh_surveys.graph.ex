defmodule Mix.Tasks.EhSurveys.Graph do
  @shortdoc "Inspect a survey graph before publication"

  @moduledoc """
  Prints a definition's compiled graph, diagnostics and structural report.

      mix eh_surveys.graph MyApp.Forms.Intake

  The named, trusted project module must export `definition/0`, returning an
  `EhSurveys.Definition` struct. It is invoked after project compilation. No
  database, JSON dependency or optional authoring DSL is required. Warnings
  print without failing; structural errors print and then fail the task.
  """
  use Mix.Task
  alias EhSurveys.Definition
  alias EhSurveys.Flow.{Analysis, Render}

  @doc "Runs the graph renderer for a project module exporting definition/0."
  @impl Mix.Task
  def run([name]) do
    Mix.Task.run("compile")
    module = resolve(name)

    unless function_exported?(module, :definition, 0),
      do: Mix.raise("#{name} must export definition/0")

    case module.definition() do
      %Definition{} = definition ->
        analysis = Analysis.run(definition)
        Mix.shell().info(Render.text(analysis))
        if analysis.errors != [], do: Mix.raise("The definition has publish errors")

      _ ->
        Mix.raise("#{name}.definition/0 must return an EhSurveys.Definition")
    end
  end

  def run(_args), do: Mix.raise("Usage: mix eh_surveys.graph MyApp.Forms.Intake")

  defp resolve(name) do
    module = Module.safe_concat([name])

    case Code.ensure_loaded(module) do
      {:module, ^module} -> module
      _ -> Mix.raise("No compiled project module #{name}")
    end
  rescue
    ArgumentError -> Mix.raise("No compiled project module #{name}")
  end
end
