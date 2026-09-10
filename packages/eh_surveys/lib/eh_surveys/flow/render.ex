defmodule EhSurveys.Flow.Render do
  @moduledoc "Human-readable rendering of the exact graph checked at publication."
  alias EhSurveys.Flow.Analysis

  @doc "Renders an analysis with edge ordinals, diagnostics and the report's limits."
  @spec text(Analysis.t()) :: String.t()
  def text(%Analysis{} = analysis) do
    [
      graph(analysis.graph),
      diagnostics("ERROR", analysis.errors),
      diagnostics("WARNING", analysis.warnings),
      report(analysis.report),
      "Reachability ignores guards; satisfiability detection is incomplete.\n",
      "Path upper bound counts edge-distinct routes, ignoring guards and outcomes.\n"
    ]
    |> IO.iodata_to_binary()
  end

  defp graph(nil), do: "No valid compiled graph.\n"

  defp graph(graph) do
    [
      "Entry: ",
      graph.entry,
      "\n",
      Enum.map(Enum.sort(graph.nodes), fn {key, node} ->
        [
          key,
          " (",
          node.type,
          ", ",
          Atom.to_string(node.gate),
          section(node.section),
          ")\n",
          Enum.map(node.edges, fn edge ->
            {kind, target} = edge.target

            [
              "  e",
              Integer.to_string(edge.ordinal),
              " -> ",
              Atom.to_string(kind),
              " ",
              inspect(target),
              " when ",
              inspect(edge.guard || true, limit: :infinity),
              "\n"
            ]
          end)
        ]
      end)
    ]
  end

  # §9.4.2 asks for a rendering an author can inspect, and a grouping that
  # decides how many questions a screen shows at once is part of what was
  # compiled. The ordinal is the section's identity; its title is not in the
  # graph, because no text a respondent reads is.
  defp section(nil), do: []
  defp section(position), do: [", section ", Integer.to_string(position)]

  defp diagnostics(severity, messages) do
    Enum.map(messages, fn {field, {message, opts}} ->
      [
        severity,
        " ",
        Atom.to_string(field),
        ": ",
        message,
        " ",
        inspect(opts, limit: :infinity),
        "\n"
      ]
    end)
  end

  defp report(nil), do: []

  defp report(report) do
    Enum.map([:nodes, :edges, :terminals, :longest_path, :path_upper_bound], fn key ->
      [Atom.to_string(key), ": ", Integer.to_string(Map.fetch!(report, key)), "\n"]
    end)
  end
end
