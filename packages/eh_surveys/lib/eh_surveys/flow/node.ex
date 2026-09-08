defmodule EhSurveys.Flow.Node do
  @moduledoc """
  One node: exactly one question, and its ordered outgoing edges.

  §3.1.1 — a node is exactly one question, and there is no other kind of node.
  That single clause is what makes a strictly sequential medium the *simplest*
  case rather than a special one (§10.4): a chat application presents a node,
  and a page-oriented screen is the elaboration.

  ## What a node knows about its question, and what it does not

  Four things, all optional, and all of them only so that the guards *on this
  node's edges* and the outcome recorded *for this node* can be checked:

    * `type` — the stable field-type name, for §4.3.1's table
    * `options` — the declared option values, for §4.3.2
    * `guard_operators` — validated FieldType compatibility data, for host types
    * `gate` — for §6.2.3, which forbids a blocking node from being skipped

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

  defstruct [:key, :edges, type: nil, options: nil, gate: nil, guard_operators: nil]

  @type t :: %__MODULE__{
          key: String.t(),
          edges: [Edge.t()],
          type: String.t() | nil,
          options: [String.t()] | nil,
          guard_operators: map() | nil,
          gate: Gate.t() | nil
        }
end
