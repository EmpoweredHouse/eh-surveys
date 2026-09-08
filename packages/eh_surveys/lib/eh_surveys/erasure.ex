defmodule EhSurveys.Erasure do
  @moduledoc """
  Erasure against an append-only store: the one place two obligations point in
  opposite directions.

  **A sealed record cannot be redacted.** Altering the content breaks the
  digest, which destroys the property the record exists for — so an erasure
  that edited a record would leave something worse than either obligation
  asked for: a record that neither proves anything nor has been erased.

  So erasure is not redaction. `erase/2` produces a **tombstone**: the row is
  deleted and what remains is the fact that a record existed, its digest, the
  definition it was made against, and the ground for erasure. The content is
  gone. The digest stays because it is what ties the fact to the record it
  refers to, and a digest is not usefully personal data.

  ## Statutory retention refuses, and says so

  A definition may declare `retention: {:statutory, years}`. Where that
  applies, `erase/2` **refuses with a reason** rather than silently complying
  or silently deleting — because where a retention obligation overrides an
  erasure right, refusing is the correct answer and the host needs it in
  writing, with the date the obligation lapses.

  The retention period is counted from the fill and in **calendar years**, not
  in 365-day blocks: seven years from a leap day is the same day seven years
  later, which is how such an obligation is written down.

  ## What this module does not do

  It does not delete anything: there is no database here. `erase/2` decides
  whether an erasure may proceed and produces what must be written; the delete
  and the write are one transaction in the store (`M17`). Splitting it this way
  is what lets the decision be tested without a database, and the decision is
  the part that must be right.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Erasure.Tombstone
  alias EhSurveys.Submission

  @typedoc "An error, in the shape the rest of the library uses."
  @type error :: {atom(), {String.t(), keyword()}}

  @doc """
  Erases a record, or refuses.

  On success the caller receives the tombstone to write, and must delete the
  submission and its children in the same transaction. On refusal the caller
  receives the reason, which names the date the retention obligation lapses.

  ## Options

    * `:definition` — the published definition the record was made against.
      Required: the retention obligation is declared there.
    * `:ground` — why the record is being erased. Required.
    * `:erased_at` — defaults to now, in UTC.
  """
  @spec erase(Submission.t(), keyword()) :: {:ok, Tombstone.t()} | {:error, [error()]}
  def erase(submission, opts) do
    with {:ok, definition} <- take_definition(submission, opts),
         {:ok, ground} <- take_ground(opts),
         {:ok, at} <- take_moment(opts),
         :ok <- identifiable(submission),
         :ok <- permitted(definition, submission, at) do
      {:ok, Tombstone.of(submission, ground, at)}
    end
  end

  @doc """
  When a statutory retention obligation lapses, or `nil` where there is none.

  Counted from the fill, in calendar years.

  ## Examples

      iex> alias EhSurveys.{Definition, Erasure}
      iex> {:ok, definition} = Definition.new(
      ...>   slug: "consent", kind: :consent, assurance: :plain,
      ...>   signature_required: :none, retention: {:statutory, 7})
      iex> question = %EhSurveys.Question{key: "a", label: "A", gate: :optional, type: %EhSurveys.FieldType.Boolean{}}
      iex> definition = %{definition | questions: [question], entry: "a", edges: %{"a" => [%{target: {:terminal, "done"}}]}}
      iex> {:ok, published, []} = Definition.publish(definition)
      iex> Erasure.retained_until(published, ~U[2024-02-29 09:00:00Z])
      ~U[2031-02-28 09:00:00Z]

  """
  @spec retained_until(Definition.t(), DateTime.t() | Submission.t()) :: DateTime.t() | nil
  def retained_until(definition, filled_at)

  def retained_until(%Definition{retention: nil}, _filled_at), do: nil

  def retained_until(%Definition{retention: {:statutory, years}}, %DateTime{} = filled_at) do
    add_years(filled_at, years)
  end

  def retained_until(%Definition{} = definition, filled_at) do
    if Submission.submission?(filled_at) do
      retained_until(definition, Submission.submitted_at(filled_at))
    else
      raise ArgumentError,
            "a retention period is counted from a moment or a record, and " <>
              "#{inspect(filled_at)} is neither"
    end
  end

  # A tombstone answers "a record existed and is gone", and it can only answer
  # that if it names which one. The digest names a sealed record; an id names
  # any record. A `:plain` record with neither would leave a tombstone that
  # identifies nothing at all, which is a row nobody can act on.
  defp identifiable(submission) do
    if is_nil(Submission.id(submission)) and is_nil(Submission.digest(submission)) do
      {:error,
       [
         submission:
           {"carries neither an id nor a digest, so its tombstone would identify " <>
              "nothing; store it before erasing it", []}
       ]}
    else
      :ok
    end
  end

  defp permitted(definition, submission, at) do
    case retained_until(definition, submission) do
      nil ->
        :ok

      until ->
        if DateTime.compare(at, until) == :lt do
          {:error,
           [
             retention:
               {"a statutory retention of %{years} years applies until %{until}, and " <>
                  "overrides the erasure until then",
                [years: years(definition.retention), until: until]}
           ]}
        else
          :ok
        end
    end
  end

  # Calendar years, with the leap-day case clamped to the last day of the
  # month: 29 February plus seven years is 28 February, because there is no
  # 29 February 2031 and an obligation written in years does not skip a year.
  defp add_years(%DateTime{} = moment, years) do
    year = moment.year + years
    day = min(moment.day, :calendar.last_day_of_the_month(year, moment.month))

    %{moment | year: year, day: day}
  end

  defp years({:statutory, years}), do: years

  defp take_definition(submission, opts) do
    case Keyword.get(opts, :definition) do
      %Definition{status: :published} = definition ->
        if definition.slug == Submission.definition_slug(submission) do
          {:ok, definition}
        else
          {:error,
           [
             definition:
               {"is %{slug}, and this record was made against %{other}",
                [slug: definition.slug, other: Submission.definition_slug(submission)]}
           ]}
        end

      %Definition{} ->
        {:error, [definition: {"must be published", []}]}

      _other ->
        {:error, [definition: {"must be an %{struct}", [struct: Definition]}]}
    end
  end

  defp take_ground(opts) do
    case Keyword.get(opts, :ground) do
      ground when is_binary(ground) and ground != "" ->
        {:ok, ground}

      _other ->
        {:error,
         [
           ground:
             {"is required: a tombstone whose ground is not recorded cannot answer why " <>
                "the record is gone", []}
         ]}
    end
  end

  defp take_moment(opts) do
    case Keyword.get_lazy(opts, :erased_at, &DateTime.utc_now/0) do
      %DateTime{} = at -> {:ok, at}
      _other -> {:error, [erased_at: {"must be a %{struct}", [struct: DateTime]}]}
    end
  end
end
