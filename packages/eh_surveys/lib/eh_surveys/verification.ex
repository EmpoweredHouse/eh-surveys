defmodule EhSurveys.Verification do
  @moduledoc """
  Checking stored records against their own bytes — two questions, kept apart,
  over a store this library did not start.

  `EhSurveys.Submission.verify/1` answers the first question about a record a
  caller already holds. This is the sweep: it walks a store a page at a time,
  asks both questions of every record, and returns counts and the verdicts that
  failed.

  ## The two questions, and why conflating them is the failure mode

  `canon-v1` §8.2 forbids verifying a record against a reconstruction, and this
  module obeys it in the strongest available sense: the digest check reads the
  **stored bytes** and the stored digest and nothing else — no projection, no
  definition, no second table. It cannot be wrong about a driver, a column type
  or an encoder, because it uses none of them.

  Whether the normalised rows still say what the bytes say is a *different*
  question, and it is `EhSurveys.Submission.load/1`'s: rebuilding a stored
  record re-encodes its projection and compares that to the bytes. This module
  asks it through an ordinary read and reports it in its own member of
  `EhSurveys.Verification.Verdict`.

  Collapsing the two produces a false "fine" in exactly the case worth
  catching — somebody replaced the bytes and left the tables alone — and a
  false "broken" when a release meets a canon version it cannot encode. Kept
  apart, a disagreement says *what* disagreed.

  ## It asks nobody, and it returns no answers

  A sweep names no fill and no actor, so it asks nothing of
  `EhSurveys.Access` — the reading `EhSurveys.Fill.sweep/2` established and
  ADR 0023 records. What makes that safe is a constraint on this module rather
  than an observation about it: **no answer value, no canonical byte and no
  projection leaves a sweep.** The bytes are read, hashed and discarded inside
  it, and a verdict carries an id, a level and two answers.

  Verifying one named record on demand is deliberately not offered: that is a
  read of one record and belongs to `{:read, id}`, which is
  `EhSurveys.Results.submission/2`'s — and a caller holding a record verifies it
  with `EhSurveys.Submission.verify/1`, because getting it past that read was
  the authorisation.

  ## It starts nothing

  The library owns no scheduler and no pool (design §5), so this is a function
  a host calls from its own worker. Inside one page it uses
  `Task.async_stream/3` with bounded concurrency, in the calling process, and
  the pages come from keyset paging rather than a cursor — `EhSurveys.Store` is
  a behaviour two unrelated implementations satisfy, and a lazy cursor whose
  validity depends on an open transaction is not a shape a contract can carry
  (ADR 0023). A sweep therefore holds no transaction open while it hashes, and
  `last_id` resumes one that was interrupted.

  ## Options

    * `:store` — the `EhSurveys.Store` implementation. Required.
    * `:after` — resume after this record id. Defaults to the beginning.
    * `:limit` — stop after this many records. Defaults to all of them.
    * `:page` — how many seals to read per round trip. Defaults to 100.
    * `:concurrency` — how many records to check at once. Defaults to 4, and
      **must not exceed the store's connection pool**: each concurrent check is
      one read, and in the PostgreSQL adapter one read is one transaction. A
      value taken from the machine's core count would be a number with no
      relation to the pool it draws on, and a sweep asking for more connections
      than the host configured fails on the pool rather than on anything about
      the records.

  Everything else is passed to the store untouched, so `:repo`, `:prefix` and
  `:loaders` travel with it.
  """

  alias EhSurveys.Assurance
  alias EhSurveys.Authoring
  alias EhSurveys.Canonical
  alias EhSurveys.Integrity
  alias EhSurveys.Store
  alias EhSurveys.Verification.Report
  alias EhSurveys.Verification.Seal
  alias EhSurveys.Verification.Verdict

  @page 100
  @concurrency 4

  @doc """
  Verifies stored records, and reports what it found.

  Answers `{:ok, report}`, or one of `EhSurveys.Authoring`'s failures when the
  store cannot be read at all. **A record that fails verification is not an
  error**: it is a verdict in the report, because a sweep that stopped at the
  first bad record would tell an operator about one of them.

  ## Examples

      iex> EhSurveys.Verification.sweep(store: NotAModule)
      {:error,
       {:validation,
        [store: {"must be a module implementing %{behaviour}", [behaviour: EhSurveys.Store]}]}}

  """
  @spec sweep(keyword()) :: {:ok, Report.t()} | {:error, Authoring.error()}
  def sweep(opts) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         {:ok, page} <- positive(opts, :page, @page),
         {:ok, concurrency} <- positive(opts, :concurrency, @concurrency),
         {:ok, limit} <- limit(opts) do
      walk(store, %Report{}, Keyword.get(opts, :after), limit, page, concurrency, opts)
    end
  end

  @doc """
  The seal answer for one seal: whether the stored bytes hash to the stored
  digest.

  Pure, and the whole of the first question.
  `EhSurveys.Verification.Verdict` documents the five answers.

  ## Examples

      iex> alias EhSurveys.Verification
      iex> bytes = "{}"
      iex> seal = %Verification.Seal{id: "s1", assurance: :sealed, canon_version: "canon-v1",
      ...>   digest: EhSurveys.Integrity.digest(bytes), bytes: bytes}
      iex> Verification.check(seal)
      :ok

      iex> alias EhSurveys.Verification
      iex> seal = %Verification.Seal{id: "s1", assurance: :sealed, canon_version: "canon-v1",
      ...>   digest: EhSurveys.Integrity.digest("{}"), bytes: "tampered"}
      iex> Verification.check(seal)
      :digest_mismatch

      iex> alias EhSurveys.Verification
      iex> Verification.check(%Verification.Seal{id: "s1", assurance: :plain, canon_version: "canon-v1"})
      :not_sealed

  """
  @spec check(Seal.t()) :: Verdict.seal()
  def check(%Seal{} = seal), do: check(seal.assurance, seal.digest, seal.bytes)

  @doc """
  The same answer, from the three facts it is an answer about.

  `check/1` is this over a seal a store listed. This arity exists for the
  caller that holds the level, the digest and the bytes but no store row —
  `EhSurveys.Evidence.verify/1`, over a bundle — because building a
  `EhSurveys.Verification.Seal` to ask would mean inventing the `id` and the
  versions a seal carries for a report this caller is not writing.

  Everything the check reads is here, which is the point: the digest is
  compared against **these bytes** and against nothing else (`canon-v1` §8.2).

  ## Examples

      iex> bytes = "{}"
      iex> EhSurveys.Verification.check(:sealed, EhSurveys.Integrity.digest(bytes), bytes)
      :ok

      iex> EhSurveys.Verification.check(:sealed, EhSurveys.Integrity.digest("{}"), "tampered")
      :digest_mismatch

      iex> EhSurveys.Verification.check(:plain, nil, nil)
      :not_sealed

      iex> EhSurveys.Verification.check(:sealed, nil, "{}")
      :incomplete

  """
  @spec check(Assurance.level(), Integrity.tagged() | nil, binary() | nil) :: Verdict.seal()
  def check(:plain, nil, nil), do: :not_sealed
  def check(:plain, _digest, _bytes), do: :incomplete
  def check(_assurance, nil, _bytes), do: :incomplete
  def check(_assurance, _digest, nil), do: :incomplete

  def check(_assurance, digest, bytes) do
    with {:ok, algorithm, _hex} <- Integrity.split(digest),
         true <- algorithm in Integrity.algorithms() do
      if Integrity.verify(bytes, digest), do: :ok, else: :digest_mismatch
    else
      _unreadable -> :unknown_algorithm
    end
  end

  # --- the walk -----------------------------------------------------------------

  @spec walk(
          module(),
          Report.t(),
          String.t() | nil,
          non_neg_integer() | :all,
          pos_integer(),
          pos_integer(),
          keyword()
        ) :: {:ok, Report.t()} | {:error, Authoring.error()}
  defp walk(_store, report, _after_id, 0, _page, _concurrency, _opts) do
    {:ok, Report.finish(report)}
  end

  defp walk(store, report, after_id, remaining, page, concurrency, opts) do
    case unwrap(store.list_seals(after_id, window(remaining, page), opts), store) do
      {:ok, []} ->
        {:ok, Report.finish(report)}

      {:ok, seals} ->
        ascending!(store, seals, after_id)
        verdicts = verdicts(store, seals, concurrency, opts)
        report = Enum.reduce(verdicts, report, &Report.add(&2, &1))

        walk(
          store,
          report,
          report.last_id,
          spend(remaining, length(seals)),
          page,
          concurrency,
          opts
        )

      {:error, error} ->
        {:error, error}
    end
  end

  # A page that did not advance past `after_id` would make this loop forever, so
  # the contract is checked rather than assumed. It raises for the reason
  # `EhSurveys.Authoring.checked/2` raises: a store that answered outside its
  # own documented behaviour is a defect in code, and a hang is the worst
  # available way to report one.
  defp ascending!(store, seals, after_id) do
    ids = Enum.map(seals, & &1.id)

    unless ids == Enum.sort(ids) and Enum.uniq(ids) == ids and
             (is_nil(after_id) or hd(ids) > after_id) do
      raise ArgumentError,
            "#{inspect(store)} answered #{inspect(Store)}.list_seals/3 with ids that are not " <>
              "strictly ascending after #{inspect(after_id)}, so a sweep could not make progress."
    end

    :ok
  end

  defp window(:all, page), do: page
  defp window(remaining, page), do: min(remaining, page)

  defp spend(:all, _taken), do: :all
  defp spend(remaining, taken), do: max(remaining - taken, 0)

  # The store read is the slow half and the hashing is the parallel one, so
  # both happen inside the task. `Task.async_stream/3` links its tasks, so an
  # **exception** in a host store would otherwise reach the caller as an exit
  # carrying a stacktrace nobody can read — and `Authoring.checked/2` raises
  # exactly there, on purpose. It is caught and re-raised in this process
  # instead, so a sweep fails with the error the boundary produced.
  #
  # A store that *exits* is left alone: the link takes the calling process with
  # it, which is what a dead connection does to any caller and is not something
  # a sweep should pretend to survive.
  defp verdicts(store, seals, concurrency, opts) do
    seals
    |> Task.async_stream(&caught(fn -> verdict(store, &1, opts) end),
      max_concurrency: concurrency,
      ordered: true,
      timeout: :infinity
    )
    |> Enum.map(fn {:ok, outcome} -> released(outcome) end)
  end

  defp caught(fun) do
    {:returned, fun.()}
  rescue
    error -> {:raised, error, __STACKTRACE__}
  end

  defp released({:returned, verdict}), do: verdict
  defp released({:raised, error, stacktrace}), do: reraise(error, stacktrace)

  defp verdict(store, %Seal{} = seal, opts) do
    %Verdict{
      id: seal.id,
      assurance: seal.assurance,
      seal: check(seal),
      projection: projection(store, seal, opts)
    }
  end

  # The projection question is asked through an ordinary read, because
  # `EhSurveys.Submission.load/1` is where a store's rows become a record and
  # is therefore where the re-encoding happens. A read that refuses is the
  # disagreement; a read that cannot find the record is a race with an erasure
  # or a correction rather than a defect.
  defp projection(store, %Seal{} = seal, opts) do
    if Canonical.encodable?(seal.canon_version) do
      case Authoring.checked(store.fetch_submission(seal.id, opts), store) do
        {:ok, _record} ->
          :ok

        {:error, :not_found} ->
          :gone

        {:error, {:validation, errors}} ->
          {:disagrees, errors}

        {:error, {:conflict, reason}} ->
          {:disagrees, [conflict: {"is %{reason}", [reason: reason]}]}
      end
    else
      :not_checked
    end
  end

  defp positive(opts, key, default) do
    case Keyword.get(opts, key, default) do
      value when is_integer(value) and value > 0 ->
        {:ok, value}

      other ->
        {:error,
         {:validation, [{key, {"must be a positive integer, and is %{given}", [given: other]}}]}}
    end
  end

  defp limit(opts) do
    case Keyword.get(opts, :limit) do
      nil ->
        {:ok, :all}

      value when is_integer(value) and value >= 0 ->
        {:ok, value}

      other ->
        {:error, {:validation, [limit: {"must be a count, and is %{given}", [given: other]}]}}
    end
  end

  @spec unwrap(term(), module()) :: {:ok, [Seal.t()]} | {:error, Authoring.error()}
  defp unwrap(answer, store) do
    case Authoring.checked(answer, store) do
      {:ok, seals} when is_list(seals) -> {:ok, seals}
      {:ok, other} -> raise ArgumentError, seals_expected(store, other)
      {:error, error} -> {:error, error}
    end
  end

  defp seals_expected(store, given) do
    "#{inspect(store)} answered #{inspect(given)} to #{inspect(Store)}.list_seals/3, " <>
      "which returns a list of #{inspect(Seal)}."
  end
end
