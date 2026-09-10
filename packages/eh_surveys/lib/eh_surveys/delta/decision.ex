defmodule EhSurveys.Delta.Decision do
  @moduledoc """
  What a delta decided about one question key, and why.

  Five outcomes, and they are five rather than a boolean because the decision
  `EhSurveys.Delta` makes is not *do we have an answer* but *may this record
  say the respondent gave it*. Two independent gates decide that, and a reader
  is owed which one closed.

  ## The outcomes

    * `:carried` — the same question, and the previous answer still casts under
      this version's field type. `value` holds it, already cast, and
      `EhSurveys.Delta.answers/1` collects it for a seed.
    * `:changed` — the question's own `canon-v1` §6.5 members moved, so an
      answer carried into it would make the new record assert that somebody
      answered text they never saw. Asked again; the old answer is in
      `previous` as context, and deliberately not in `value`.
    * `:unacceptable` — the same question, and the previous answer no longer
      casts. That is a rule change rather than a wording change — `config` is
      not in the payload, so a tightened `min_length` moves no §6.5 member —
      and it is reported apart from `:changed` because an author looking at a
      delta wants to know which of the two happened.
    * `:unanswered` — this version asks it and the previous record has no
      answer: a new key, one the old route never reached, or one that was
      reached and skipped, refused or merely presented. `was` tells those
      apart, and is `nil` for a key that was never on the path.
    * `:gone` — the previous record answered it and this version does not
      declare it. Nothing to ask; `previous` says what is being dropped.

  A `statement` and a `signature` solicit no stored value at all
  (`canon-v1` §6.4.2), so they are `:unanswered` on every delta. That is why
  the outcome is not called `:new`: a signature that has been in the form for
  three versions is not new, and it does have to be given again — a signature
  is a declaration of intent about a document, and replaying one is the
  falsification this module exists to prevent, at its worst.

  ## `value` and `previous` are never both set

  `value` is the answer this fill may start from; `previous` is an answer it
  may not, shown so that a respondent is not made to remember. Keeping them in
  two members rather than one plus a flag is what stops a renderer from
  seeding a draft with something it was handed as context.
  """

  alias EhSurveys.Outcome

  @outcomes [:carried, :changed, :unacceptable, :unanswered, :gone]

  @enforce_keys [:key, :outcome]

  defstruct [:key, :outcome, :value, :previous, :was]

  @typedoc "What a delta decided about one key. See the module documentation."
  @type outcome :: :carried | :changed | :unacceptable | :unanswered | :gone

  @type t :: %__MODULE__{
          key: String.t(),
          outcome: outcome(),
          value: term() | nil,
          previous: term() | nil,
          was: Outcome.t() | nil
        }

  @doc """
  Every outcome a delta may reach.

  ## Examples

      iex> EhSurveys.Delta.Decision.outcomes()
      [:carried, :changed, :unacceptable, :unanswered, :gone]

  """
  @spec outcomes() :: [outcome()]
  def outcomes, do: @outcomes

  defimpl Inspect do
    import Inspect.Algebra

    # The answers are a respondent's, so neither reaches a log line — the
    # discipline `EhSurveys.Submission` and `EhSurveys.Evidence.Step` keep, for
    # the same reason: the likeliest leak is an error tracker printing a
    # struct.
    def inspect(question, opts) do
      fields = %{
        key: question.key,
        outcome: question.outcome,
        was: question.was,
        value: held(question.value),
        previous: held(question.previous)
      }

      concat(["#EhSurveys.Delta.Decision<", to_doc(fields, opts), ">"])
    end

    defp held(nil), do: nil
    defp held(_value), do: "redacted"
  end
end
