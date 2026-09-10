defmodule EhSurveys.Flow.Position do
  @moduledoc """
  Where a fill has got to: the steps behind it, and what comes next.

  `EhSurveys.Flow.traverse/3` answers a question about a fill that is over —
  what path did these answers produce. A fill in progress needs the other
  question, and it is not the same one: *given what has been recorded so far,
  which node is being asked now?* `EhSurveys.Flow.advance/3` answers it, and
  this is the answer.

  ## Why the difference is not cosmetic

  `traverse/3` gives every reached node an outcome, so a node nobody has
  answered yet is `:skipped` — correct at completion, and wrong halfway
  through, where the respondent has simply not got there. So `advance/3` stops
  at the first reached node with no recorded outcome, and `next` says which one
  it is.

  ## `next` is one question and `page` is every question being asked

  §10.1 gives this library the sequence of nodes and leaves how many a renderer
  shows at once to the renderer — but which of them *may* be shown together is
  the definition's, through `EhSurveys.Section`. So `next` names the node the
  walk stopped at, which is what a medium presenting one question at a time
  wants, and `page` is every question being asked with it, in traversal order.

  `page` is `[]` at a terminal, `[key]` for a node in no section, and the whole
  run of a section otherwise — from wherever the route entered it, which is why
  it is computed while walking rather than looked up. A compiled graph makes
  the run unguarded, so no answer can shorten it and every question on it is
  genuinely being asked. `section` is that section's ordinal, and `nil`
  whenever the page is one unsectioned question or empty.

  The path is untouched by all of this. §10.2 says the choice "does not change
  the path", and §10.3 says a renderer showing several nodes at once must still
  record them in traversal order — which is what recording them from the walk
  rather than from the screen gives, for nothing.

  ## There is no cursor

  `steps` is recomputed from the entry on every call, never accumulated. That
  is the whole answer to what happens when a respondent changes a branching
  answer: the route is derived again from the answers as they now stand, the
  steps after the change are recomputed, and a node the new route no longer
  reaches simply has no step. Its answer stays in the draft (`flow-v1` §6.4.1)
  and is not in `answers` here, so returning to the old branch costs the
  respondent nothing and leaving it records nothing.

  A stored cursor would have to be invalidated by hand at exactly that moment,
  and the failure of forgetting is silent: a path listing a node the answers no
  longer route through.

  ## When it is over

  `next` is `{:terminal, name}` when the traversal reached an ending, and
  `traversal/1` is then the `EhSurveys.Flow.Traversal` a record is completed
  from. Until then `traversal/1` refuses, naming the node still being asked —
  which is what stops a fill being completed in the middle.
  """

  alias EhSurveys.Flow.Step
  alias EhSurveys.Flow.Traversal

  @enforce_keys [:steps, :next, :answers, :page, :section]

  defstruct [:steps, :next, :answers, :page, :section]

  @typedoc """
  The node being asked now, or the terminal the traversal reached.
  """
  @type next :: {:question, String.t()} | {:terminal, String.t()}

  @typedoc "An error in the shape a changeset uses."
  @type error :: {atom(), {String.t(), keyword()}}

  @type t :: %__MODULE__{
          steps: [Step.t()],
          next: next(),
          page: [String.t()],
          section: non_neg_integer() | nil,
          answers: %{optional(String.t()) => term()}
        }

  @doc """
  Whether the traversal has reached a terminal.

  ## Examples

      iex> alias EhSurveys.Flow
      iex> {:ok, graph} = Flow.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{edges: [%{target: {:terminal, "done"}}]}}})
      iex> {:ok, position} = Flow.advance(graph, %{}, %{})
      iex> Flow.Position.complete?(position)
      false

  """
  @spec complete?(t()) :: boolean()
  def complete?(%__MODULE__{next: {:terminal, _name}}), do: true
  def complete?(%__MODULE__{next: {:question, _key}}), do: false

  @doc """
  The question being asked now, or `nil` once a terminal has been reached.

  ## Examples

      iex> alias EhSurveys.Flow
      iex> {:ok, graph} = Flow.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{edges: [%{target: {:terminal, "done"}}]}}})
      iex> {:ok, position} = Flow.advance(graph, %{}, %{})
      iex> Flow.Position.question(position)
      "a"

  """
  @spec question(t()) :: String.t() | nil
  def question(%__MODULE__{next: {:question, key}}), do: key
  def question(%__MODULE__{next: {:terminal, _name}}), do: nil

  @doc """
  Every question being asked now, in traversal order.

  `[]` once a terminal has been reached. One key where the node being asked is
  in no section, and the whole remaining run of the section otherwise —
  `question/1` is the first of them.

  ## Examples

      iex> alias EhSurveys.Flow
      iex> {:ok, graph} = Flow.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{section: 0, edges: [%{target: {:node, "b"}}]},
      ...>   "b" => %{section: 0, edges: [%{target: {:terminal, "done"}}]}}})
      iex> {:ok, position} = Flow.advance(graph, %{}, %{})
      iex> Flow.Position.page(position)
      ["a", "b"]

  """
  @spec page(t()) :: [String.t()]
  def page(%__MODULE__{page: page}), do: page

  @doc """
  The section the page belongs to, or `nil` when the node being asked is in
  none.

  It is the section's **ordinal**, which is its identity
  (`EhSurveys.Section`); the title is not in the graph, because no text a
  respondent reads is.

  ## Examples

      iex> alias EhSurveys.Flow
      iex> {:ok, graph} = Flow.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{section: 2, edges: [%{target: {:terminal, "done"}}]}}})
      iex> {:ok, position} = Flow.advance(graph, %{}, %{})
      iex> Flow.Position.section(position)
      2

  """
  @spec section(t()) :: non_neg_integer() | nil
  def section(%__MODULE__{section: section}), do: section

  @doc """
  The terminal reached, or `nil` while the fill is still being asked.
  """
  @spec terminal(t()) :: String.t() | nil
  def terminal(%__MODULE__{next: {:terminal, name}}), do: name
  def terminal(%__MODULE__{next: {:question, _key}}), do: nil

  @doc """
  The traversal a completed position describes, or the reason it is not one
  yet.

  The refusal is the check that a fill cannot be completed early, and it names
  the node still outstanding rather than saying only that something is
  missing — because at a desk the useful sentence is which question is left.

  ## Examples

      iex> alias EhSurveys.Flow
      iex> {:ok, graph} = Flow.compile(%{entry: "a", nodes: %{
      ...>   "a" => %{edges: [%{target: {:terminal, "done"}}]}}})
      iex> {:ok, position} = Flow.advance(graph, %{}, %{})
      iex> Flow.Position.traversal(position)
      {:error, [path: {"has not reached a terminal; %{node} is still being asked", [node: "a"]}]}

  """
  @spec traversal(t()) :: {:ok, Traversal.t()} | {:error, [error()]}
  def traversal(%__MODULE__{next: {:terminal, name}} = position) do
    {:ok, %Traversal{path: position.steps, terminal: name, answers: position.answers}}
  end

  def traversal(%__MODULE__{next: {:question, key}}) do
    {:error, [path: {"has not reached a terminal; %{node} is still being asked", [node: key]}]}
  end
end
