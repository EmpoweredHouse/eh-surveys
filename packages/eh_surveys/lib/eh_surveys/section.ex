defmodule EhSurveys.Section do
  @moduledoc """
  A declaration that a run of questions is asked **together**: a page.

  `spec/flow-v1.md` §10.1 gives this library the sequence of nodes and leaves
  to the renderer how many of them it shows at once. That is right, and on its
  own it leaves a gap: with nothing in the definition saying which questions
  belong together, two hosts of the same form group it two ways and the
  grouping is versioned nowhere. A section closes that gap and closes nothing
  else — it says which questions share a page and says nothing about how the
  page looks.

  ## A section is a page boundary, not a heading

  This is the decision the module exists to hold, and it is the reason
  `title` and `description` are documented here rather than only typed.

  `spec/canon-v1.md` §6.5 is exhaustive about what a record holds for a
  question — `gate`, `hint`, `label`, `options`, `type` — and §6.1.1 makes all
  fifteen payload members always present. The payload is frozen forever, so **a
  section's title cannot reach the record without a `canon-v2`**, and it does
  not reach it here.

  That matters, because §6.5.2 gives the reason `hint` *is* in the payload:
  guidance text can be load-bearing in a dispute. A heading reading "the
  following questions concern the person you care for, not you" is exactly that
  kind of text, and a record that did not carry it would be the thing §6.5.1
  exists to prevent.

  So the line is drawn once, and it is not negotiable:

    * anything the **respondent reads and may later have to prove they read**
      is an `EhSurveys.FieldType.Statement` node. A statement presents text,
      solicits nothing, carries its label and hint into the payload and appears
      on the path with the outcome `presented` — "the respondent read this
      before answering the next three" is already recordable and already
      provable.
    * a **section** says only *these questions are asked together*. Its `title`
      and `description` are presentation text, they travel in
      `EhSurveys.Descriptor` so a renderer can draw the page, and they are
      **not in the record**.

  An author with text that has to be provable writes a statement. An author
  with a caption over three fields writes a section. Putting the first in a
  section loses it from the record, and this documentation is the warning.

  ## Its ordinal is its identity

  A section has no key. `docs/design.md` §2.2 stores sections as
  `definition_id · position · title · description`, and a question points at
  one through `questions.section_position` — so the section's position in
  `EhSurveys.Definition`'s `sections` list *is* the thing a question names.
  Two sections with the same title are two sections.

  The ordinal is an identity and not a claim about order: which question is
  asked when is the graph's answer and only the graph's (§10.3). A definition
  whose section 1 is traversed before its section 0 is unusual and is not
  wrong.

  ## A page is an unguarded segment

  In a branching graph a page is well defined only where **no edge inside it
  carries a guard**: question 3 cannot be shown beside question 2 when question
  2's answer decides whether 3 is reached at all. So the members of a section
  must form one linear chain, each of them but the last having exactly one
  outgoing edge, unguarded, to the next.

  `EhSurveys.Flow.Graph` checks that when it compiles, which means it is
  checked at publication with every other structural rule. ADR 0011 described
  the same shape for shuffle groups — "a set of nodes that form an unguarded
  linear chain" — and although shuffle was removed on a product decision, the
  structure a page needs is the one that description named.
  """

  @enforce_keys [:title]

  defstruct [:title, description: nil]

  @type t :: %__MODULE__{title: String.t(), description: String.t() | nil}

  @typedoc "An error in the shape a changeset uses."
  @type error :: {atom(), {String.t(), keyword()}}

  @doc """
  Builds a section.

  Raises `ArgumentError` without a title: a page grouping with nothing to call
  it is not a section a renderer can draw, and there is no defensible default.

  ## Examples

      iex> EhSurveys.Section.new(%{title: "About you"})
      {:ok, %EhSurveys.Section{title: "About you", description: nil}}

      iex> EhSurveys.Section.new(%{title: ""})
      {:error, [title: {"must be text a renderer can show", []}]}

  """
  @spec new(keyword() | map()) :: {:ok, t()} | {:error, [error()]}
  def new(attrs) do
    section = struct!(__MODULE__, attrs)

    case validate(section) do
      [] -> {:ok, section}
      errors -> {:error, errors}
    end
  end

  @doc """
  Every reason a term is not a usable section, in the shape a changeset uses.

  `[]` means it is one. Public because `EhSurveys.Definition` validates the
  sections it carries without rebuilding them, the way it validates everything
  else it was handed.

  ## Examples

      iex> EhSurveys.Section.validate(%EhSurveys.Section{title: "About you"})
      []

      iex> EhSurveys.Section.validate(%{title: "About you"})
      [sections: {"must be a %{struct}", [struct: EhSurveys.Section]}]

  """
  @spec validate(term()) :: [error()]
  def validate(%__MODULE__{} = section) do
    title =
      if is_binary(section.title) and section.title != "" do
        []
      else
        [title: {"must be text a renderer can show", []}]
      end

    description =
      if is_nil(section.description) or
           (is_binary(section.description) and section.description != "") do
        []
      else
        [description: {"must be text, or absent", []}]
      end

    title ++ description
  end

  def validate(_other), do: [sections: {"must be a %{struct}", [struct: __MODULE__]}]
end
