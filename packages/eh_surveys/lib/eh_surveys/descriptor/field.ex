defmodule EhSurveys.Descriptor.Field do
  @moduledoc """
  One question as a frontend needs it: what to ask, what may be given, and what
  is held for it now.

  Every member is either a member of `EhSurveys.Question` or something the fill
  knows that the question does not. There is no markup, no CSS class and no
  framework assumption (`docs/design.md` §4), and nothing here says how the
  question should look.

  ## `options` is the author's order, and there is no other

  The library does not randomise questions or answer options (ADR 0011). There
  is no shuffle field here, no permutation, and no seed: `options` is exactly
  what the author declared, in the order they declared it, which is also the
  order `canon-v1` §6.5.3 records.

  ## `config` is the author's declaration, and it is not `options`

  Two members carry overlapping data for one type and neither is removable.
  `options` is the **choice set**, which `canon-v1` §6.5 makes part of the
  record: what the respondent saw, in the author's order, with no shuffle (ADR
  0011). `config` is what `questions.config` holds — the type's own parameters,
  exactly as `EhSurveys.FieldType.config/1` reports them.

  Without it two types cannot be drawn at all. A `grid`'s `options` are its
  **columns**, because §6.5's options are the choice set; its **rows** — what
  was asked — are in `config` and nowhere else. A `scale` keeps its whole range
  there, so a renderer without it cannot tell `1..5` from `0..10`. ADR 0036, and
  `M39` for how long that went unnoticed.

  It is the **whole** config rather than a presentational subset. A host field
  type's config is opaque to this library, which knows only that
  `FieldType.config/1` returns it, so filtering would mean deciding which keys
  matter for every type it has never seen.

  It defaults to `%{}` rather than to `nil`, which is why it is written with a
  default while `options` is not. A type with no parameters has an empty
  declaration; it does not have a missing one. `options` is `nil` for a type
  that has none because `canon-v1` §6.5.4 says so, and nothing says that about
  a config — so a renderer may index this member without checking it, and
  `%Field{}` built by hand cannot produce a shape `t/0` forbids.

  ## `value` and `outcome` are what the draft holds, not what the record will

  A draft keeps answers to questions the respondent is no longer being asked
  (`flow-v1` §6.4.1), so a field can carry a value that completion will prune.
  That is deliberate: a respondent who goes back to a branch finds their work,
  and the pruning happens once, at completion.
  """

  alias EhSurveys.FieldType
  alias EhSurveys.Gate
  alias EhSurveys.Outcome
  alias EhSurveys.Question

  @enforce_keys [:key, :type, :label, :gate]

  defstruct [:key, :type, :label, :gate, :options, :value, :outcome, hint: nil, config: %{}]

  @typedoc "An option, as `canon-v1` §6.5 carries it."
  @type option :: %{value: String.t(), label: String.t()}

  @type t :: %__MODULE__{
          key: String.t(),
          type: String.t(),
          label: String.t(),
          hint: String.t() | nil,
          gate: Gate.t(),
          options: [option()] | nil,
          config: map(),
          value: term() | nil,
          outcome: Outcome.t() | nil
        }

  @doc """
  Describes a question, with whatever the draft holds for it.

  ## Examples

      iex> alias EhSurveys.{Descriptor.Field, FieldType, Question}
      iex> {:ok, question} = Question.new(%{
      ...>   key: "colour", label: "Favourite colour", gate: :required,
      ...>   type: %FieldType.SelectOne{options: [
      ...>     %FieldType.Option{value: "red", label: "Red"},
      ...>     %FieldType.Option{value: "blue", label: "Blue"}]}})
      iex> field = Field.for(question, "red", :answered)
      iex> {field.type, field.gate, field.value, Enum.map(field.options, & &1.value)}
      {"select_one", :required, "red", ["red", "blue"]}

  A grid's rows are what was asked and reach a renderer only through `config`:

      iex> alias EhSurveys.{Descriptor.Field, FieldType, Question}
      iex> {:ok, grid} = FieldType.Grid.from_config(%{
      ...>   "rows" => [%{"value" => "morning", "label" => "Morning"}],
      ...>   "columns" => [%{"value" => "yes", "label" => "Yes"}]})
      iex> {:ok, question} = Question.new(%{
      ...>   key: "doses", label: "When did you take it?", gate: :required, type: grid})
      iex> field = Field.for(question, nil, nil)
      iex> {Enum.map(field.options, & &1.value), field.config["rows"]}
      {["yes"], [%{"value" => "morning", "label" => "Morning"}]}

  """
  @spec for(Question.t(), term(), Outcome.t() | nil) :: t()
  def for(%Question{} = question, value, outcome) do
    %__MODULE__{
      key: question.key,
      type: Question.type_name(question),
      label: question.label,
      hint: question.hint,
      gate: question.gate,
      options: options(question),
      config: FieldType.config(question.type),
      value: value,
      outcome: outcome
    }
  end

  defp options(question) do
    case Question.options(question) do
      nil -> nil
      options -> Enum.map(options, &%{value: &1.value, label: &1.label})
    end
  end

  @doc """
  Whether this field solicits a value at all.

  False for `statement` and `signature` (`canon-v1` §6.4.2), which is what
  tells a renderer to show text or a drawing surface rather than an input.

  ## Examples

      iex> alias EhSurveys.{Descriptor.Field, FieldType, Question}
      iex> {:ok, question} = Question.new(%{
      ...>   key: "terms", label: "The terms", gate: :optional, type: %FieldType.Statement{}})
      iex> question |> Field.for(nil, nil) |> Field.solicits_answer?()
      false

  """
  @spec solicits_answer?(t()) :: boolean()
  def solicits_answer?(%__MODULE__{type: type}), do: FieldType.Loader.solicits_value?(type)
end
