defmodule EhSurveys.ChatChannel do
  @moduledoc false
  # A medium that reads one line of text at a time, which is the case
  # `flow-v1` §10.4 calls the simplest one. It exists to exercise
  # `EhSurveys.Channel` with something that actually normalises: the whole
  # point of `normalize/2` is ADR 0005's "maybe" to a yes/no question, and a
  # channel that returns its argument unchanged would not test it.
  #
  # It declares no handwriting and a ceiling of three options, so a definition
  # carrying a signature or a longer option list is refused before a respondent
  # meets it.

  @behaviour EhSurveys.Channel

  alias EhSurveys.Channel.Capabilities
  alias EhSurveys.FieldType
  alias EhSurveys.Question

  @yes ~w(y yes yeah yep)
  @no ~w(n no nope nah)

  @impl EhSurveys.Channel
  def capabilities do
    {:ok, capabilities} =
      Capabilities.new(
        name: "chat",
        field_types: ~w(boolean consent statement text long_text number scale select_one),
        handwriting: false,
        option_limit: 3
      )

    capabilities
  end

  @impl EhSurveys.Channel
  def normalize(%Question{} = question, raw) when is_binary(raw) do
    normalize_reply(Question.type_name(question), question, raw, String.downcase(String.trim(raw)))
  end

  def normalize(_question, raw), do: {:ok, raw}

  @impl EhSurveys.Channel
  def render(descriptor, _opts) do
    case EhSurveys.Descriptor.asking(descriptor) do
      nil -> "Thank you."
      field -> field.label
    end
  end

  defp normalize_reply(type, _question, _raw, reply) when type in ~w(boolean consent) do
    cond do
      reply in @yes -> {:ok, true}
      reply in @no -> {:ok, false}
      true -> {:reprompt, {"reply %{options}", [options: "YES or NO"]}}
    end
  end

  defp normalize_reply("number", _question, _raw, reply) do
    case Float.parse(reply) do
      {number, ""} -> {:ok, number}
      _not_a_number -> {:reprompt, {"reply with a number", []}}
    end
  end

  # A chat reply names an option by its label, because nobody types a stored
  # value into a message. Matching on the label is the one-per-medium half of
  # the *N + M* split: the type still casts a value, and only the medium knows
  # that a person answering by text says "North" and not `"north"`.
  defp normalize_reply("select_one", question, _raw, reply) do
    options = Question.options(question) || []

    case Enum.find(options, &(String.downcase(&1.label) == reply)) do
      %FieldType.Option{value: value} -> {:ok, value}
      nil -> {:reprompt, {"reply with one of %{options}", [options: labels(options)]}}
    end
  end

  # Everything else keeps the reply exactly as it was typed. Downcasing a name
  # or a free-text note to normalise a yes/no would be a medium corrupting the
  # answers it was meant to translate.
  defp normalize_reply(_type, _question, raw, _reply), do: {:ok, raw}

  defp labels(options), do: Enum.map_join(options, ", ", & &1.label)
end
