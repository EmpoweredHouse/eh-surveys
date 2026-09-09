defmodule EhSurveys.Orphans do
  @moduledoc """
  Which host references the stored rows still carry, and the host no longer
  knows.

  `docs/design.md` §2.5 gives up foreign keys into the host's schema — that is
  what makes the library reusable — and promises this report in exchange. It is
  the honest half of that trade: the integrity constraint is gone, so the
  disagreement is found by asking rather than by being prevented.

  ## How it works, and what it never touches

  A page of distinct `subject_ref`, `operator_ref` or `device_ref` values comes
  from the store with the number of rows carrying each
  (`EhSurveys.Store.list_references/4`). The whole page goes to
  `EhSurveys.References.resolve/3` in one call, and whatever the host does not
  return is an orphan.

  It reads no answer, no digest and no record id — a reference and two counts
  is the whole of what a report can contain, which is what lets it be an
  unauthorised sweep (ADR 0023). It names references, because that is the
  deliverable and because a reference is a value the operator running this could
  already `SELECT` from a column; it never names anything a respondent wrote.

  ## An orphan is not necessarily a defect

  It may be a deployment that deleted people without knowing these tables
  existed. It may equally be an **unlinking** — the ordinary answer to an
  erasure request against a sealed record (`EhSurveys.Erasure`, ADR 0022),
  where the orphan is the intended outcome and this report is its audit trail.
  The library cannot tell the two apart, so it reports and does not judge, and
  it deletes nothing: an orphaned row is still a record, and records are not
  removed by a sweep.

  ## Options

    * `:store` — the `EhSurveys.Store` implementation. Required.
    * `:references` — the `EhSurveys.References` implementation. Required, and
      there is no default: a library that guessed would be reading the host's
      identity model, which is the one thing §2.5 is about.
    * `:kinds` — which of `EhSurveys.References.kinds/0` to sweep. Defaults to
      all three, and a kind named twice is swept once.
    * `:page` — how many references to resolve per call. Defaults to 500.

  Everything else is passed to both the store and the reference adapter
  untouched.
  """

  alias EhSurveys.Authoring
  alias EhSurveys.Orphans.Reference
  alias EhSurveys.Orphans.Report
  alias EhSurveys.References
  alias EhSurveys.Store

  @page 500

  @doc """
  Resolves every reference the stored rows carry, and reports the ones that do
  not.

  Answers `{:ok, report}`, or one of `EhSurveys.Authoring`'s failures. A
  reference adapter that refuses is
  `{:error, {:validation, [references: …]}}` **carrying the host's own reason
  untouched**, and the report is abandoned rather than completed with a gap in
  it — a partial orphan report read as a whole one is worse than no report.

  ## Examples

      iex> EhSurveys.Orphans.report([])
      {:error,
       {:validation,
        [store: {"must be a module implementing %{behaviour}", [behaviour: EhSurveys.Store]}]}}

  """
  @spec report(keyword()) :: {:ok, Report.t()} | {:error, Authoring.error()}
  def report(opts) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         {:ok, references} <- fetch_references(opts),
         {:ok, kinds} <- kinds(opts),
         {:ok, page} <- page(opts) do
      swept =
        Enum.reduce_while(kinds, {:ok, %Report{}}, fn kind, {:ok, report} ->
          case walk(store, references, kind, nil, page, report, opts) do
            {:ok, report} -> {:cont, {:ok, report}}
            {:error, error} -> {:halt, {:error, error}}
          end
        end)

      with {:ok, report} <- swept do
        {:ok, %{report | orphans: Enum.reverse(report.orphans)}}
      end
    end
  end

  # --- the walk -----------------------------------------------------------------

  @spec walk(
          module(),
          module(),
          References.kind(),
          String.t() | nil,
          pos_integer(),
          Report.t(),
          keyword()
        ) :: {:ok, Report.t()} | {:error, Authoring.error()}
  defp walk(store, references, kind, after_ref, page, report, opts) do
    case listed(store, kind, after_ref, page, opts) do
      {:ok, []} ->
        {:ok, report}

      {:ok, batch} ->
        ascending!(store, batch, after_ref)

        with {:ok, known} <- resolved(references, kind, batch, opts) do
          # Prepended and reversed once at the end. The case that produces a
          # large orphan set is the one this module documents — an adapter that
          # answers with nothing makes every reference look orphaned — and
          # appending per page would make exactly that case quadratic.
          orphans =
            Enum.reduce(batch, report.orphans, fn reference, kept ->
              if MapSet.member?(known, reference.ref), do: kept, else: [reference | kept]
            end)

          report = %{report | checked: report.checked + length(batch), orphans: orphans}

          walk(store, references, kind, List.last(batch).ref, page, report, opts)
        end

      {:error, error} ->
        {:error, error}
    end
  end

  @spec listed(module(), References.kind(), String.t() | nil, pos_integer(), keyword()) ::
          {:ok, [Reference.t()]} | {:error, Authoring.error()}
  defp listed(store, kind, after_ref, page, opts) do
    case Authoring.checked(store.list_references(kind, after_ref, page, opts), store) do
      {:ok, batch} when is_list(batch) ->
        {:ok, batch}

      {:ok, other} ->
        raise ArgumentError,
              "#{inspect(store)} answered #{inspect(other)} to " <>
                "#{inspect(Store)}.list_references/4, which returns a list of " <>
                "#{inspect(Reference)}."

      {:error, error} ->
        {:error, error}
    end
  end

  # The adapter is host code, so its answer is checked the way
  # `EhSurveys.Access` checks an authorisation adapter's: anything that is not
  # one of the two documented outcomes is a refusal to answer rather than an
  # answer. The difference is what happens next — a refusal here abandons the
  # report, because the alternative is a list of orphans that were never
  # actually asked about.
  @spec resolved(module(), References.kind(), [Reference.t()], keyword()) ::
          {:ok, MapSet.t(String.t())} | {:error, Authoring.error()}
  defp resolved(references, kind, batch, opts) do
    refs = Enum.map(batch, & &1.ref)

    case references.resolve(kind, refs, opts) do
      {:ok, known} ->
        if is_list(known) and Enum.all?(known, &is_binary/1) do
          {:ok, MapSet.new(known)}
        else
          {:error,
           {:validation,
            [
              references:
                {"answered %{kind} with %{given}, and an answer is a list of the " <>
                   "references it still knows", [kind: kind, given: inspect(known)]}
            ]}}
        end

      {:error, reason} ->
        {:error,
         {:validation,
          [references: {"could not resolve %{kind}: %{reason}", [kind: kind, reason: reason]}]}}

      other ->
        {:error,
         {:validation,
          [
            references:
              {"answered %{given}, which is not an outcome of %{behaviour}",
               [given: inspect(other), behaviour: References]}
          ]}}
    end
  end

  # Checked rather than assumed, because a page that did not advance would make
  # this loop forever. It raises for the reason
  # `EhSurveys.Authoring.checked/2` raises: a hang is the worst available way to
  # report a store that answered outside its own behaviour.
  defp ascending!(store, batch, after_ref) do
    refs = Enum.map(batch, & &1.ref)

    unless refs == Enum.sort(refs) and Enum.uniq(refs) == refs and
             (is_nil(after_ref) or hd(refs) > after_ref) do
      raise ArgumentError,
            "#{inspect(store)} answered #{inspect(Store)}.list_references/4 with references " <>
              "that are not strictly ascending after #{inspect(after_ref)}, so a report could " <>
              "not make progress."
    end

    :ok
  end

  defp fetch_references(opts) do
    module = Keyword.get(opts, :references)

    if is_atom(module) and not is_nil(module) and Code.ensure_loaded?(module) and
         function_exported?(module, :resolve, 3) do
      {:ok, module}
    else
      {:error,
       {:validation,
        [references: {"must be a module implementing %{behaviour}", [behaviour: References]}]}}
    end
  end

  # Deduplicated rather than refused: a caller passing a kind twice has said one
  # thing twice, and sweeping it twice would count every reference in it twice
  # and report every orphan in it twice.
  defp kinds(opts) do
    kinds = Keyword.get(opts, :kinds, References.kinds())

    if is_list(kinds) and kinds != [] and Enum.all?(kinds, &References.kind?/1) do
      {:ok, Enum.uniq(kinds)}
    else
      {:error,
       {:validation, [kinds: {"must be some of %{kinds}", [kinds: inspect(References.kinds())]}]}}
    end
  end

  defp page(opts) do
    case Keyword.get(opts, :page, @page) do
      value when is_integer(value) and value > 0 ->
        {:ok, value}

      other ->
        {:error,
         {:validation, [page: {"must be a positive integer, and is %{given}", [given: other]}]}}
    end
  end
end
