defmodule Kiosk.Channel do
  @moduledoc """
  The medium, declared: a tablet on a counter, with a pen.

  `EhSurveys.Channel` is three callbacks and no more, because ADR 0005 rejected
  the plugin surface this could have been. A channel is asked what it can
  present and how a reply from it becomes a typed value; it starts nothing,
  holds nothing between calls and is never told who is filling.

  ## What declaring one buys over passing the name

  `EhSurveys.Runner.start/3` takes `:channel` as a module **or** a plain name.
  A name is written into the record and nothing else happens. A module buys two
  things:

    * a definition carrying a question this medium cannot show is refused
      **before the fill opens**, rather than in the middle of somebody's
      answers. This kiosk says it can capture handwriting, which is what makes
      a `:signed` form fillable on it at all.
    * one normaliser per medium instead of one per medium **and** type. The
      `EhSurveys.FieldType` protocol keeps one `cast/2` per type; this keeps
      the spellings a tablet delivers. *N × M* becomes *N + M*.

  ## A reply that is neither an answer nor a fault

  `"maybe"` to a yes-or-no question is the canonical case (ADR 0005), and a
  tablet produces it the moment a control is mis-wired or a stale screen posts
  something nobody meant. Modelled as an error, every adapter reinvents
  re-prompting; modelled as an answer, the record is corrupted. So it is
  neither: `{:reprompt, reason}` goes out, **nothing is recorded**, the draft's
  version token does not move, and the path gains no step. `flow-v1` §6.1.1
  records a node's outcome and never the attempts to obtain one, so any number
  of reprompts leaves the record identical.
  """

  @behaviour EhSurveys.Channel

  alias EhSurveys.Channel.Capabilities
  alias EhSurveys.Question

  @name "kiosk"

  @doc "The medium's name, as `canon-v1` §6.2.1 writes it into every record."
  @spec name() :: String.t()
  def name, do: @name

  @doc """
  What a tablet on a counter can physically present.

  `option_limit` is a real constraint rather than a decoration: a list of
  twenty options on a tablet at arm's length is a list nobody reads, and a
  definition that carries one is refused here rather than discovered there.
  """
  @impl EhSurveys.Channel
  def capabilities do
    {:ok, capabilities} =
      Capabilities.new(
        name: @name,
        field_types: ~w(boolean select_one select_many text long_text number date consent
          signature statement scale),
        handwriting: true,
        option_limit: 8
      )

    capabilities
  end

  @doc """
  Turns what the screen sent into what the field type means.

  Everything arrives as a string, because that is what a form control gives
  you. A value the type will accept as it stands is passed through untouched.
  """
  @impl EhSurveys.Channel
  def normalize(%Question{} = question, raw) do
    case {Question.type_name(question), raw} do
      {yes_or_no, "true"} when yes_or_no in ["boolean", "consent"] -> {:ok, true}
      {yes_or_no, "false"} when yes_or_no in ["boolean", "consent"] -> {:ok, false}
      {yes_or_no, given} when yes_or_no in ["boolean", "consent"] -> ask_again(given)
      {counted, value} when counted in ["number", "scale"] and is_binary(value) -> number(value)
      {_type, value} -> {:ok, value}
    end
  end

  defp ask_again(given) do
    {:reprompt, {"needs to be yes or no, and this screen sent %{given}", [given: given]}}
  end

  defp number(value) do
    case Integer.parse(String.trim(value)) do
      {number, ""} -> {:ok, number}
      _otherwise -> {:reprompt, {"needs to be a whole number, not %{given}", [given: value]}}
    end
  end
end
