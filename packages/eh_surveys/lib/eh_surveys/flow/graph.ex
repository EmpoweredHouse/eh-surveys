defmodule EhSurveys.Flow.Graph do
  @moduledoc """
  The compiled graph: an entry node, and nodes carrying ordered outgoing edges.

  `spec/flow-v1.md` §8.1 permits an implementation to accept more than one
  authoring syntax, and requires every one of them to compile to *this* — the
  evaluator, the analyser and the path see the graph and nothing else. §8.2
  says why in one line: two runtime models mean two sets of edge cases.

  ## What compiling refuses

  Every check here is an error in §9.1's table, which means a definition
  carrying one **must not** be publishable. They are applied at compile rather
  than at traversal because each of them describes a form that can never behave
  correctly, not an answer that happens to be wrong:

    * a cycle (§3.4.1) — this version has no representation for presenting a
      node twice, which is why `canon-v1` §6.6.5 forbids a repeated key on the
      path
    * a node not reachable from the entry — it can never be presented, so the
      author meant something else
    * a node whose last edge carries a guard (§3.2.4), or which has no edges at
      all — evaluation could fall off the end
    * a guard outside the grammar (§4.1.1), referencing something that is not a
      node (§4.2.1), or referencing one that cannot have been answered yet
      (§4.2.2)
    * a guard whose literal is incompatible with the referenced question's type
      (§4.3.1) or is not one of its declared options (§4.3.2)
    * an empty membership list (§4.1.3)

  One check here is **not** in §9.1's table, and it is not in `flow-v1` at all:
  the questions of one `EhSurveys.Section` must form a single unguarded chain.
  §10.1 leaves how many nodes a renderer shows at once outside that
  specification, so a page is this library's own structure and its rule is this
  library's own — but it is a rule about a form that can never behave
  correctly, which is why it is here with the others rather than a warning.
  §10.2 is what makes it necessary: a renderer may show "a whole page of nodes
  whose presentation grouping matches", and question 3 cannot be shown beside
  question 2 when question 2's answer decides whether 3 is reached at all.

  Convergence is **not** a cycle (§3.4.2) and is fully permitted: many branches
  targeting one node, with a shared tail after them, is the ordinary shape of a
  real form.

  ## Reading §4.2.2

  "A guard on an edge out of node *N* MUST NOT reference a node that is
  unreachable at or before *N*." Two readings are available and they differ for
  a reference to a node on a **sibling branch** — one that is reached on some
  routes to *N* and not on others.

  This implementation takes the reading the clause's own justification gives.
  §9.1 rejects a forward reference because "it can only ever be `unknown`", and
  a sibling-branch reference is not that: on the routes that pass through it,
  it is determinable. So the error is exactly the literal one — the reference
  must be *N* itself (§4.2.3, the ordinary case) or a node from which *N* is
  reachable — and a guard that is `unknown` because its branch was not taken
  falls through to the default edge, which §5.5.3 says expresses precisely the
  right thing: none of the stated conditions was established.

  The alternative reading, requiring the reference to lie on *every* route to
  *N*, would reject the commonest branching form there is: ask a question on
  one branch, converge, and consult the answer later. §3.4.2 blesses exactly
  that shape.

  The cost is that §5.5.4's summary — that an `unknown` at selection time means
  a question was reached and left unanswered — has a second cause under this
  reading: a question that was not reached at all. `M14`'s analyser warns about
  both, which is where §9.2 puts a thing an author may legitimately intend.

  `docs/adr/0009` records the decision in full, including what was given up.
  """

  alias EhSurveys.FieldType
  alias EhSurveys.Flow.Edge
  alias EhSurveys.Flow.Expr
  alias EhSurveys.Flow.Node
  alias EhSurveys.Gate
  alias EhSurveys.Key
  alias EhSurveys.Question

  @enforce_keys [:entry, :nodes]

  defstruct [:entry, :nodes]

  @type t :: %__MODULE__{entry: String.t(), nodes: %{String.t() => Node.t()}}

  @typedoc """
  An error in the shape a changeset uses, so a host renders and translates it
  the way it renders its own. The node and edge an error is about travel in the
  options rather than in the message, because a reader needs both and a
  translator needs neither.
  """
  @type error :: {atom(), {String.t(), keyword()}}

  @typedoc "One edge as it is handed to `compile/1`, with an unparsed guard."
  @type edge_attrs :: %{optional(:guard) => term(), target: Edge.target()}

  @typedoc "One node as it is handed to `compile/1`."
  @type node_attrs :: %{
          optional(:type) => String.t() | nil,
          optional(:options) => [String.t()] | nil,
          optional(:gate) => Gate.t() | nil,
          optional(:guard_operators) => map(),
          optional(:section) => non_neg_integer() | nil,
          edges: [edge_attrs()]
        }

  @doc """
  Compiles a graph, or returns every reason it is not one.

  `attrs` carries only `:entry` and `:nodes`, a map of key to `t:node_attrs/0`.
  Unknown graph attributes are rejected, including shuffle declarations. The
  library does not implement the optional shuffle feature (ADR 0011).

  Checks run in five passes and stop at the first pass that fails, because each
  needs the one before it to hold: a target cannot be resolved before the
  guards parse, reachability cannot be computed before the targets resolve,
  §4.2.2 cannot be decided before reachability, and a section is not a chain
  worth describing until its members' edges resolve. Within a pass every error
  is reported, so an author fixing a form sees all of one kind at once.
  """
  @spec compile(map() | keyword()) :: {:ok, t()} | {:error, [error()]}
  def compile(attrs) do
    case as_map(attrs) do
      {:ok, attrs} -> compile_attributes(attrs)
      :error -> {:error, [graph: {"must be a map or keyword list", []}]}
    end
  end

  defp compile_attributes(attrs) do
    entry = Map.get(attrs, :entry)
    raw = Map.get(attrs, :nodes)

    with :ok <- attribute_names(attrs),
         {:ok, nodes} <- shape(entry, raw),
         :ok <- structure(entry, nodes),
         :ok <- acyclic_and_reachable(entry, nodes),
         graph = %__MODULE__{entry: entry, nodes: nodes},
         :ok <- guards(graph),
         :ok <- segments(graph) do
      {:ok, graph}
    end
  end

  defp attribute_names(attrs) do
    errors =
      for key <- Enum.sort(Map.keys(attrs)), key not in [:entry, :nodes] do
        {:graph, {"unsupported graph attribute %{attribute}", [attribute: key]}}
      end

    if errors == [], do: :ok, else: {:error, errors}
  end

  @doc """
  Builds the `:nodes` map `compile/1` expects from edges grouped by their
  source key and the questions of a definition.

  This is the one place a `t:EhSurveys.Question.t/0` and a graph node meet: the
  metadata a node knows about its question — the field-type name, the
  declared option values, guard compatibility and the gate — are read off the question here and
  nowhere else. A key with no matching question stays untyped.

  ## Examples

      iex> alias EhSurveys.{FieldType, Flow, Question}
      iex> {:ok, question} = Question.new(%{
      ...>   key: "is_adult", label: "Are you 18 or older?", gate: :blocking,
      ...>   type: %FieldType.Boolean{}})
      iex> edges = %{"is_adult" => [%{target: {:terminal, "done"}}]}
      iex> nodes = Flow.Graph.nodes(edges, [question])
      iex> nodes["is_adult"].type
      "boolean"

  """
  @spec nodes(%{optional(String.t()) => [edge_attrs()]}, [Question.t()]) :: %{
          optional(String.t()) => node_attrs()
        }
  def nodes(edges, questions) do
    by_key = Map.new(questions, &{&1.key, &1})

    Map.new(edges, fn {key, node_edges} ->
      {key, node_attrs(node_edges, Map.get(by_key, key))}
    end)
  end

  @doc """
  What each node declares about its question, in the shape `check/2` reads.

  ## Examples

      iex> {:ok, graph} = EhSurveys.Flow.Graph.compile(%{
      ...>   entry: "a", nodes: %{"a" => %{edges: [%{target: {:terminal, "done"}}]}}})
      iex> EhSurveys.Flow.Graph.metadata(graph)
      %{"a" => %{type: nil, options: nil}}

  """
  @spec metadata(t()) :: %{optional(String.t()) => Expr.metadata()}
  def metadata(%__MODULE__{nodes: nodes}) do
    Map.new(nodes, fn {key, node} ->
      metadata = %{type: node.type, options: node.options}

      metadata =
        if node.guard_operators == nil,
          do: metadata,
          else: Map.put(metadata, :guard_operators, node.guard_operators)

      {key, metadata}
    end)
  end

  @doc """
  The keys reachable from `key` by following edges. `key` itself is included
  only if the graph leads back to it, which a compiled graph never does, and a
  key that is not a node of this graph reaches nothing.

  ## Examples

      iex> {:ok, graph} = EhSurveys.Flow.Graph.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{edges: [%{target: {:node, "b"}}]},
      ...>   "b" => %{edges: [%{target: {:terminal, "done"}}]}}})
      iex> EhSurveys.Flow.Graph.reachable(graph, "a")
      MapSet.new(["b"])

  """
  @spec reachable(t(), String.t()) :: MapSet.t(String.t())
  def reachable(%__MODULE__{nodes: nodes}, key),
    do: nodes |> seen_from(key) |> Map.keys() |> MapSet.new()

  defp node_attrs(edges, nil),
    do: %{edges: edges, type: nil, options: nil, gate: nil, section: nil}

  defp node_attrs(edges, %Question{} = question) do
    %{
      edges: edges,
      type: FieldType.name(question.type),
      options: option_values(FieldType.options(question.type)),
      guard_operators: FieldType.guard_operators(question.type),
      gate: question.gate,
      section: question.section
    }
  end

  defp option_values(nil), do: nil
  defp option_values(options), do: Enum.map(options, & &1.value)

  defp shape(entry, raw) when is_map(raw) and map_size(raw) > 0 do
    errors = entry_errors(entry)

    {nodes, node_errors} =
      Enum.reduce(raw, {%{}, []}, fn {key, attrs}, {nodes, errors} ->
        case node(key, attrs) do
          {:ok, node} -> {Map.put(nodes, key, node), errors}
          {:error, node_errors} -> {nodes, errors ++ node_errors}
        end
      end)

    case errors ++ node_errors do
      [] -> {:ok, nodes}
      errors -> {:error, errors}
    end
  end

  defp shape(_entry, _raw) do
    {:error, [{:nodes, {"a graph has at least one node", []}}]}
  end

  defp entry_errors(entry) do
    if Key.valid?(entry) do
      []
    else
      [{:entry, {"the entry must be a key matching %{pattern}", [pattern: Key.pattern()]}}]
    end
  end

  defp node(key, given) do
    case as_map(given) do
      {:ok, attrs} ->
        validated_node(key, attrs)

      :error ->
        {:error,
         [
           {:nodes,
            {"%{node} is %{given}, and a node is %{shape}",
             [node: key, given: given, shape: "a map carrying :edges"]}}
         ]}
    end
  end

  # A map, or the keyword list a caller may have written it as. Nothing else:
  # `Map.new/1` over a list of edges raises, and a raise out of a function whose
  # contract is an error list is the defect this project keeps finding. The
  # shape most likely to arrive here wrongly is the *input* of `nodes/2` rather
  # than its output, which deserves a sentence rather than an exception.
  defp as_map(term) when is_map(term) and not is_struct(term), do: {:ok, term}

  defp as_map(term) when is_list(term) do
    if Keyword.keyword?(term), do: {:ok, Map.new(term)}, else: :error
  end

  defp as_map(_term), do: :error

  defp validated_node(key, attrs) do
    errors =
      key_errors(key) ++
        type_errors(key, attrs) ++
        options_errors(key, attrs) ++
        gate_errors(key, attrs) ++ support_errors(key, attrs) ++ section_errors(key, attrs)

    case {errors, edges(key, Map.get(attrs, :edges))} do
      {[], {:ok, edges}} ->
        {:ok,
         %Node{
           key: key,
           edges: edges,
           type: Map.get(attrs, :type),
           options: Map.get(attrs, :options),
           guard_operators: Map.get(attrs, :guard_operators),
           gate: Map.get(attrs, :gate),
           section: Map.get(attrs, :section)
         }}

      {errors, {:ok, _edges}} ->
        {:error, errors}

      {errors, {:error, edge_errors}} ->
        {:error, errors ++ edge_errors}
    end
  end

  defp key_errors(key) do
    if Key.valid?(key) do
      []
    else
      [{:nodes, {"%{key} is not a key matching %{pattern}", [key: key, pattern: Key.pattern()]}}]
    end
  end

  defp type_errors(key, attrs) do
    case Map.get(attrs, :type) do
      nil -> []
      type when is_binary(type) -> []
      type -> [{:type, {"the type of %{node} is a name, not %{type}", [node: key, type: type]}}]
    end
  end

  defp options_errors(key, attrs) do
    case Map.get(attrs, :options) do
      nil ->
        []

      options when is_list(options) ->
        if Enum.all?(options, &is_binary/1) do
          []
        else
          [{:options, {"the options of %{node} are strings", [node: key]}}]
        end

      other ->
        [{:options, {"the options of %{node} are a list, not %{given}", [node: key, given: other]}}]
    end
  end

  defp support_errors(key, attrs) do
    case Map.fetch(attrs, :guard_operators) do
      :error ->
        []

      {:ok, support} ->
        case validate_support(Map.get(attrs, :type), support) do
          {:ok, _} -> []
          {:error, {message, opts}} -> [guard_operators: {message, opts ++ [node: key]}]
        end
    end
  end

  defp validate_support(type, support) do
    with :ok <- EhSurveys.Flow.GuardSupport.validate(support),
         do: EhSurveys.Flow.GuardSupport.resolve(type, support)
  end

  defp section_errors(key, attrs) do
    case Map.get(attrs, :section) do
      nil ->
        []

      position when is_integer(position) and position >= 0 ->
        []

      other ->
        [
          {:section,
           {"the section of %{node} is an ordinal, not %{given}", [node: key, given: other]}}
        ]
    end
  end

  defp gate_errors(key, attrs) do
    case Map.get(attrs, :gate) do
      nil ->
        []

      gate ->
        if Gate.gate?(gate) do
          []
        else
          [{:gate, {"%{gate} is not a gate of %{node}", [gate: gate, node: key]}}]
        end
    end
  end

  defp edges(key, raw) when is_list(raw) and raw != [] do
    raw
    |> Enum.with_index()
    |> Enum.reduce({[], []}, fn {attrs, ordinal}, {edges, errors} ->
      case edge(key, ordinal, attrs) do
        {:ok, edge} -> {[edge | edges], errors}
        {:error, error} -> {edges, errors ++ [error]}
      end
    end)
    |> case do
      {edges, []} -> {:ok, Enum.reverse(edges)}
      {_edges, errors} -> {:error, errors}
    end
  end

  defp edges(key, raw) when is_nil(raw) or raw == [] do
    {:error, [{:edges, {"%{node} has no outgoing edges, so it is not total", [node: key]}}]}
  end

  defp edges(key, raw) do
    {:error, [{:edges, {"the edges of %{node} are a list, not %{given}", [node: key, given: raw]}}]}
  end

  defp edge(key, ordinal, given) do
    case as_map(given) do
      {:ok, attrs} ->
        with {:ok, target} <- target(key, ordinal, Map.get(attrs, :target)),
             {:ok, guard} <- guard(key, ordinal, Map.get(attrs, :guard)) do
          {:ok, %Edge{ordinal: ordinal, target: target, guard: guard}}
        end

      :error ->
        {:error,
         {:edges, {"edge %{edge} of %{node} is %{given}", [node: key, edge: ordinal, given: given]}}}
    end
  end

  defp target(_key, _ordinal, {:node, to}) when is_binary(to), do: {:ok, {:node, to}}

  defp target(_key, _ordinal, {:terminal, to}) when is_binary(to) and to != "",
    do: {:ok, {:terminal, to}}

  defp target(key, ordinal, given) do
    {:error,
     {:target,
      {"edge %{edge} of %{node} targets %{given}, which is neither a node nor a terminal",
       [node: key, edge: ordinal, given: given]}}}
  end

  defp guard(_key, _ordinal, nil), do: {:ok, nil}

  defp guard(key, ordinal, raw) do
    case Expr.parse(raw) do
      {:ok, expr} -> {:ok, expr}
      {:error, {message, opts}} -> {:error, {:guard, {message, opts ++ [node: key, edge: ordinal]}}}
    end
  end

  defp structure(entry, nodes) do
    errors =
      missing_entry(entry, nodes) ++
        Enum.flat_map(nodes, fn {key, node} ->
          unresolved_targets(nodes, key, node) ++ totality(key, node)
        end)

    if errors == [], do: :ok, else: {:error, errors}
  end

  defp missing_entry(entry, nodes) do
    if Map.has_key?(nodes, entry) do
      []
    else
      [{:entry, {"the entry %{entry} is not a node", [entry: entry]}}]
    end
  end

  defp unresolved_targets(nodes, key, node) do
    for %Edge{ordinal: ordinal, target: {:node, to}} <- node.edges, not Map.has_key?(nodes, to) do
      {:target,
       {"edge %{edge} of %{node} targets %{to}, which is not a node",
        [node: key, edge: ordinal, to: to]}}
    end
  end

  defp totality(key, node) do
    case List.last(node.edges) do
      %Edge{guard: nil} ->
        []

      %Edge{ordinal: ordinal} ->
        [
          {:edges,
           {"the last edge of %{node} carries a guard, so the node is not total",
            [node: key, edge: ordinal]}}
        ]
    end
  end

  defp acyclic_and_reachable(entry, nodes) do
    case cycle(nodes) do
      nil -> unreachable(entry, nodes)
      key -> {:error, [{:nodes, {"%{node} is reachable from itself", [node: key]}}]}
    end
  end

  defp unreachable(entry, nodes) do
    reached = Map.put(seen_from(nodes, entry), entry, true)

    case nodes |> Map.keys() |> Enum.sort() |> Enum.reject(&Map.has_key?(reached, &1)) do
      [] ->
        :ok

      orphans ->
        {:error,
         for key <- orphans do
           {:nodes, {"%{node} is not reachable from the entry", [node: key]}}
         end}
    end
  end

  # Depth-first, with two maps rather than two MapSets: `path` is the branch
  # currently being descended and `done` is every node already cleared. A key
  # met again on its own branch is a cycle; one met again after it cleared is
  # convergence, and §3.4.2 permits that.
  @spec cycle(%{optional(String.t()) => Node.t()}) :: String.t() | nil
  defp cycle(nodes) do
    Enum.reduce_while(Map.keys(nodes), %{}, fn key, done ->
      case visit(nodes, key, %{}, done) do
        {:cycle, at} -> {:halt, at}
        {:ok, done} -> {:cont, done}
      end
    end)
    |> case do
      done when is_map(done) -> nil
      key -> key
    end
  end

  @spec visit(%{optional(String.t()) => Node.t()}, String.t(), %{optional(String.t()) => true}, %{
          optional(String.t()) => true
        }) :: {:cycle, String.t()} | {:ok, %{optional(String.t()) => true}}
  defp visit(nodes, key, path, done) do
    cond do
      Map.has_key?(path, key) -> {:cycle, key}
      Map.has_key?(done, key) -> {:ok, done}
      true -> descend(nodes, key, Map.put(path, key, true), done)
    end
  end

  @spec descend(%{optional(String.t()) => Node.t()}, String.t(), %{optional(String.t()) => true}, %{
          optional(String.t()) => true
        }) :: {:cycle, String.t()} | {:ok, %{optional(String.t()) => true}}
  defp descend(nodes, key, path, done) do
    nodes
    |> targets(key)
    |> Enum.reduce_while({:ok, done}, fn to, {:ok, done} ->
      case visit(nodes, to, path, done) do
        {:cycle, at} -> {:halt, {:cycle, at}}
        {:ok, done} -> {:cont, {:ok, done}}
      end
    end)
    |> case do
      {:cycle, at} -> {:cycle, at}
      {:ok, done} -> {:ok, Map.put(done, key, true)}
    end
  end

  @spec seen_from(%{optional(String.t()) => Node.t()}, String.t()) :: %{
          optional(String.t()) => true
        }
  defp seen_from(nodes, key), do: walk(nodes, targets(nodes, key), %{})

  @spec walk(%{optional(String.t()) => Node.t()}, [String.t()], %{optional(String.t()) => true}) ::
          %{optional(String.t()) => true}
  defp walk(_nodes, [], seen), do: seen

  defp walk(nodes, [key | rest], seen) do
    if Map.has_key?(seen, key) do
      walk(nodes, rest, seen)
    else
      walk(nodes, targets(nodes, key) ++ rest, Map.put(seen, key, true))
    end
  end

  @spec targets(%{optional(String.t()) => Node.t()}, String.t()) :: [String.t()]
  defp targets(nodes, key) do
    case Map.fetch(nodes, key) do
      {:ok, node} -> for %Edge{target: {:node, to}} <- node.edges, do: to
      :error -> []
    end
  end

  @doc """
  The keys of one section, sorted.

  A compiled graph's sections are chains, so `chain/2` is what a caller
  wanting them in the order they are asked should use; this is the membership,
  which is what a check about the whole set needs, and it is sorted so that
  what such a check reports does not depend on a map's order.

  ## Examples

      iex> {:ok, graph} = EhSurveys.Flow.Graph.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{section: 0, edges: [%{target: {:node, "b"}}]},
      ...>   "b" => %{section: 0, edges: [%{target: {:terminal, "done"}}]}}})
      iex> EhSurveys.Flow.Graph.members(graph, 0)
      ["a", "b"]

  """
  @spec members(t(), non_neg_integer()) :: [String.t()]
  def members(%__MODULE__{nodes: nodes}, section) when is_integer(section),
    do: member_keys(nodes, section)

  @doc """
  The first question of a section: the one no other question of it leads to.

  A compiled graph has exactly one, which is the property `compile/1` checks,
  so this is total for any section the graph declares. `nil` for a section it
  does not.

  ## Examples

      iex> {:ok, graph} = EhSurveys.Flow.Graph.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{section: 0, edges: [%{target: {:node, "b"}}]},
      ...>   "b" => %{section: 0, edges: [%{target: {:terminal, "done"}}]}}})
      iex> EhSurveys.Flow.Graph.head(graph, 0)
      "a"

  """
  @spec head(t(), non_neg_integer()) :: String.t() | nil
  def head(%__MODULE__{nodes: nodes}, section) when is_integer(section) do
    keys = member_keys(nodes, section)

    reached =
      for key <- keys, to = successor(nodes, Map.fetch!(nodes, key)), into: MapSet.new(), do: to

    Enum.find(keys, &(not MapSet.member?(reached, &1)))
  end

  @doc """
  The run of nodes from `key` to the end of its section, in the order they are
  asked.

  `[key]` for a node in no section, and for the last node of one. A compiled
  graph guarantees this is the whole rest of the page: every member of a
  section but its last has exactly one outgoing edge, unguarded, to the next,
  so nothing an answer can do shortens the run.

  ## Examples

      iex> {:ok, graph} = EhSurveys.Flow.Graph.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{section: 0, edges: [%{target: {:node, "b"}}]},
      ...>   "b" => %{section: 0, edges: [%{target: {:terminal, "done"}}]}}})
      iex> EhSurveys.Flow.Graph.chain(graph, "a")
      ["a", "b"]
      iex> EhSurveys.Flow.Graph.chain(graph, "b")
      ["b"]

  """
  @spec chain(t(), String.t()) :: [String.t()]
  def chain(%__MODULE__{nodes: nodes}, key) do
    case Map.fetch(nodes, key) do
      {:ok, node} -> Enum.reverse(follow(nodes, node, [key]))
      :error -> []
    end
  end

  defp follow(nodes, node, collected) do
    case successor(nodes, node) do
      nil -> collected
      next -> follow(nodes, Map.fetch!(nodes, next), [next | collected])
    end
  end

  # The one edge that keeps a page together: a node with exactly one outgoing
  # edge, unguarded, targeting another node of the same section. Anything else
  # ends the run — which is why `compile/1` permits at most one such node per
  # section, and why `advance/3` can report a page without consulting an answer.
  @spec successor(%{optional(String.t()) => Node.t()}, Node.t()) :: String.t() | nil
  defp successor(_nodes, %Node{section: nil}), do: nil

  defp successor(nodes, %Node{section: section, edges: [%Edge{guard: nil, target: target}]}) do
    with {:node, to} <- target,
         %Node{section: ^section} <- Map.get(nodes, to) do
      to
    else
      _other -> nil
    end
  end

  defp successor(_nodes, %Node{}), do: nil

  # A section must be one unguarded run, and the two ways it can fail to be one
  # are reported separately because they are different mistakes. Reaching a
  # question of your own section by anything but a single unguarded edge is the
  # commoner one and names the culprit, so where it fires it is reported alone:
  # a section split by a guarded edge would otherwise also be reported as two
  # runs, and the second sentence would send the author to the wrong node.
  #
  # The choice is made **per section**, not once for the graph. Suppressing
  # section 2's split because section 1 had a guarded edge would tell an author
  # about one defect, take a republication, and then tell them about the other.
  defp segments(%__MODULE__{nodes: nodes}) do
    sections =
      for {_key, %Node{section: section}} <- nodes, not is_nil(section), uniq: true, do: section

    errors = Enum.flat_map(Enum.sort(sections), &segment_errors(nodes, &1))

    if errors == [], do: :ok, else: {:error, errors}
  end

  defp segment_errors(nodes, section) do
    case broken_links(nodes, section) do
      [] -> split_runs(nodes, section)
      errors -> errors
    end
  end

  defp broken_links(nodes, section) do
    for key <- member_keys(nodes, section),
        node = Map.fetch!(nodes, key),
        is_nil(successor(nodes, node)),
        reached = same_section_targets(nodes, node, section),
        reached != [] do
      {:sections,
       {"%{node} is in section %{section} and reaches %{reached} in it, but not by one " <>
          "unguarded edge; a page is well defined only where no edge inside it decides " <>
          "whether the next question is asked", [node: key, section: section, reached: reached]}}
    end
  end

  defp same_section_targets(nodes, %Node{edges: edges}, section) do
    Enum.sort(
      Enum.uniq(for %Edge{target: {:node, to}} <- edges, member?(nodes, to, section), do: to)
    )
  end

  # With one node per section having at most one successor and the graph
  # already known to be acyclic, a single node that nothing in the section
  # leads to is enough to make the section a path covering all of it. So this
  # is the whole of the second check.
  defp split_runs(nodes, section) do
    keys = member_keys(nodes, section)

    reached =
      for key <- keys, to = successor(nodes, Map.fetch!(nodes, key)), into: MapSet.new(), do: to

    case Enum.reject(keys, &MapSet.member?(reached, &1)) do
      [_one] ->
        []

      heads ->
        [
          {:sections,
           {"section %{section} is not one run: %{nodes} are each asked with no question of " <>
              "the section before them", [section: section, nodes: heads]}}
        ]
    end
  end

  defp member_keys(nodes, section) do
    Enum.sort(for {key, %Node{section: ^section}} <- nodes, do: key)
  end

  defp member?(nodes, key, section) do
    match?(%Node{section: ^section}, Map.get(nodes, key))
  end

  defp guards(%__MODULE__{nodes: nodes} = graph) do
    metadata = metadata(graph)

    errors =
      Enum.flat_map(nodes, fn {key, node} ->
        Enum.flat_map(node.edges, &guard_errors(graph, metadata, key, &1))
      end)

    if errors == [], do: :ok, else: {:error, errors}
  end

  defp guard_errors(_graph, _metadata, _key, %Edge{guard: nil}), do: []

  defp guard_errors(graph, metadata, key, %Edge{guard: guard, ordinal: ordinal}) do
    case reference_errors(graph, key, ordinal, Expr.references(guard)) do
      [] -> compatibility_errors(metadata, key, ordinal, guard)
      errors -> errors
    end
  end

  defp reference_errors(graph, key, ordinal, references) do
    Enum.flat_map(references, fn ref ->
      cond do
        not Map.has_key?(graph.nodes, ref) ->
          [
            {:guard, {"%{ref} is not a node", [ref: ref, node: key, edge: ordinal]}}
          ]

        ref == key or Map.has_key?(seen_from(graph.nodes, ref), key) ->
          []

        true ->
          [
            {:guard,
             {"%{ref} cannot have been answered at %{node}, so the guard can only be unknown",
              [ref: ref, node: key, edge: ordinal]}}
          ]
      end
    end)
  end

  defp compatibility_errors(metadata, key, ordinal, guard) do
    case Expr.check(guard, metadata) do
      :ok -> []
      {:error, {message, opts}} -> [{:guard, {message, opts ++ [node: key, edge: ordinal]}}]
    end
  end
end
