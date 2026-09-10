defmodule EhSurveys.Flow.Analysis do
  @moduledoc """
  Publish-time analysis of a whole definition, per `flow-v1` §9.

  Errors prevent publication; warnings do not. Reachability and the report
  describe graph edges, not satisfiable answer combinations. The analyzer is
  deliberately incomplete: abstract truth values detect constant false guards
  and edges shadowed by an earlier always-true edge, but do not solve arbitrary
  constraints between answers. Unknown and gate warnings are conservative and
  may include routes whose conditions cannot jointly hold.

  The path bound counts edge-distinct routes, ignoring guards and outcomes.
  Parallel edges count separately because their ordinals distinguish recorded
  paths. Longest path counts question nodes, excluding the terminal. Neither
  computation enumerates paths: shared suffixes are memoized.

  A failed structural analysis has no report or compiled graph. Questions are
  authoritative for type, options and gate; edge data cannot override them.

  Sections are analysed here too, and only the referential half is: a question
  naming a section the definition does not declare is an error here, and
  whether a section's members can share a page at all is
  `EhSurveys.Flow.Graph`'s, which is where the edges are. Two things about a
  section that an author may legitimately intend are warnings, in §9.2's
  reading: a section holding fewer than two questions, and one a route can
  enter other than at its first question.
  """

  alias EhSurveys.Definition
  alias EhSurveys.FieldType.Option
  alias EhSurveys.Key
  alias EhSurveys.Flow.Edge
  alias EhSurveys.Flow.Expr
  alias EhSurveys.Flow.Graph
  alias EhSurveys.Question
  alias EhSurveys.Section

  defstruct errors: [], warnings: [], report: nil, graph: nil

  @type report :: %{
          nodes: non_neg_integer(),
          edges: non_neg_integer(),
          terminals: non_neg_integer(),
          longest_path: non_neg_integer(),
          path_upper_bound: non_neg_integer()
        }
  @type t :: %__MODULE__{
          errors: [Definition.error()],
          warnings: [Definition.error()],
          report: report() | nil,
          graph: Graph.t() | nil
        }

  @doc "Returns errors, warnings, a structural report and the compiled graph."
  @spec run(Definition.t()) :: t()
  def run(%Definition{} = definition) do
    with :ok <- content_shape(definition),
         :ok <- questions(definition.questions),
         :ok <- edge_keys(definition),
         :ok <- section_keys(definition) do
      nodes = Graph.nodes(definition.edges, definition.questions)

      nodes =
        Enum.reduce(definition.questions, nodes, fn question, acc ->
          Map.put_new(acc, question.key, %{edges: []})
        end)

      case Graph.compile(%{entry: definition.entry, nodes: nodes}) do
        {:ok, graph} -> analyze(graph, length(definition.sections))
        {:error, errors} -> %__MODULE__{errors: errors}
      end
    else
      {:error, errors} -> %__MODULE__{errors: errors}
    end
  end

  defp content_shape(definition) do
    questions =
      if is_list(definition.questions) and definition.questions != [],
        do: [],
        else: [questions: {"must contain at least one question", []}]

    edges =
      if is_map(definition.edges) and not is_struct(definition.edges),
        do: [],
        else: [edges: {"must map question keys to ordered edge lists", []}]

    sections =
      if is_list(definition.sections),
        do: [],
        else: [sections: {"must be an ordered list of %{struct}", [struct: Section]}]

    result(questions ++ edges ++ sections)
  end

  defp questions(questions) do
    errors =
      Enum.flat_map(questions, fn
        %Question{} = question ->
          case Question.new(Map.from_struct(question)) do
            {:ok, _} ->
              metadata_errors(question)

            {:error, errors} ->
              Enum.map(errors, fn {field, {message, opts}} ->
                {field, {message, opts ++ [node: question.key]}}
              end)
          end

        _ ->
          [questions: {"must contain Question structs", []}]
      end)

    case errors do
      [] ->
        duplicates = questions |> Enum.map(& &1.key) |> Enum.frequencies()

        result(
          for {key, count} <- Enum.sort(duplicates),
              count > 1,
              do: {:questions, {"%{node} appears more than once", [node: key]}}
        )

      errors ->
        {:error, errors}
    end
  end

  defp metadata_errors(question) do
    type = Question.type_name(question)
    options = Question.options(question)

    type_errors =
      if Key.valid?(type),
        do: [],
        else: [type: {"%{node} must declare a valid field type name", [node: question.key]}]

    option_errors =
      case options do
        nil when type not in ["select_one", "select_many", "ranking", "grid"] ->
          []

        options ->
          raw =
            if is_list(options),
              do:
                Enum.map(options, fn
                  %Option{value: value, label: label} -> %{"value" => value, "label" => label}
                  _ -> :invalid
                end),
              else: options

          case Option.list(raw) do
            {:ok, _} -> []
            {:error, {message, opts}} -> [options: {message, opts ++ [node: question.key]}]
          end
      end

    type_errors ++ option_errors
  end

  defp edge_keys(definition) do
    keys = MapSet.new(definition.questions, & &1.key)

    result(
      for key <- Enum.sort(Map.keys(definition.edges)),
          not MapSet.member?(keys, key),
          do: {:questions, {"%{node} has edges but no declared question type", [node: key]}}
    )
  end

  # The referential half of a section: an ordinal naming one the definition
  # does not declare. `EhSurveys.Question` checks that the value is an ordinal
  # and cannot check this, because a question does not know the definition it
  # is in — the same division `entry` is under.
  defp section_keys(definition) do
    declared = length(definition.sections)

    result(
      for %Question{key: key, section: position} <- definition.questions,
          is_integer(position) and position >= declared do
        {:sections,
         {"%{node} is in section %{section}, and this definition declares %{declared}",
          [node: key, section: position, declared: declared]}}
      end
    )
  end

  defp result([]), do: :ok
  defp result(errors), do: {:error, errors}

  defp analyze(graph, sections) do
    dominators = dominators(graph)

    warnings =
      Enum.flat_map(Enum.sort(graph.nodes), fn {key, node} ->
        gate_warnings(graph, node) ++ edge_warnings(graph, key, node.edges, dominators)
      end)

    %__MODULE__{
      graph: graph,
      warnings:
        warnings ++ impossible_nodes(graph, dominators) ++ section_warnings(graph, sections),
      report: report(graph)
    }
  end

  # Both are §9.2's shape — something an author may legitimately intend — and
  # ADR 0011 already named the first for shuffle groups, where "fewer than two
  # nodes" was "harmless, and almost certainly a mistake".
  # Every section the definition **declares**, not every one a question names:
  # a section with nothing in it is a page grouping that groups nothing, and
  # reading the graph alone is exactly how it would go unmentioned.
  defp section_warnings(graph, sections) do
    Enum.flat_map(0..(sections - 1)//1, fn section ->
      members = Graph.members(graph, section)

      thin(section, members) ++ entered_late(graph, section, members)
    end)
  end

  defp thin(section, members) when length(members) < 2 do
    [
      sections:
        {"section %{section} groups %{count} of the definition's questions, and a page of " <>
           "one is what a node already is", [section: section, count: length(members)]}
    ]
  end

  defp thin(_section, _members), do: []

  # A page a route can begin in the middle is a shorter page on that route,
  # which is what `advance/3` reports and is not wrong — but an author who
  # meant three questions together and gets two on one branch should be told
  # where. The head is the member nothing in the section leads to, and a
  # compiled graph guarantees there is exactly one.
  defp entered_late(_graph, _section, []), do: []

  defp entered_late(graph, section, members) do
    inside = MapSet.new(members)
    head = Graph.head(graph, section)

    for {key, node} <- Enum.sort(graph.nodes),
        not MapSet.member?(inside, key),
        %Edge{target: {:node, to}} <- node.edges,
        to != head,
        MapSet.member?(inside, to) do
      {:sections,
       {"%{node} reaches %{to} in section %{section} from outside it, so that route begins " <>
          "the page after %{head}", [node: key, to: to, section: section, head: head]}}
    end
  end

  defp impossible_nodes(graph, dominators) do
    nodes =
      Map.new(graph.nodes, fn {key, node} ->
        states = fn ref -> presence(graph.nodes[ref], MapSet.member?(dominators[key], ref)) end

        {edges, _closed} =
          Enum.reduce(node.edges, {[], false}, fn edge, {edges, closed} ->
            possibilities = values(edge.guard, states)

            if closed or true not in possibilities do
              {edges, closed}
            else
              {[edge | edges], possibilities == [true]}
            end
          end)

        {key, %{node | edges: Enum.reverse(edges)}}
      end)

    reached = Graph.reachable(%{graph | nodes: nodes}, graph.entry) |> MapSet.put(graph.entry)

    for key <- Enum.sort(Map.keys(nodes)),
        not MapSet.member?(reached, key),
        do:
          {:nodes,
           {"%{node} is reachable only through conditions or ordering known to prevent selection",
            [node: key]}}
  end

  # A topological pass intersects predecessor dominators; no route enumeration.
  defp dominators(graph) do
    {_, order} = suffix(graph, graph.entry, %{}, [])

    predecessors =
      Enum.reduce(graph.nodes, %{}, fn {key, node}, acc ->
        Enum.reduce(node.edges, acc, fn
          %Edge{target: {:node, target}}, acc -> Map.update(acc, target, [key], &[key | &1])
          _, acc -> acc
        end)
      end)

    Enum.reduce(order, %{}, fn key, acc ->
      common =
        case Map.get(predecessors, key, []) do
          [] ->
            MapSet.new()

          [first | rest] ->
            Enum.reduce(rest, Map.fetch!(acc, first), fn parent, set ->
              MapSet.intersection(set, Map.fetch!(acc, parent))
            end)
        end

      Map.put(acc, key, MapSet.put(common, key))
    end)
  end

  defp gate_warnings(graph, node) do
    cond do
      node.gate == :blocking and bypass?(graph, graph.entry, node.key, MapSet.new()) ->
        [gate: {"blocking question %{node} can be bypassed", [node: node.key]}]

      node.gate == :required and node.type != "statement" ->
        [
          gate:
            {"a terminal may be reached with required question %{node} unanswered",
             [node: node.key]}
        ]

      true ->
        []
    end
  end

  defp bypass?(_graph, key, key, _seen), do: false

  defp bypass?(graph, key, excluded, _seen) do
    remaining = %{graph | nodes: Map.delete(graph.nodes, excluded)}

    remaining
    |> Graph.reachable(key)
    |> MapSet.put(key)
    |> MapSet.delete(excluded)
    |> Enum.any?(fn reached ->
      Enum.any?(remaining.nodes[reached].edges, &match?(%Edge{target: {:terminal, _}}, &1))
    end)
  end

  defp edge_warnings(graph, key, edges, dominators) do
    {warnings, _shadowed} =
      Enum.reduce(edges, {[], false}, fn edge, {warnings, shadowed} ->
        states = fn ref -> presence(graph.nodes[ref], MapSet.member?(dominators[key], ref)) end
        values = values(edge.guard, states)

        warning =
          cond do
            shadowed ->
              [
                guard:
                  {"edge %{edge} of %{node} is shadowed by an earlier always-true edge",
                   [node: key, edge: edge.ordinal]}
              ]

            true not in values ->
              [
                guard:
                  {"edge %{edge} of %{node} cannot select its target",
                   [node: key, edge: edge.ordinal]}
              ]

            true ->
              unknown_warning(edge, key, states)
          end

        {warnings ++ warning, shadowed or values == [true]}
      end)

    warnings
  end

  defp presence(%{type: type}, _dominates) when type in ["statement", "signature"], do: [:absent]
  defp presence(%{gate: :blocking}, true), do: [:present]
  defp presence(_node, _dominates), do: [:absent, :present]

  defp unknown_warning(%Edge{guard: nil}, _key, _states), do: []

  defp unknown_warning(edge, key, states) do
    refs =
      Enum.filter(Expr.references(edge.guard), fn ref ->
        :absent in states.(ref) and
          :unknown in values(edge.guard, fn other ->
            if other == ref, do: [:absent], else: states.(other)
          end)
      end)

    if refs == [],
      do: [],
      else: [
        guard: {
          "edge %{edge} of %{node} may be unknown because %{refs} may be unanswered or unpresented",
          [node: key, edge: edge.ordinal, refs: refs]
        }
      ]
  end

  defp values(nil, _states), do: [true]

  defp values({:presence, op, ref}, states) do
    Enum.map(states.(ref), fn state -> state == :present == (op == :answered) end)
  end

  defp values({:not, operand}, states),
    do: Enum.map(values(operand, states), &negate/1) |> Enum.uniq()

  defp values({tag, operands}, states) when tag in [:all, :any] do
    Enum.reduce(operands, [tag == :all], fn operand, acc ->
      for(left <- acc, right <- values(operand, states), do: combine(tag, left, right))
      |> Enum.uniq()
    end)
    |> Enum.uniq()
  end

  defp values(leaf, states) do
    [ref] = Expr.references(leaf)

    Enum.flat_map(states.(ref), fn
      :absent -> [:unknown]
      :present -> [true, false]
    end)
  end

  defp negate(:unknown), do: :unknown
  defp negate(value), do: not value
  defp combine(:all, false, _), do: false
  defp combine(:all, _, false), do: false
  defp combine(:any, true, _), do: true
  defp combine(:any, _, true), do: true
  defp combine(_, :unknown, _), do: :unknown
  defp combine(_, _, :unknown), do: :unknown
  defp combine(:all, true, true), do: true
  defp combine(:any, false, false), do: false

  defp report(graph) do
    {memo, _order} = suffix(graph, graph.entry, %{}, [])
    {longest, bound} = memo[graph.entry]
    edges = Enum.flat_map(graph.nodes, fn {_, node} -> node.edges end)
    terminals = for %Edge{target: {:terminal, terminal}} <- edges, do: terminal

    %{
      nodes: map_size(graph.nodes),
      edges: length(edges),
      terminals: length(Enum.uniq(terminals)),
      longest_path: longest,
      path_upper_bound: bound
    }
  end

  defp suffix(graph, key, memo, order) do
    if Map.has_key?(memo, key) do
      {memo, order}
    else
      {lengths, counts, memo, order} =
        Enum.reduce(graph.nodes[key].edges, {[], [], memo, order}, fn
          %Edge{target: {:terminal, _}}, {lengths, counts, memo, order} ->
            {[0 | lengths], [1 | counts], memo, order}

          %Edge{target: {:node, next}}, {lengths, counts, memo, order} ->
            {memo, order} = suffix(graph, next, memo, order)
            {depth, count} = memo[next]
            {[depth | lengths], [count | counts], memo, order}
        end)

      {Map.put(memo, key, {1 + Enum.max(lengths), Enum.sum(counts)}), [key | order]}
    end
  end
end
