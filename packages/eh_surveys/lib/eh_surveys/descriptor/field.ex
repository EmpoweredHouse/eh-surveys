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

  defstruct [:key, :type, :label, :gate, :options, :value, :outcome, hint: nil]

  @typedoc "An option, as `canon-v1` §6.5 carries it."
  @type option :: %{value: String.t(), label: String.t()}

  @type t :: %__MODULE__{
          key: String.t(),
          type: String.t(),
          label: String.t(),
          hint: String.t() | nil,
          gate: Gate.t(),
          options: [option()] | nil,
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
