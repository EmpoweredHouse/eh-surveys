defmodule EhSurveys.References do
  @moduledoc """
  The one question this library asks about a host reference: **do you still
  know this one?**

  `docs/design.md` §2.5 makes `subject_ref` a plain column and not a foreign
  key, because a foreign key into the host's schema is what would stop the
  library being reusable. That costs real integrity, and rather than pretend
  otherwise the section promised a report of references that no longer resolve.
  This is the seam that makes the report possible.

  It is deliberately the same shape as `EhSurveys.Access`: the library asks and
  the host answers. There is no other way to write it. A `subject_ref` is an
  opaque string this library minted nothing of and understands nothing about —
  it may be a primary key, a UUID, an external identifier, or a token that
  means something only inside one tenant. **The library must not read a host
  table and must not guess the shape of a session**, so whether a reference
  still resolves is a question only the host can answer.

  ## Answer with the subset that resolves

  `resolve/3` is handed a batch and returns the ones it still knows. The
  library subtracts, so a reference the host did not return is an orphan.

      defmodule MyApp.SurveyReferences do
        @behaviour EhSurveys.References

        @impl true
        def resolve(:subject, refs, _opts) do
          {:ok, MyApp.Repo.all(from p in MyApp.Person, where: p.id in ^refs, select: p.id)}
        end

        def resolve(_kind, refs, _opts), do: {:ok, refs}
      end

  Answering with the batch unchanged is the honest answer for a kind the host
  does not track, and it is what the example does for operators and devices: it
  reports nothing rather than reporting everything.

  ## A report is only as good as this adapter

  There is no fail-closed reading available here and the module says so rather
  than implying one. This is a **report**, not a gate: an adapter that returns
  nothing makes every reference look orphaned, and one that returns everything
  makes the report silent. Neither is safe by default, so the library does the
  one thing it can — an adapter that answers with something that is not
  `{:ok, refs}` or `{:error, reason}` **aborts the report** rather than
  producing a wrong one, and `mix eh_surveys.orphans` exits non-zero.

  ## What an orphan means

  Two different things, and the report cannot tell them apart because the
  difference is the host's:

    * a deployment defect — rows pointing at people who were deleted by
      something that did not know these tables existed;
    * an **unlinking**, which is the ordinary answer to an erasure request
      against a sealed record (`EhSurveys.Erasure`, ADR 0022). There the orphan
      is the intended outcome, and this report is its audit trail.

  So the report counts rows per reference and never reads an answer: it says
  *how much* is affected and *which* reference, which is what both readings
  need.
  """

  @typedoc """
  Which column the references came from.

  Three, because a host tracks them differently: a subject is usually a person
  in an identity table, an operator is usually staff, and a device is usually
  neither.
  """
  @type kind :: :subject | :operator | :device

  @doc """
  Answers which of these references the host still knows.

  Return `{:ok, known}` where `known` is a subset of what was handed over —
  values that were not asked about are ignored. Return `{:error, reason}` to
  say the question could not be answered, which aborts the report rather than
  producing one that would be read as fact.

  `opts` is the option list the caller passed, so an implementation finds its
  own `:repo` or `:prefix` there. The library puts nothing in it that an
  implementation is expected to interpret.

  Do not raise to say "I do not know". An exception out of this cannot be told
  from an exception out of a bug in it, and the two want different responses.
  """
  @callback resolve(kind(), [String.t()], keyword()) :: {:ok, [String.t()]} | {:error, term()}

  @doc """
  Every kind of reference a report asks about.

  ## Examples

      iex> EhSurveys.References.kinds()
      [:subject, :operator, :device]

  """
  @spec kinds() :: [kind()]
  def kinds, do: [:subject, :operator, :device]

  @doc """
  Whether a term is one of the three kinds.

  ## Examples

      iex> EhSurveys.References.kind?(:subject)
      true

      iex> EhSurveys.References.kind?(:tenant)
      false

  """
  @spec kind?(term()) :: boolean()
  def kind?(kind), do: kind in kinds()
end
