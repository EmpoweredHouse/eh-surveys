defmodule EhSurveys.Flow.Node do
  @moduledoc """
  One node: exactly one question, and its ordered outgoing edges.

  §3.1.1 — a node is exactly one question, and there is no other kind of node.
  That single clause is what makes a strictly sequential medium the *simplest*
  case rather than a special one (§10.4): a chat application presents a node,
  and a page-oriented screen is the elaboration.

  ## What a node knows about its question, and what it does not

  Five things, all optional. Four of them are there only so that the guards *on
  this node's edges* and the outcome recorded *for this node* can be checked:

    * `type` — the stable field-type name, for §4.3.1's table
    * `options` — the declared option values, for §4.3.2
    * `guard_operators` — validated FieldType compatibility data, for host types
    * `gate` — for §6.2.3, which forbids a blocking node from being skipped

  The fifth is `section`, the ordinal of the `EhSurveys.Section` this node
  shares a page with, or `nil`. It is here for a different reason: §10.1 leaves
  how many nodes a renderer shows at once outside this specification, and a
  page is only well defined where no edge inside it carries a guard — so the
  grouping has to be visible to the compiler that checks that and to
  `EhSurveys.Flow.advance/3`, which reports the page. It is **not** the
  section's title: no text a respondent reads is in the graph, because none of
  it is in the record (`EhSurveys.Section`).

  It does not hold the question. A label, a hint and a field-type struct belong
  to the definition, and duplicating them here would give a fill two sources
  for the same fact. `EhSurveys.Flow.Graph.nodes/2` fills these values in from a
  list of `EhSurveys.Question`, which is the only place the two shapes meet.

  A node with `type: nil` is **untyped**, which is a real state while a form is
  being authored rather than an oversight to be defaulted away. Its guards are
  checked for grammar and references, and not against a table that needs a type
  nobody has stated yet.
  """

  alias EhSurveys.Flow.Edge
  alias EhSurveys.Gate

  @enforce_keys [:key, :edges]

  defstruct [
    :key,
    :edges,
    type: nil,
    options: nil,
    gate: nil,
    guard_operators: nil,
    section: nil
  ]

  @type t :: %__MODULE__{
          key: String.t(),
          edges: [Edge.t()],
          type: String.t() | nil,
          options: [String.t()] | nil,
          guard_operators: map() | nil,
          gate: Gate.t() | nil,
          section: non_neg_integer() | nil
        }
end
