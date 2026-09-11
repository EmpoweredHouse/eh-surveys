defmodule EhSurveys.Flow do
  @moduledoc """
  Sequencing a fill from the answers given, and recording the route it took.

  This is `spec/flow-v1.md`, and it applies at **every** assurance level,
  including a form whose bytes are never hashed: branching is survey behaviour,
  not evidentiary machinery. Two functions carry it — `compile/1` turns a
  definition's edges into a graph and refuses the ones §9.1 says must not be
  publishable, and `traverse/3` walks a compiled graph and produces the path.

  ## Why the path is what matters

  §1.2 asks for a record precise enough that a reader holding only the path and
  the definition can reconstruct what was presented and in what order. §6.3.3
  says what that buys: absent, `:skipped` and `:refused` are three different
  facts, and a record that collapses any two of them has destroyed the
  information it exists to hold. A question nobody was shown is not a question
  somebody declined.

  ## Determinism, and the two rules that produce it

  §1.3 makes determinism a requirement rather than a quality goal: the same
  answers **must** produce the same path in every implementation and at every
  point in the future. Two rules do the work, and neither requires an author to
  be clever:

    * edges are **ordered** and the first whose guard is `true` wins (§3.2.3)
    * every node is **total** — its last edge carries no guard (§3.2.4)

  Together they make evaluation deterministic *without* requiring guards to be
  mutually exclusive, which §3.2.5 rejects for a reason worth repeating:
  authors cannot be relied upon to write provably disjoint conditions, and a
  specification demanding it would be one real definitions violate silently.

  ## Presentation is not sequence

  This module decides the sequence of nodes and nothing about how many of them
  a screen shows at once (§10.1). A renderer may present one node, a page, or
  the whole form; the path records the nodes presented in traversal order
  whatever the screen did (§10.3).

  What it does say is which nodes a renderer *may* show together, because
  §10.2 lets it show "a whole page of nodes whose presentation grouping
  matches" and the grouping has to come from the definition rather than from
  the renderer. `EhSurveys.Section` is that grouping and `advance/3` reports
  it: the page is in `EhSurveys.Flow.Position`, the path is not affected by it,
  and `traverse/3` does not know it exists.

  ## Examples

      iex> alias EhSurveys.Flow
      iex> {:ok, graph} = Flow.compile(%{entry: "is_adult", nodes: %{
      ...>   "is_adult" => %{type: "boolean", edges: [
      ...>     %{guard: ["eq", "is_adult", false], target: {:node, "guardian"}},
      ...>     %{target: {:node, "consent"}}]},
      ...>   "guardian" => %{edges: [%{target: {:node, "consent"}}]},
      ...>   "consent" => %{edges: [%{target: {:terminal, "done"}}]}}})
      iex> {:ok, traversal} = Flow.traverse(graph, %{"is_adult" => true, "consent" => true}, %{})
      iex> Enum.map(traversal.path, & &1.question)
      ["is_adult", "consent"]
      iex> traversal.terminal
      "done"

  """

  alias EhSurveys.FieldType.Loader
  alias EhSurveys.Flow.Edge
  alias EhSurveys.Flow.Expr
  alias EhSurveys.Flow.Graph
  alias EhSurveys.Flow.Node
  alias EhSurveys.Flow.Position
  alias EhSurveys.Flow.Step
  alias EhSurveys.Flow.Traversal
  alias EhSurveys.Gate
  alias EhSurveys.Outcome

  # The one type name traversal has to recognise: §6.2.2 makes `presented` the
  # only outcome a statement may carry, and the only outcome it may carry.
  # `EhSurveys.FieldType.Loader` reserves the built-in names, so no host type
  # can be a statement under another spelling.
  @statement "statement"

  # The specification this module implements, as a stored record names it
  # (`canon-v1` §6.3). It is a constant rather than a configuration: a change
  # is `flow-v2`, with its own module and its own vector set.
  @version "flow-v1"

  @typedoc "An error in the shape a changeset uses."
  @type error :: Graph.error()

  @doc """
  The flow specification this module implements.

  A record names the version its path was produced under, and §11.3 obliges a
  reader to apply the version the record names — so this is the string that
  goes into `submissions.flow_version` and, from `:sealed` up, into the payload
  (`canon-v1` §6.3). `EhSurveys.Canonical.V1.canon_version/0` is its
  counterpart for the encoding.

  ## Examples

      iex> EhSurveys.Flow.version()
      "flow-v1"

  """
  @spec version() :: String.t()
  def version, do: @version

  @doc """
  Compiles a graph from `:entry` and `:nodes`, or returns every reason it is
  not a graph. See `EhSurveys.Flow.Graph` for the checks and for the reading of
  §4.2.2 they apply.

  ## Examples

      iex> EhSurveys.Flow.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{edges: [%{guard: ["eq", "a", true], target: {:terminal, "done"}}]}}})
      {:error,
       [
         edges: {"the last edge of %{node} carries a guard, so the node is not total",
          [node: "a", edge: 0]}
       ]}

  """
  @spec compile(map() | keyword()) :: {:ok, Graph.t()} | {:error, [error()]}
  defdelegate compile(attrs), to: Graph

  @doc """
  Walks a compiled graph, producing the path, the terminal reached and the
  pruned answer set.

  `answers` maps a question key to the value given for it. `outcomes` records
  what happened at a node that was presented without being answered — a key
  absent from both is `:skipped` if it is reached, and a node that is not
  reached appears in neither the path nor the result.

  An outcome overrides the answer set for evaluation as well as for the record:
  §2.2 makes a question that was presented and then skipped or refused
  *unanswered*, whatever a draft is still holding for it, and §6.4.1 explicitly
  permits a draft to hold such a value so a respondent who changes a gating
  answer does not lose work.

  Two rules are enforced here rather than at compile, because both are about
  the outcome rather than the graph: a `:blocking` node must not be recorded as
  `:skipped` or `:refused` (§6.2.3), and a `statement` may carry no outcome but
  `:presented` (§6.2.2).

  Raises `EhSurveys.Flow.Error` for the comparison §5.3.4 says cannot arise,
  which a compiled graph makes unreachable for every node whose type is
  declared. See that module for why this one condition is raised rather than
  returned.

  ## Examples

      iex> alias EhSurveys.Flow
      iex> {:ok, graph} = Flow.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{edges: [
      ...>     %{guard: ["eq", "a", true], target: {:node, "b"}},
      ...>     %{target: {:terminal, "bypassed"}}]},
      ...>   "b" => %{edges: [%{target: {:terminal, "done"}}]}}})
      iex> {:ok, traversal} = Flow.traverse(graph, %{"a" => false, "b" => "stale"}, %{})
      iex> {traversal.terminal, traversal.answers}
      {"bypassed", %{"a" => false}}

  """
  @spec traverse(Graph.t(), %{optional(String.t()) => term()}, %{
          optional(String.t()) => Outcome.t()
        }) :: {:ok, Traversal.t()} | {:error, [error()]}
  def traverse(%Graph{} = graph, answers, outcomes)
      when is_map(answers) and is_map(outcomes) do
    with {:ok, position} <- walk_from_entry(graph, answers, outcomes, :complete) do
      Position.traversal(position)
    end
  end

  @doc """
  Walks as far as the recorded outcomes reach, and says what is being asked
  next.

  `traverse/3` is the question a finished fill asks — what path did these
  answers produce — and it gives every reached node an outcome, so a node
  nobody has answered yet comes back `:skipped`. Halfway through a fill that is
  wrong: the respondent has not passed the question over, they have not got to
  it. So this walks the same graph under the same rules and **stops** at the
  first reached node with no recorded outcome, returning an
  `EhSurveys.Flow.Position`.

  Everything else is `traverse/3`'s: the same three-valued evaluator, the same
  first-match edge selection (§5.5), the same refusal of a `:blocking` node
  recorded as skipped and of a `statement` recorded as anything but presented.
  A statement is **not** presented automatically here — it is a node the
  respondent has to be shown, so the fill stops at it until something records
  that it was.

  There is no cursor: the steps are recomputed from the entry every time, which
  is what makes a changed branching answer reroute the fill rather than leave a
  stale path behind. `EhSurveys.Flow.Position` says what that costs and buys.

  ## Examples

      iex> alias EhSurveys.Flow
      iex> {:ok, graph} = Flow.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{type: "boolean", edges: [
      ...>     %{guard: ["eq", "a", false], target: {:terminal, "bypassed"}},
      ...>     %{target: {:node, "b"}}]},
      ...>   "b" => %{edges: [%{target: {:terminal, "done"}}]}}})
      iex> {:ok, position} = Flow.advance(graph, %{"a" => true}, %{"a" => :answered})
      iex> {position.next, Enum.map(position.steps, & &1.question)}
      {{:question, "b"}, ["a"]}
      iex> {:ok, position} = Flow.advance(graph, %{"a" => false}, %{"a" => :answered})
      iex> position.next
      {:terminal, "bypassed"}

  """
  @spec advance(Graph.t(), %{optional(String.t()) => term()}, %{
          optional(String.t()) => Outcome.t()
        }) :: {:ok, Position.t()} | {:error, [error()]}
  def advance(%Graph{} = graph, answers, outcomes)
      when is_map(answers) and is_map(outcomes) do
    walk_from_entry(graph, answers, outcomes, :incremental)
  end

  @doc """
  The position an **earlier page** would be described from, without walking
  anywhere and without moving anything.

  `advance/3` answers where a fill *is*. This answers what a page it has
  already passed *was*, which is the read a Back button needs: `flow-v1` §6.4.1
  retains a draft's answers "so that a respondent who changes a gating answer
  and returns does not lose work", and until now nothing here could take them
  back.

  The position returned is the one given with `page` and `section` recomputed
  for `key`; `steps` and `answers` are untouched. So a descriptor built from it
  draws the earlier page's questions against the fill's **real** path and the
  draft's real progress — the fill is exactly where it was, and a caller
  comparing `advance/3` before and after sees nothing move.

  `key` must name a question on the path — one of `position.steps`. Two nodes
  are deliberately not on it. The node being asked *now* has no step yet, and
  `advance/3`'s own position already is that page. And a node a reroute has
  **abandoned** is no longer on this route: the draft still keeps its answer
  (§6.4.1) and `EhSurveys.Fill.complete/2` will prune it (§6.4.2), but its page
  has no prefix on the current path to be computed from, so there is no
  honest answer to give. Both are `{:error, errors}`.

  ## Examples

      iex> alias EhSurveys.Flow
      iex> {:ok, graph} = Flow.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{section: 0, edges: [%{target: {:node, "b"}}]},
      ...>   "b" => %{section: 1, edges: [%{target: {:terminal, "done"}}]}}})
      iex> {:ok, position} = Flow.advance(graph, %{"a" => 1}, %{"a" => :answered})
      iex> position.page
      ["b"]
      iex> {:ok, back} = Flow.page_at(graph, position, "a")
      iex> {back.page, back.section, Enum.map(back.steps, & &1.question)}
      {["a"], 0, ["a"]}
      iex> Flow.page_at(graph, position, "b")
      {:error, [question: {"%{node} is not on the path", [node: "b"]}]}

  """
  @spec page_at(Graph.t(), Position.t(), String.t()) ::
          {:ok, Position.t()} | {:error, [error()]}
  def page_at(%Graph{} = graph, %Position{} = position, key) when is_binary(key) do
    # `steps` is in traversal order, so everything before the step that records
    # `key` is exactly the path the walk held when it reached it — which is the
    # only thing `page/3` needs besides the node, and the reason this is a seam
    # rather than a second traversal. It is reversed because a path under
    # construction is held most-recent-first.
    case Enum.split_while(position.steps, &(&1.question != key)) do
      {_whole_path, []} ->
        {:error, [question: {"%{node} is not on the path", [node: key]}]}

      {behind, _from_key_on} ->
        {page, section} = page(graph, Enum.reverse(behind), {:question, key})

        {:ok, %Position{position | next: {:question, key}, page: page, section: section}}
    end
  end

  defp walk_from_entry(graph, answers, outcomes, mode) do
    with :ok <- known_keys(graph, answers, outcomes),
         :ok <- known_outcomes(outcomes) do
      walk(graph, graph.entry, answers, outcomes, [], %{}, mode)
    end
  end

  defp known_keys(graph, answers, outcomes) do
    errors =
      unknown(graph, answers, :answers, "an answer") ++
        unknown(graph, outcomes, :outcomes, "an outcome")

    if errors == [], do: :ok, else: {:error, errors}
  end

  # Keyed by the field it came from, not by whichever field was handier: the
  # changeset shape exists so a host can render an error beside the input that
  # caused it, and an outcome reported against the answers is worse than no
  # field at all.
  defp unknown(graph, given, field, what) do
    for key <- given |> Map.keys() |> Enum.sort(), not Map.has_key?(graph.nodes, key) do
      {field, {"%{what} was given for %{key}, which is not a node", [what: what, key: key]}}
    end
  end

  defp known_outcomes(outcomes) do
    errors =
      for {key, outcome} <- Enum.sort(outcomes), not Outcome.outcome?(outcome) do
        {:outcomes, {"%{outcome} is not an outcome of %{key}", [outcome: outcome, key: key]}}
      end

    if errors == [], do: :ok, else: {:error, errors}
  end

  defp walk(graph, key, answers, outcomes, path, recorded, mode) do
    node = Map.fetch!(graph.nodes, key)

    case outcome(node, answers, outcomes, mode) do
      :none ->
        {:ok, position(graph, path, {:question, key}, recorded)}

      outcome ->
        case outcome_errors(node, outcome) ++ missing_answer(node, outcome, answers) do
          [] -> step(graph, node, outcome, answers, outcomes, path, recorded, mode)
          errors -> {:error, errors}
        end
    end
  end

  defp position(graph, path, next, recorded) do
    {page, section} = page(graph, path, next)

    %Position{
      steps: Enum.reverse(path),
      next: next,
      page: page,
      section: section,
      answers: prune(graph, recorded)
    }
  end

  # The page is the whole run of the node's section, from wherever this route
  # entered it — so a respondent who has answered the second of three
  # questions is still being asked all three, rather than the two the walk has
  # left to reach. The members already behind come off the path, which is the
  # only record of where the route came in; the members still ahead are the
  # section's chain, which a compiled graph guarantees is unguarded and
  # therefore does not depend on an answer.
  defp page(_graph, _path, {:terminal, _name}), do: {[], nil}

  defp page(graph, path, {:question, key}) do
    case Map.fetch!(graph.nodes, key) do
      %Node{section: nil} ->
        {[key], nil}

      %Node{section: section} ->
        behind =
          path
          |> Enum.take_while(&(Map.fetch!(graph.nodes, &1.question).section == section))
          |> Enum.reverse()
          |> Enum.map(& &1.question)

        {behind ++ Graph.chain(graph, key), section}
    end
  end

  defp missing_answer(%Node{key: key, type: type}, :answered, answers)
       when type not in ["statement", "signature"] do
    if Map.has_key?(answers, key),
      do: [],
      else: [answers: {"%{node} is answered but has no value", [node: key]}]
  end

  defp missing_answer(_node, _outcome, _answers), do: []

  defp step(graph, node, outcome, answers, outcomes, path, recorded, mode) do
    recorded = record(recorded, node, outcome, answers)
    edge = select(node.edges, recorded)
    path = [%Step{question: node.key, edge: edge.ordinal, outcome: outcome} | path]

    case edge.target do
      {:terminal, terminal} ->
        {:ok, position(graph, path, {:terminal, terminal}, recorded)}

      {:node, next} ->
        walk(graph, next, answers, outcomes, path, recorded, mode)
    end
  end

  # §6.1.2: the outcome is determined *before* the outgoing edges are
  # evaluated, which is what makes a node's own answer available to its own
  # guards — the ordinary case, per §4.2.3.
  defp outcome(%Node{key: key, type: type}, answers, outcomes, mode) do
    cond do
      Map.has_key?(outcomes, key) -> Map.fetch!(outcomes, key)
      Map.has_key?(answers, key) -> :answered
      mode == :incremental -> :none
      type == @statement -> :presented
      true -> :skipped
    end
  end

  defp outcome_errors(%Node{} = node, outcome) do
    gate_errors(node, outcome) ++ statement_errors(node, outcome)
  end

  defp gate_errors(%Node{gate: nil}, _outcome), do: []

  defp gate_errors(%Node{gate: gate, key: key}, outcome) do
    if Gate.permits_outcome?(gate, outcome) do
      []
    else
      # Named from the gate rather than asserting "is blocking": the refusal
      # comes from `EhSurveys.Gate`, which documents the rule generally, and a
      # message that states its own reason cannot drift away from it.
      [
        {:outcomes,
         {"%{node} is %{gate}, which does not permit the outcome %{outcome}",
          [node: key, gate: gate, outcome: outcome]}}
      ]
    end
  end

  defp statement_errors(%Node{type: @statement, key: key}, outcome) when outcome != :presented do
    [
      {:outcomes,
       {"%{node} is a statement, so it can only be presented, not %{outcome}",
        [node: key, outcome: outcome]}}
    ]
  end

  defp statement_errors(%Node{type: type, key: key}, :presented)
       when is_binary(type) and type != @statement do
    [
      {:outcomes,
       {"%{node} is a %{type}, and only a statement is presented", [node: key, type: type]}}
    ]
  end

  defp statement_errors(_node, _outcome), do: []

  # §2.2: only an answered node is answered. A value the draft retained for a
  # node that was skipped or refused is not in the answer set the guards see,
  # and is not in the record either.
  defp record(recorded, %Node{key: key}, :answered, answers) do
    case Map.fetch(answers, key) do
      {:ok, value} -> Map.put(recorded, key, value)
      :error -> recorded
    end
  end

  defp record(recorded, _node, _outcome, _answers), do: recorded

  # Splitting the last edge off is not an optimisation: §3.2.4 guarantees it is
  # unguarded, so selection is total by construction and there is no branch
  # here for "no edge matched" to be wrong in.
  defp select(edges, answers) do
    {guarded, [default]} = Enum.split(edges, -1)

    Enum.find(guarded, default, fn %Edge{guard: guard} ->
      Expr.evaluate(guard, answers) == true
    end)
  end

  defp prune(graph, recorded) do
    Map.filter(recorded, fn {key, _value} -> solicits_value?(graph, key) end)
  end

  defp solicits_value?(graph, key) do
    case Map.fetch!(graph.nodes, key) do
      %Node{type: nil} -> true
      %Node{type: type} -> Loader.solicits_value?(type)
    end
  end
end
