defmodule Studio.Channel do
  @moduledoc """
  What a browser form can present, and how its replies become typed values.

  A browser delivers strings and lists of strings. `EhSurveys.FieldType.cast/2`
  accepts the values a type genuinely means. `EhSurveys.Channel` exists exactly
  to keep those two facts apart — one normaliser per medium and one `cast/2`
  per type is *N + M* implementations rather than *N × M*, and this file is the
  *M* of one for the medium ADR 0006 says the library is for.

  ## `field_types: :all`, and it is a claim rather than a shortcut

  `examples/kiosk` lists eleven names, because a tablet at a counter is a
  medium that genuinely cannot present everything. This one says `:all`, and
  that is the same claim `M37`'s second and third criteria make in a different
  register: every type has a render clause, there is no catch-all, and a type
  this screen could not draw would raise rather than quietly appear as a text
  box. A capability list and a renderer that disagree is a definition refused
  at fill time for a reason nobody can see on the screen.

  ## Reprompting writes nothing

  A yes-or-no question handed something that is neither is a `{:reprompt,
  reason}` — not an answer and not an error. The draft's version token does not
  move and the path gains no step (`flow-v1` §6.1.1), which is why a browser
  sending rubbish costs the respondent nothing.

  The reason is **changeset-shaped** — `{template, bindings}`, what
  `EhSurveys.Channel`'s `t:normalized/0` requires — and not a sentence. A bare
  string is refused by the channel contract as "not an outcome of
  `normalize/2`", so the respondent meets a wrapped `{:validation, …}` term
  where a reprompt was meant, attached to the fill rather than to the question.
  Nor does the template carry what was typed: an error message is not a place
  for a respondent's content — trap 58 — so it names what was wanted and the
  screen still has the rejected input in the box.
  """

  @behaviour EhSurveys.Channel

  alias EhSurveys.Channel.Capabilities
  alias EhSurveys.Question

  @name "studio"

  @doc "The medium's name, which is written into every record it produces."
  @spec name() :: String.t()
  def name, do: @name

  @doc false
  @impl EhSurveys.Channel
  def capabilities do
    {:ok, capabilities} =
      Capabilities.new(name: @name, field_types: :all, handwriting: true)

    capabilities
  end

  @doc """
  Turns one reply from a browser form into the value its type means.

  Everything a form sends is a string, a list of strings or a map of them, so
  the clauses here are about spelling rather than about meaning: `"true"` is
  this medium's way of writing `true`, and `""` is its way of sending nothing.
  """
  @impl EhSurveys.Channel
  def normalize(%Question{} = question, raw) do
    case {Question.type_name(question), raw} do
      {yes_or_no, "true"} when yes_or_no in ["boolean", "consent"] ->
        {:ok, true}

      {yes_or_no, "false"} when yes_or_no in ["boolean", "consent"] ->
        {:ok, false}

      {yes_or_no, _given} when yes_or_no in ["boolean", "consent"] ->
        {:reprompt, {"is not yes or no", []}}

      {counted, value} when counted in ["number", "scale"] and is_binary(value) ->
        number(value)

      # A form posts `value[]` for a checkbox group, and an unchecked group
      # sends nothing at all — which the screen turns into `[]` rather than
      # letting the key go missing, because "none selected" is an answer a
      # `min_selected` may legitimately refuse.
      {"select_many", value} when is_list(value) ->
        {:ok, Enum.reject(value, &(&1 == ""))}

      # A ranking arrives as the ordered choices of `top_n` selects, and a
      # blank select is a position nobody filled in.
      {"ranking", value} when is_list(value) ->
        {:ok, Enum.reject(value, &(&1 == ""))}

      # A grid arrives as `value[row] = column`, and a row left alone is a row
      # with no answer rather than a row answered with nothing.
      {"grid", value} when is_map(value) ->
        {:ok, value |> Enum.reject(fn {_row, column} -> column == "" end) |> Map.new()}

      # An empty text box is not an empty answer: it is nothing said, and the
      # type's own `cast/2` decides whether that is allowed.
      {_type, ""} ->
        {:reprompt, {"nothing was entered", []}}

      {_type, value} ->
        {:ok, value}
    end
  end

  defp number(value) do
    case Integer.parse(value) do
      {integer, ""} ->
        {:ok, integer}

      _otherwise ->
        case Float.parse(value) do
          {float, ""} -> {:ok, float}
          _otherwise -> {:reprompt, {"is not a number", []}}
        end
    end
  end
end
