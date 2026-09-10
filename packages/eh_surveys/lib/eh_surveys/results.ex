defmodule EhSurveys.Results do
  @moduledoc """
  Reading the answers back: pages, one record, counts, and a stream — all
  authorised, and all under one supersession rule.

  Storing answers and being able to read them are not the same deliverable
  (`docs/design.md` §2.7). The normalised schema makes `SELECT` possible;
  possible is not offered, and a host left to write its own aggregate queries
  will get the superseded-record rule wrong. So there are two surfaces over
  these five functions — an Elixir one, because the host's own reporting is
  Elixir, and the four `GET` routes of `eh_surveys_web`, because the host's
  dashboard is not. The routes add no capability this module lacks (ADR 0019).

  ## A superseded record is excluded by default

  This is the consequential decision and the reason §2.7 exists at all. A
  correction writes a **new** record naming the old one through
  `supersedes_id` (§2.3), so the naive count of rows double-counts every
  corrected response. The default is therefore the current record of each
  correction chain; `include: :superseded` returns the whole chain, and every
  page and tally **says which it is** so that a number cannot be mistaken for
  the other one. Getting this backwards produces a report that is wrong in a
  way nobody notices, because the number is plausible.

  ## Erasure removes a record from every read, and leaves no hole

  Under ADR 0022 the library erases at `:plain` only, and an erasure deletes
  the row: so an erased record is simply not there, and a read cannot see it.
  There is nothing further to define and nothing here to special-case.

  The tombstone standing over it is **not a read surface** — it is the residue
  of a record, it names no answer, and no function here and no route reaches
  it; `EhSurveys.Store.fetch_tombstone/2` is what `EhSurveys.Erasure.execute/2`
  asks to stay idempotent.

  Two consequences worth stating rather than leaving to be discovered:

    * a chain is erased **newest first** — the store answers
      `{:conflict, :already_superseded}` otherwise — so a read never meets a
      chain with a hole in the middle;
    * erasing the current record of a chain makes its predecessor current
      again, and the default read returns that predecessor from then on. That
      is the correct answer — the correction is gone, so what it corrected
      stands — and it is the one way a default read's contents can change
      without a record being written.

  ## Cross-version reads key on the question key, and carry no label

  A page or a tally spanning three versions of a definition keys on
  `questions.key`, never on a surrogate, and carries `definition_version` on
  every row (§2.2, §2.7). It carries **no label**: a label belongs to a
  version, so a row spanning versions would be printing one of several, and
  §2.7's own sentence is that a question whose label changed is the same key
  and not the same question to a reader.

  The one place text is a fact rather than a guess is `submission/2`, whose
  record carries the pinned snapshot the respondent actually saw
  (`canon-v1` §6.5.1).

  ## Every read is authorised, and a refusal says nothing else

  `{:read, id}` for one record and `{:read, slug}` for a page, a tally or a
  stream — one action, and the reference is the thing being read.
  `EhSurveys.Access` fails closed, and **both shipped adapters refuse it**:
  `Public` and `Invitation` grant the three filling actions and nothing else,
  so no shipped configuration reads anybody's answers. A host that wants reads
  writes an adapter, which is a decision it can find in its own diff.

  Two things a refusal must not do, and does not:

    * **it does not leak a count or an existence.** A read the grant's scope
      does not cover is `{:error, :not_found}` for one record and an empty page
      for a page — never "it is there, but not for you", which is the same
      disclosure with better manners.
    * **it happens first.** Authorisation is asked before the store is read at
      all, so a refusal has read nothing.

  `EhSurveys.Store.Filters` documents how a grant's scope restricts a read,
  including the one explicit widening and why it has to be written by hand.

  ## Filters are columns

  Definition version, a date range, state, `subject_ref`, `scope`, the
  question keys reported on, and typed equality or range on a question key
  resolved through the generated columns — and nothing else.
  `EhSurveys.Store.Filters` is the whole vocabulary. A host needing more writes
  SQL against tables it can see; a query language in a library is a second
  database with a worse optimiser (§2.7).

  A filter this module does not know is a **validation error**, not a filter
  quietly dropped: a misspelt filter that is ignored widens the read, and the
  answer is a plausible page of the wrong rows.

  ## Nothing is read from the canonical bytes

  A read reconstructs nothing from `signed_payload`, and a page carries no
  byte of it. `canon-v1` §8.2 forbids verifying a record against a
  reconstruction, and the mirror of that rule is this one: the bytes are for
  proving, and the normalised rows are for reading. `submission/2` is the only
  function here that touches them at all, because
  `EhSurveys.Submission.load/1` compares the rows to the bytes as it rebuilds
  the record — which is the check, not a shortcut past it.

  ## Options

  One keyword list, passed to the store untouched, so an implementation's own
  options travel with it.

    * `:store` — the `EhSurveys.Store` implementation. Required.
    * `:context` — the host's term for `EhSurveys.Access.authorize/2`, never
      inspected.
    * `:config` — an `EhSurveys.Config`.
    * `:loaders` — host field-type loaders, which `submission/2` needs to read
      a record whose definition carries a host field type.
    * `:rows` — `stream/3` only: `:submissions` or `:answers`.
    * `:scope` — `submission/2` only, and `:any` or a map. One record has no
      filters to carry it; see `EhSurveys.Store.Filters.scope/2`.
  """

  alias EhSurveys.Access
  alias EhSurveys.Authoring
  alias EhSurveys.Definition
  alias EhSurveys.Key
  alias EhSurveys.Outcome
  alias EhSurveys.Question
  alias EhSurveys.Results.Answer
  alias EhSurveys.Results.Interrupted
  alias EhSurveys.Results.Page
  alias EhSurveys.Results.Summary
  alias EhSurveys.Results.Tally
  alias EhSurveys.Store
  alias EhSurveys.Store.Filters
  alias EhSurveys.Store.Scope
  alias EhSurveys.Submission

  @typedoc "What a read may answer with instead of success: `EhSurveys.Authoring`'s six."
  @type error :: Authoring.error()

  @typedoc "Which rows `stream/3` yields."
  @type rows :: :submissions | :answers

  @doc """
  One page of the records of a definition.

  Asks `{:read, slug}`. Rows are `EhSurveys.Results.Summary` — the record's own
  columns, without its answers, its path or its bytes; `submission/2` is the
  read that returns a record whole.

  Ordered by `submitted_at` then `id`, ascending, and paged by an exclusive
  keyset cursor: `page.next` is what a caller passes back as `after:`.
  `EhSurveys.Store.Filters` documents the vocabulary and the ordering.

  ## Examples

      iex> EhSurveys.Results.submissions("intake", [], store: NotAStore)
      {:error,
       {:validation,
        [store: {"must be a module implementing %{behaviour}", [behaviour: EhSurveys.Store]}]}}

  """
  @spec submissions(String.t(), keyword(), keyword()) :: {:ok, Page.t()} | {:error, error()}
  def submissions(slug, filters, opts) do
    with {:ok, store, query} <- prepared(slug, filters, opts, :submissions) do
      fetched(store, :submissions, query, opts)
    end
  end

  @doc """
  One page of answers, one row per answer.

  Asks `{:read, slug}`. Rows are `EhSurveys.Results.Answer`, keyed on the
  question key and carrying the definition version that asked — the long shape,
  because a page spanning two versions of a definition cannot be a wide row:
  two versions need not declare the same keys.

  Ordered by `submitted_at`, then the record's id, then the question key.

  `keys:` chooses which questions are reported on and `answers:` chooses
  *whose* answers come back, and the two are not the same filter: a read of
  `keys: ["colour"]` with `answers: [{"consent", :eq, true}]` returns the
  colour answers of everybody who consented.
  """
  @spec answers(String.t(), keyword(), keyword()) :: {:ok, Page.t()} | {:error, error()}
  def answers(slug, filters, opts) do
    with {:ok, store, query} <- prepared(slug, filters, opts, :answers) do
      fetched(store, :answers, query, opts)
    end
  end

  @doc """
  One stored record, whole.

  Asks `{:read, id}` and returns `t:EhSurveys.Submission.t/0` through
  `EhSurveys.Store.fetch_submission/2`: the answers with their values and
  their order intact, the path in the order it was walked, the pinned question
  snapshot the respondent saw, and — from `:sealed` up — the bytes and the
  digest, with the rows re-encoded and compared to them as the record is
  rebuilt (`EhSurveys.Submission.load/1`).

  Scope applies here too, and a record the grant's scope does not cover is
  `{:error, :not_found}`. Saying anything else would disclose that a record
  with that id exists, which is the cross-tenant leak stated politely.
  """
  @spec submission(String.t(), keyword()) :: {:ok, Submission.t()} | {:error, error()}
  def submission(id, opts) when is_binary(id) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         {:ok, grant} <- Authoring.authorize({:read, id}, opts),
         {:ok, scope} <- scoped(grant, opts),
         {:ok, record} <- fetched(store, id, opts) do
      in_scope(record, scope)
    end
  end

  @doc """
  How many, and how many chose what.

  Asks `{:read, slug}`. Counts under the same filters, the same authorisation
  and the same supersession default as every other read, which is the point:
  a double-counted correction is most dangerous in an aggregate and least
  dangerous in a single record (ADR 0017).

  `EhSurveys.Results.Tally` documents what it holds, what an empty one is, and
  where counting stops. It takes no `:limit` and no `:after`, because a tally
  counts every matching record rather than a page of them.

  The declared question keys and the author's option order come from the
  definition versions the matched records span, read through
  `EhSurveys.Store.fetch_definition/3` — so an option nobody selected is still
  reported, with zero.
  """
  @spec tally(String.t(), keyword(), keyword()) :: {:ok, Tally.t()} | {:error, error()}
  def tally(slug, filters, opts) do
    with {:ok, store, query} <- prepared(slug, filters, opts, :tally),
         {:ok, counts} <- counted(store, query, opts),
         {:ok, definitions} <- declarations(store, query, counts, opts) do
      {:ok, assembled(query, counts, definitions)}
    end
  end

  @doc """
  Every matching row, a page at a time, in bounded memory.

  Asks `{:read, slug}` **once**, before the stream exists, and returns
  `{:ok, stream}` or the refusal. Once rather than per page, because a host
  that changed its answer halfway through would produce a partial export that
  looks like a whole one — and because an `Enumerable` that refuses on its
  first element is a refusal nobody can pattern-match.

  ## What it holds open, which is nothing

  No transaction, no cursor and no connection between pages: it is
  `submissions/3` or `answers/3` called repeatedly with the previous page's
  cursor, so a store's resources are held only for as long as one page takes.
  ADR 0023 records why a lazy database cursor is not a shape this contract can
  carry — an in-memory store has no transaction to be inside — and the same
  reasoning applies here. Memory is bounded by one page: `:limit` sets it — plus
  the one row every read asks for beyond its page and discards
  (`EhSurveys.Results.Page`) — and the caller's own `Stream` pipeline decides
  what survives past each row.

  Nothing is started: no task, no process, no timer. Enumeration happens in the
  caller's process, which is where design §5 leaves it.

  ## Interruption

  A store that refuses a page mid-enumeration raises
  `EhSurveys.Results.Interrupted`, carrying the error and the cursor the export
  had reached, so it can be resumed rather than restarted. That module says why
  a refusal cannot be an element.

  ## Options

    * `:rows` — `:submissions` (the default) or `:answers`. The two page
      shapes, and an export of answers is what a CSV writer wants — which is
      the host's, because a CSV shape is a product decision (ADR 0017).
  """
  @spec stream(String.t(), keyword(), keyword()) :: {:ok, Enumerable.t()} | {:error, error()}
  def stream(slug, filters, opts) do
    with {:ok, rows} <- streamed(opts),
         {:ok, store, query} <- prepared(slug, filters, opts, rows) do
      {:ok,
       Stream.resource(
         fn -> {:more, query} end,
         &pull(store, rows, opts, &1),
         fn _state -> :ok end
       )}
    end
  end

  # --- preparing ----------------------------------------------------------------

  # Store, then authorisation, then the filters — in that order, and the order
  # is the contract: nothing is read before the host has said yes, and a
  # malformed filter is answered after the yes because a refusal is not the
  # place to tell a caller its date was not a date.
  @spec prepared(String.t(), keyword(), keyword(), :submissions | :answers | :tally) ::
          {:ok, module(), Filters.t()} | {:error, error()}
  defp prepared(slug, filters, opts, read) do
    with {:ok, store} <- Authoring.fetch_store(opts),
         :ok <- named(slug),
         {:ok, grant} <- Authoring.authorize({:read, slug}, opts),
         {:ok, query} <- built(slug, filters, grant, read) do
      {:ok, store, query}
    end
  end

  # Checked for shape before anything is authorised, which is the rule
  # `EhSurveys.Authoring.create_definition/2` set: asking a host whether an
  # actor may read `"Intake Form"` is asking about a definition that cannot
  # exist, and the answer — whichever it is — tells nobody anything. Without
  # it a caller sees `{:unknown_action, …}`, which describes the library's own
  # vocabulary rather than the request that was sent.
  defp named(slug) do
    if Access.slug?(slug) do
      :ok
    else
      {:error, {:validation, [slug: {"must match %{pattern}", [pattern: Key.pattern()]}]}}
    end
  end

  defp built(slug, filters, grant, read) do
    case Filters.new(slug, filters, grant, read) do
      {:ok, query} -> {:ok, query}
      {:error, errors} -> {:error, {:validation, errors}}
    end
  end

  defp scoped(grant, opts) do
    case Filters.scope(grant, Keyword.take(opts, [:scope])) do
      {:ok, scope} -> {:ok, scope}
      {:error, errors} -> {:error, {:validation, errors}}
    end
  end

  defp streamed(opts) do
    case Keyword.get(opts, :rows, :submissions) do
      rows when rows in [:submissions, :answers] ->
        {:ok, rows}

      other ->
        {:error,
         {:validation,
          [
            rows:
              {"is %{given}, and a stream yields %{options}",
               [given: inspect(other), options: [:submissions, :answers]]}
          ]}}
    end
  end

  # --- one record ---------------------------------------------------------------

  # The scope is compared over the encoded bytes rather than the decoded maps,
  # because that is what a page's filter compares and one rule is better than
  # two that agree today. `:not_found` rather than a refusal: see `submission/2`.
  @spec in_scope(Submission.t(), Filters.scope()) ::
          {:ok, Submission.t()} | {:error, error()}
  defp in_scope(record, :any), do: {:ok, record}

  defp in_scope(record, {:is, wanted}) do
    case Scope.encode(Submission.context(record).scope) do
      {:ok, ^wanted} -> {:ok, record}
      {:ok, _other} -> {:error, :not_found}
      {:error, error} -> {:error, {:validation, [scope: error]}}
    end
  end

  # --- pages --------------------------------------------------------------------

  # One row more than the page is asked for, and the extra one is thrown away.
  # It is the only exact answer to "is there another page": the alternatives are
  # to read a short page as the end — which silently truncates a read whenever a
  # store answers short for its own reasons — or to offer a cursor on every
  # non-empty page, which makes `more?` mean "perhaps" and costs an empty page
  # at the end of every result.
  #
  # So `Page.next` is a cursor exactly when a row exists after this page, and
  # `EhSurveys.Results.Page.more?/1` is a fact rather than a guess.
  @spec fetched(module(), rows(), Filters.t(), keyword()) ::
          {:ok, Page.t()} | {:error, error()}
  defp fetched(store, rows, %Filters{} = query, opts) do
    with {:ok, read} <- listed(store, rows, %{query | limit: query.limit + 1}, opts) do
      {:ok, page(query, Enum.split(read, query.limit))}
    end
  end

  defp page(%Filters{} = query, {rows, beyond}) do
    %Page{
      slug: query.slug,
      include: query.include,
      limit: query.limit,
      rows: rows,
      versions: rows |> Enum.map(& &1.definition_version) |> Enum.uniq() |> Enum.sort(),
      next: advance(rows, beyond)
    }
  end

  defp advance(_rows, []), do: nil

  defp advance(rows, [_beyond | _rest]) do
    case List.last(rows) do
      %Summary{} = row ->
        %{submitted_at: row.submitted_at, id: row.id}

      %Answer{} = row ->
        %{submitted_at: row.submitted_at, id: row.submission_id, question_key: row.question_key}
    end
  end

  # --- streaming ----------------------------------------------------------------

  defp pull(_store, _rows, _opts, :done), do: {:halt, :done}

  defp pull(store, rows, opts, {:more, query}) do
    case fetched(store, rows, query, opts) do
      {:ok, %Page{next: nil} = page} ->
        {page.rows, :done}

      {:ok, %Page{} = page} ->
        {page.rows, {:more, %{query | after: page.next}}}

      {:error, error} ->
        raise Interrupted, slug: query.slug, error: error, cursor: query.after
    end
  end

  defp listed(store, :submissions, query, opts), do: summaries(store, query, opts)
  defp listed(store, :answers, query, opts), do: answer_rows(store, query, opts)

  # --- the store ----------------------------------------------------------------

  # Each of these carries a specification for the reason `EhSurveys.Fill`'s do:
  # a store is a module named at runtime, so without a declared shape the whole
  # module's return type becomes whatever a store might say. One function per
  # shape, because one covering two would make every caller's type the union
  # (which is pitfall enough to have its own note in `EhSurveys.Fill`).

  @spec summaries(module(), Filters.t(), keyword()) ::
          {:ok, [Summary.t()]} | {:error, error()}
  defp summaries(store, query, opts) do
    case Authoring.checked(store.list_submissions(query, opts), store) do
      {:ok, rows} -> rows(store, rows, Summary, :list_submissions)
      {:error, error} -> {:error, error}
    end
  end

  @spec answer_rows(module(), Filters.t(), keyword()) ::
          {:ok, [Answer.t()]} | {:error, error()}
  defp answer_rows(store, query, opts) do
    case Authoring.checked(store.list_answers(query, opts), store) do
      {:ok, rows} -> rows(store, rows, Answer, :list_answers)
      {:error, error} -> {:error, error}
    end
  end

  @spec counted(module(), Filters.t(), keyword()) :: {:ok, Store.counts()} | {:error, error()}
  defp counted(store, query, opts) do
    case Authoring.checked(store.tally(query, opts), store) do
      {:ok, %{versions: versions, outcomes: outcomes, selections: selections} = counts}
      when is_list(versions) and is_list(outcomes) and is_list(selections) ->
        {:ok, counts}

      {:ok, other} ->
        raise ArgumentError,
              "#{inspect(store)} answered #{inspect(other)} to #{inspect(Store)}.tally/2, " <>
                "which returns #{inspect(Store)}.counts/0."

      {:error, error} ->
        {:error, error}
    end
  end

  @spec fetched(module(), String.t(), keyword()) ::
          {:ok, Submission.t()} | {:error, error()}
  defp fetched(store, id, opts) do
    case Authoring.checked(store.fetch_submission(id, opts), store) do
      {:ok, record} -> {:ok, record}
      {:error, error} -> {:error, error}
    end
  end

  @spec definition(module(), String.t(), pos_integer(), keyword()) ::
          {:ok, Definition.t()} | {:error, error()}
  defp definition(store, slug, version, opts) do
    case Authoring.checked(store.fetch_definition(slug, version, opts), store) do
      {:ok, definition} -> {:ok, definition}
      {:error, error} -> {:error, error}
    end
  end

  # A store's page is checked to be a list of the struct the callback returns,
  # for the reason `EhSurveys.Verification` checks its own: a list of something
  # else would become a page of it, and the read that noticed would be the one
  # three layers up.
  defp rows(store, rows, struct, callback) when is_list(rows) do
    if Enum.all?(rows, &is_struct(&1, struct)) do
      {:ok, rows}
    else
      raise ArgumentError, expected(store, callback, struct, rows)
    end
  end

  defp rows(store, other, struct, callback) do
    raise ArgumentError, expected(store, callback, struct, other)
  end

  defp expected(store, callback, struct, given) do
    "#{inspect(store)} answered #{inspect(given, limit: 4)} to " <>
      "#{inspect(Store)}.#{callback}/2, which returns a list of #{inspect(struct)}."
  end

  # --- the tally ----------------------------------------------------------------

  # Nothing matched, so there is no span and nothing to report on — including
  # when the read named a version. `EhSurveys.Results.Tally` says why the span
  # is what the records span rather than what the request asked about.
  defp declarations(_store, _query, %{versions: []}, _opts), do: {:ok, []}

  defp declarations(store, query, counts, opts) do
    counts.versions
    |> Enum.map(& &1.version)
    |> Enum.sort()
    |> Enum.reduce_while({:ok, []}, fn version, {:ok, read} ->
      case definition(store, query.slug, version, opts) do
        {:ok, definition} -> {:cont, {:ok, [definition | read]}}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
    |> case do
      {:ok, read} -> {:ok, Enum.reverse(read)}
      {:error, error} -> {:error, error}
    end
  end

  defp assembled(%Filters{} = query, counts, definitions) do
    by_version =
      counts.versions
      |> Enum.map(&%{version: &1.version, submissions: &1.submissions})
      |> Enum.sort_by(& &1.version)

    submissions = Enum.reduce(by_version, 0, &(&1.submissions + &2))

    %Tally{
      slug: query.slug,
      include: query.include,
      submissions: submissions,
      versions: Enum.map(by_version, & &1.version),
      by_version: by_version,
      questions: questions(query, counts, definitions, submissions)
    }
  end

  # One entry per declared key, in the order the newest declaring version puts
  # it in — which is the author's order where the span is one version, and a
  # documented merge where it is not (`EhSurveys.Results.Tally.Question`).
  defp questions(%Filters{} = query, counts, definitions, submissions) do
    outcomes = Enum.group_by(counts.outcomes, & &1.question_key)
    selections = Enum.group_by(counts.selections, & &1.question_key)

    definitions
    |> declared(query.keys)
    |> Enum.map(fn {key, declarations} ->
      question(
        key,
        declarations,
        Map.get(outcomes, key, []),
        Map.get(selections, key, []),
        submissions
      )
    end)
  end

  # Keyed on `questions.key` across every version in the span (§2.2), grouped
  # into ascending version order so that "the newest declaring version" is the
  # last declaration of a key. A declaration carries the question's ordinal in
  # its own version, because a question's position is where the author put it
  # in that version's list and nothing stores it twice.
  defp declared(definitions, keys) do
    definitions
    |> Enum.flat_map(fn definition ->
      definition.questions
      |> Enum.with_index()
      |> Enum.map(fn {question, at} -> {question.key, {definition.version, at, question}} end)
    end)
    |> Enum.filter(fn {key, _declaration} -> is_nil(keys) or key in keys end)
    |> Enum.reduce({[], %{}}, fn {key, declaration}, {order, grouped} ->
      order = if Map.has_key?(grouped, key), do: order, else: [key | order]

      {order, Map.update(grouped, key, [declaration], &(&1 ++ [declaration]))}
    end)
    |> then(fn {order, grouped} ->
      order
      |> Enum.reverse()
      |> Enum.map(&{&1, Map.fetch!(grouped, &1)})
      |> Enum.sort_by(fn {key, declarations} -> position(key, declarations) end)
    end)
  end

  # The ordinal the newest declaring version gives, which is what puts a
  # question added in version 2 where its author put it rather than at the end.
  # The **key** breaks a tie, and nothing else does: two versions can put two
  # different keys at the same ordinal, and ordering those by which version
  # declared one would make the order of a tally depend on a fact about the
  # definitions rather than on the questions being reported.
  defp position(key, declarations) do
    {_version, at, _question} = List.last(declarations)

    {at, key}
  end

  defp question(key, declarations, outcomes, selections, submissions) do
    counts = Map.new(outcomes, &{&1.outcome, &1.count})
    reached = Enum.reduce(Outcome.outcomes(), 0, &(Map.get(counts, &1, 0) + &2))

    %Tally.Question{
      key: key,
      versions: Enum.map(declarations, fn {version, _at, _question} -> version end),
      types: declarations |> Enum.map(fn {_v, _at, q} -> Question.type_name(q) end) |> Enum.uniq(),
      answered: Map.get(counts, :answered, 0),
      skipped: Map.get(counts, :skipped, 0),
      refused: Map.get(counts, :refused, 0),
      presented: Map.get(counts, :presented, 0),
      unpresented: max(submissions - reached, 0),
      options: options(declarations, selections)
    }
  end

  # `nil` for a type that declares none, and otherwise every declared option
  # with its count — zeros included, because an option nobody chose and an
  # option nobody was offered are different findings.
  defp options(declarations, selections) do
    counted = Map.new(selections, &{&1.option_value, &1.count})

    declarations
    |> Enum.flat_map(fn {version, _at, question} ->
      case Question.options(question) do
        nil ->
          []

        options ->
          options
          |> Enum.with_index()
          |> Enum.map(fn {option, at} -> {option.value, {version, at}} end)
      end
    end)
    |> case do
      [] ->
        nil

      declared ->
        declared
        |> Enum.group_by(fn {value, _at} -> value end, fn {_value, at} -> at end)
        |> Enum.map(fn {value, positions} ->
          {value, List.last(Enum.sort(positions)),
           %Tally.Option{
             value: value,
             versions: positions |> Enum.map(fn {version, _at} -> version end) |> Enum.sort(),
             selections: Map.get(counted, value, 0)
           }}
        end)
        |> Enum.sort_by(fn {value, {_version, at}, _option} -> {at, value} end)
        |> Enum.map(fn {_value, _newest, option} -> option end)
    end
  end
end
