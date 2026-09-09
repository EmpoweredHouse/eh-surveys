defmodule EhSurveys.Store.Conformance do
  @moduledoc """
  The contract test suite for `EhSurveys.Store` and `EhSurveys.DraftStore`.

  `docs/design.md` §2.1 promises that a host implementing its own storage gets
  "anything; the behaviour's contract has a shared test suite". This is that
  suite, and it ships in the library rather than in the library's own tests
  precisely so a host can run it against its own store.

  It is run against the optional PostgreSQL adapter and against a small,
  deliberately unrelated in-memory adapter. Two implementations that share
  nothing but this module are the only way to tell a contract from a
  description of one database's behaviour: anything the suite passes on
  PostgreSQL alone might be PostgreSQL's guarantee rather than the store's.

      defmodule MyApp.SurveyStoreTest do
        use EhSurveys.Store.Conformance, store: MyApp.SurveyStore

        setup do
          # whatever isolates one test's data from another's
          %{store_opts: [repo: MyApp.Repo, prefix: "public"]}
        end
      end

  ## What it asserts

  Every documented outcome of every callback, and three properties that are
  cheap to lose and expensive to notice:

    * **the four outcomes and nothing else.** Every result of every call is
      checked against `EhSurveys.Store.outcome?/1`. An undocumented return
      value — a bare `:error`, an `{:error, %Postgrex.Error{}}`, an exception
      out of a function documented to return an error — is a failure here.
    * **a write returns what the next read returns.** Asserted by comparing
      them, for definitions, records and drafts.
    * **a sealed record's rows re-encode to the bytes stored beside them.**
      `EhSurveys.Submission.load/1` does the comparing;
      `EhSurveys.Store.Conformance.Fixtures` makes sure the record being
      compared uses every field type rather than a text field.

  ## What it does not assert

  Isolation and setup, which belong to the store. The suite writes with
  distinct slugs and identifiers where it can, but two tests sharing one
  database will interfere, and the `setup` a host supplies is what prevents
  that.

  Nor anything about authorisation: `M18` owns that, and every function here is
  unguarded by design.

  ## Options

    * `:store` — the `EhSurveys.Store` implementation. Required.
    * `:draft_store` — the `EhSurveys.DraftStore` implementation. Defaults to
      `:store`, because one module usually implements both.
    * `:invitation_store` — the `EhSurveys.InvitationStore` implementation.
      Defaults to `:draft_store`, for the same reason: three behaviours because
      three shapes want different homes, not because a host must give them
      three.

  Per-test options for the implementation come from the test context under
  `:store_opts`, so a `setup` block can hand over a repo, a schema or a table
  it just created. `:loaders` is added by the suite, which needs its own host
  field type to be loadable.
  """

  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.Erasure.Tombstone
  alias EhSurveys.Flow
  alias EhSurveys.Grant
  alias EhSurveys.Invitation
  alias EhSurveys.Orphans.Reference
  alias EhSurveys.Store
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Submission
  alias EhSurveys.Verification

  @checks [
    {"a definition draft round-trips through rows, with every type", :definition_round_trip},
    {"storing a draft again replaces it", :definition_replaced},
    {"an absent definition version is not found", :definition_absent},
    {"a published definition is not stored as a draft", :definition_already_published},
    {"storing over a published version conflicts", :definition_published_conflict},
    {"publication freezes the draft and returns its warnings", :publish_freezes},
    {"publishing twice conflicts", :publish_twice},
    {"publishing an absent version is not found", :publish_absent},
    {"publication applies the version rule against what is in force", :publish_previous},
    {"the latest published version is what a fill opens against", :published_latest},
    {"deleting a draft removes it, and a published version conflicts", :definition_delete},
    {"deleting an absent definition is not found", :definition_delete_absent},
    {"an edge pointing at no question is a validation error", :definition_dangling_edge},
    {"a guard outside the grammar is a validation error", :definition_bad_guard},
    {"a stored definition rebuilds a graph the analyzer accepts", :definition_graph},
    {"a plain record round-trips through rows", :record_plain},
    {"a sealed record round-trips, and its rows re-encode to its bytes", :record_sealed},
    {"storing the same record again is idempotent", :record_idempotent},
    {"a different record under one id conflicts", :record_id_reused},
    {"one id across two definitions conflicts", :record_id_across_definitions},
    {"a record naming an unstored definition is not found", :record_no_definition},
    {"a record naming an unpublished definition conflicts", :record_unpublished},
    {"an absent record is not found", :record_absent},
    {"a record with no id is a validation error", :record_unidentified},
    {"a correction supersedes its predecessor without touching it", :record_correction},
    {"a correction naming an unstored record conflicts", :record_missing_predecessor},
    {"a second successor conflicts and leaves nothing behind", :record_double_successor},
    {"a record with no successor has none", :record_no_successor},
    {"withdrawal changes a plain record and refuses a sealed one", :record_withdraw},
    {"erasing a plain record removes it and leaves a tombstone", :record_erase},
    {"erasing a sealed record conflicts and leaves it there", :record_erase_sealed},
    {"an unlapsed statutory retention conflicts", :record_erase_retained},
    {"erasing a corrected record conflicts", :record_erase_superseded},
    {"a tombstone describing another record is a validation error", :record_erase_mismatched},
    {"erasing an absent record is not found, and so is its tombstone", :record_erase_absent},
    {"an erased id cannot be claimed by a new record", :record_erase_id_spent},
    {"seals page by id, and a sealed record's bytes verify", :seals_page},
    {"a plain record's seal carries no bytes and no digest", :seals_plain},
    {"references come back distinct, counted and ascending", :references_page},
    {"a draft round-trips, holding an answer of every type", :draft_round_trip},
    {"a draft holds signature geometry, and a refusal clears it", :draft_ink},
    {"a stale write cannot overwrite a newer fill", :draft_stale},
    {"two writers from one loaded draft: one wins, one is told", :draft_concurrent},
    {"updating a draft that was never stored is a validation error", :draft_unstored},
    {"inserting a draft twice conflicts", :draft_insert_twice},
    {"a draft naming an unpublished definition conflicts", :draft_unpublished},
    {"an expired draft is readable, and a sweep removes it", :draft_expiry},
    {"deleting an absent draft is not found", :draft_delete_absent},
    {"a scope that is not data is a validation error", :draft_bad_scope},
    {"one response per subject is one, and the second conflicts", :one_per_subject},
    {"one response per opaque key is one, and the second conflicts", :one_per_key},
    {"a record with no slot is unconstrained", :one_per_none},
    {"a slot is per slug, not per version", :one_per_across_versions},
    {"a correction takes no slot of its own", :one_per_correction},
    {"an invitation round-trips, and its token never comes back", :invitation_round_trip},
    {"an absent invitation is not found, by id and by token", :invitation_absent},
    {"inserting an invitation twice conflicts", :invitation_twice},
    {"redeeming spends one use and mints the grant", :invitation_redeem},
    {"an exhausted invitation conflicts", :invitation_exhausted},
    {"an expired invitation conflicts", :invitation_expired},
    {"a revoked invitation conflicts", :invitation_revoked},
    {"two holders of a one-use invitation: one wins", :invitation_concurrent},
    {"an expired invitation is swept", :invitation_sweep}
  ]

  @doc """
  Generates the suite in the calling module. See the module documentation.
  """
  defmacro __using__(opts) do
    store = Keyword.fetch!(opts, :store)
    draft_store = Keyword.get(opts, :draft_store, store)
    invitation_store = Keyword.get(opts, :invitation_store, draft_store)

    tests =
      for {name, check} <- @checks do
        quote do
          test unquote(name), context do
            EhSurveys.Store.Conformance.check!(
              unquote(check),
              %{
                store: unquote(store),
                drafts: unquote(draft_store),
                invitations: unquote(invitation_store)
              },
              context
            )
          end
        end
      end

    quote do
      use ExUnit.Case, async: false

      unquote(tests)
    end
  end

  @doc """
  Every check the suite runs, as `{description, name}`.

  Exposed so that a host can see what it is being asked to satisfy without
  reading a macro, and so that this module's own test can assert the list is
  the length it thinks it is.
  """
  @spec checks() :: [{String.t(), atom()}]
  def checks, do: @checks

  @doc """
  Runs one check, raising with what went wrong.

  Called by the generated tests. It raises rather than using ExUnit's
  assertions so that this module compiles and is documented in every
  environment, including one where the test framework is not loaded.
  """
  @spec check!(atom(), %{store: module(), drafts: module(), invitations: module()}, map()) :: :ok
  def check!(name, stores, context) do
    opts = Keyword.put_new(Map.get(context, :store_opts, []), :loaders, Fixtures.loaders())

    run(name, Map.put(stores, :opts, opts))
  end

  # --- definitions -----------------------------------------------------------

  defp run(:definition_round_trip, ctx) do
    definition = Fixtures.definition()
    stored = ok!(store(ctx, :put_definition, [definition]))
    fetched = ok!(store(ctx, :fetch_definition, [definition.slug, definition.version]))

    same!(stored, fetched, "a write must return what the next read returns")
    same!(fetched, definition, "a stored definition must come back as it went in")

    types = Enum.map(fetched.questions, & &1.type)
    same!(types, Enum.map(definition.questions, & &1.type), "every field type must survive")
  end

  defp run(:definition_replaced, ctx) do
    definition = Fixtures.definition()
    _stored = ok!(store(ctx, :put_definition, [definition]))

    edited = relabel(definition, "notes", "Anything at all?")
    _stored = ok!(store(ctx, :put_definition, [edited]))
    fetched = ok!(store(ctx, :fetch_definition, [definition.slug, definition.version]))

    same!(fetched, edited, "storing a draft again must replace the one stored")
  end

  defp run(:definition_absent, ctx) do
    error!(store(ctx, :fetch_definition, ["nonesuch", 1]), :not_found)
    error!(store(ctx, :fetch_published_definition, ["nonesuch"]), :not_found)
  end

  defp run(:definition_already_published, ctx) do
    {:ok, published, _warnings} = Definition.publish(Fixtures.definition())

    validation!(store(ctx, :put_definition, [published]))
  end

  defp run(:definition_published_conflict, ctx) do
    definition = published!(ctx)

    conflict!(store(ctx, :put_definition, [draft_of(definition)]), :published_definition)
  end

  defp run(:publish_freezes, ctx) do
    definition = Fixtures.definition()
    _stored = ok!(store(ctx, :put_definition, [definition]))

    {published, warnings} =
      ok2!(store(ctx, :publish_definition, [definition.slug, definition.version]))

    ensure!(is_list(warnings), "publication must return a warning list")
    ensure!(Definition.published?(published), "publication must freeze the draft")

    ensure!(
      published.checksum == Definition.checksum(published),
      "a published definition's checksum must be the checksum of what was published"
    )

    fetched = ok!(store(ctx, :fetch_definition, [definition.slug, definition.version]))
    same!(fetched, published, "publication must return what the next read returns")
  end

  defp run(:publish_twice, ctx) do
    definition = published!(ctx)

    conflict!(
      store(ctx, :publish_definition, [definition.slug, definition.version]),
      :published_definition
    )
  end

  defp run(:publish_absent, ctx) do
    error!(store(ctx, :publish_definition, ["nonesuch", 1]), :not_found)
  end

  defp run(:publish_previous, ctx) do
    _second = published!(ctx, slug: "ordering", version: 2)

    first = Fixtures.definition(slug: "ordering", version: 1)
    _stored = ok!(store(ctx, :put_definition, [first]))

    validation!(store(ctx, :publish_definition, ["ordering", 1]))

    third = Fixtures.definition(slug: "ordering", version: 3, assurance: :plain)
    _stored = ok!(store(ctx, :put_definition, [third]))
    {_published, warnings} = ok2!(store(ctx, :publish_definition, ["ordering", 3]))

    ensure!(
      Enum.any?(warnings, fn {field, _message} -> field == :assurance end),
      "lowering the assurance below the version in force must warn: #{inspect(warnings)}"
    )
  end

  defp run(:published_latest, ctx) do
    _first = published!(ctx, slug: "latest", version: 1)
    second = published!(ctx, slug: "latest", version: 2)

    draft = Fixtures.definition(slug: "latest", version: 3)
    _stored = ok!(store(ctx, :put_definition, [draft]))

    fetched = ok!(store(ctx, :fetch_published_definition, ["latest"]))
    same!(fetched, second, "the latest published version must win over a later draft")
  end

  defp run(:definition_delete, ctx) do
    definition = Fixtures.definition(slug: "removable")
    _stored = ok!(store(ctx, :put_definition, [definition]))

    ensure!(
      store(ctx, :delete_definition, [definition.slug, definition.version]) == :ok,
      "deleting a stored draft must succeed"
    )

    error!(store(ctx, :fetch_definition, [definition.slug, definition.version]), :not_found)

    published = published!(ctx, slug: "permanent")

    conflict!(
      store(ctx, :delete_definition, [published.slug, published.version]),
      :published_definition
    )
  end

  defp run(:definition_delete_absent, ctx) do
    error!(store(ctx, :delete_definition, ["nonesuch", 1]), :not_found)
  end

  defp run(:definition_dangling_edge, ctx) do
    definition = Fixtures.definition()
    broken = %{definition | edges: Map.put(definition.edges, "sign", [%{target: {:node, "ghost"}}])}

    validation!(store(ctx, :put_definition, [broken]))
  end

  defp run(:definition_bad_guard, ctx) do
    definition = Fixtures.definition()

    broken = %{
      definition
      | edges:
          Map.put(definition.edges, "consent", [
            %{guard: ["add", "consent", 1], target: {:terminal, "declined"}},
            %{target: {:node, "terms"}}
          ])
    }

    validation!(store(ctx, :put_definition, [broken]))
  end

  defp run(:definition_graph, ctx) do
    definition = published!(ctx)
    fetched = ok!(store(ctx, :fetch_published_definition, [definition.slug]))

    analysis = Flow.Analysis.run(fetched)

    ensure!(
      analysis.errors == [],
      "a stored definition must still analyze: #{inspect(analysis.errors)}"
    )

    same!(
      analysis.graph,
      Flow.Analysis.run(definition).graph,
      "a stored definition must rebuild the same graph"
    )
  end

  # --- records ---------------------------------------------------------------

  defp run(:record_plain, ctx) do
    definition = published!(ctx, slug: "plain_record", assurance: :plain)
    record = Fixtures.record(definition, id: "plain-1")

    stored = ok!(store(ctx, :put_submission, [record]))
    fetched = ok!(store(ctx, :fetch_submission, ["plain-1"]))

    same!(stored, fetched, "a write must return what the next read returns")
    same!(fetched, record, "a plain record must come back as it went in")

    ensure!(
      Submission.verify(fetched) == {:error, :not_sealed},
      "a plain record has no bytes to verify"
    )
  end

  defp run(:record_sealed, ctx) do
    definition = published!(ctx, slug: "sealed_record")
    record = Fixtures.record(definition, id: "sealed-1")

    stored = ok!(store(ctx, :put_submission, [record]))
    fetched = ok!(store(ctx, :fetch_submission, ["sealed-1"]))

    same!(stored, fetched, "a write must return what the next read returns")
    same!(fetched, record, "a sealed record must come back as it went in")
    same!(Submission.bytes(fetched), Submission.bytes(record), "the bytes are stored verbatim")
    same!(Submission.digest(fetched), Submission.digest(record), "the digest is stored verbatim")

    ensure!(
      Submission.verify(fetched) == :ok,
      "a record read back from rows must verify against its own stored bytes"
    )
  end

  defp run(:record_idempotent, ctx) do
    definition = published!(ctx, slug: "idempotent")
    record = Fixtures.record(definition, id: "same-1")

    first = ok!(store(ctx, :put_submission, [record]))
    second = ok!(store(ctx, :put_submission, [record]))

    same!(second, first, "storing the same record again must return the stored one")
  end

  defp run(:record_id_reused, ctx) do
    definition = published!(ctx, slug: "reused")
    _stored = ok!(store(ctx, :put_submission, [Fixtures.record(definition, id: "one")]))

    other =
      Fixtures.record(definition,
        id: "one",
        draft: Fixtures.draft(definition, answers: %{"rating" => 2})
      )

    conflict!(store(ctx, :put_submission, [other]), :content_differs)

    kept = ok!(store(ctx, :fetch_submission, ["one"]))
    same!(Submission.answers(kept)["rating"], 4, "a refused write must not have changed anything")
  end

  # The same rule, with the *definition* varied rather than an answer. It is a
  # separate check because it is a separate way to get it wrong: a store that
  # compares the stored record against the definition the incoming one pins
  # will refuse this as a validation error, telling a caller to stop retrying
  # something that is a genuine collision.
  defp run(:record_id_across_definitions, ctx) do
    here = published!(ctx, slug: "reused_here")
    elsewhere = published!(ctx, slug: "reused_elsewhere")

    _stored = ok!(store(ctx, :put_submission, [Fixtures.record(here, id: "one")]))

    conflict!(
      store(ctx, :put_submission, [Fixtures.record(elsewhere, id: "one")]),
      :content_differs
    )

    kept = ok!(store(ctx, :fetch_submission, ["one"]))

    same!(
      Submission.definition_slug(kept),
      "reused_here",
      "a refused write must not have replaced the record that was stored"
    )
  end

  defp run(:record_no_definition, ctx) do
    {:ok, definition, _warnings} = Definition.publish(Fixtures.definition(slug: "unstored"))

    error!(store(ctx, :put_submission, [Fixtures.record(definition, id: "orphan")]), :not_found)
  end

  defp run(:record_unpublished, ctx) do
    draft = Fixtures.definition(slug: "still_draft")
    {:ok, definition, _warnings} = Definition.publish(draft)
    _stored = ok!(store(ctx, :put_definition, [draft]))

    conflict!(
      store(ctx, :put_submission, [Fixtures.record(definition, id: "early")]),
      :unpublished_definition
    )
  end

  defp run(:record_absent, ctx) do
    error!(store(ctx, :fetch_submission, ["nonesuch"]), :not_found)
  end

  defp run(:record_unidentified, ctx) do
    definition = published!(ctx, slug: "unidentified")

    validation!(store(ctx, :put_submission, [Fixtures.record(definition, id: nil)]))
  end

  defp run(:record_correction, ctx) do
    definition = published!(ctx, slug: "corrected")
    original = Fixtures.record(definition, id: "original")
    _stored = ok!(store(ctx, :put_submission, [original]))

    {:ok, correction} = correction(definition, original, "successor", "the age was wrong")
    _stored = ok!(store(ctx, :put_submission, [correction]))

    successor = ok!(store(ctx, :fetch_successor, ["original"]))
    same!(Submission.id(successor), "successor", "the successor must be found from its predecessor")

    same!(
      Submission.supersedes(successor),
      {"original", "the age was wrong"},
      "a correction records what it supersedes and why"
    )

    kept = ok!(store(ctx, :fetch_submission, ["original"]))
    same!(kept, original, "a correction must not touch the record it corrects")
    ensure!(Submission.verify(kept) == :ok, "a corrected record must keep verifying")
  end

  defp run(:record_missing_predecessor, ctx) do
    definition = published!(ctx, slug: "no_predecessor")
    original = Fixtures.record(definition, id: "never_stored")
    {:ok, correction} = correction(definition, original, "lonely", "nothing to correct")

    conflict!(store(ctx, :put_submission, [correction]), :missing_predecessor)
    error!(store(ctx, :fetch_submission, ["lonely"]), :not_found)
  end

  defp run(:record_double_successor, ctx) do
    definition = published!(ctx, slug: "one_successor")
    original = Fixtures.record(definition, id: "first")
    _stored = ok!(store(ctx, :put_submission, [original]))

    {:ok, one} = correction(definition, original, "second", "the first correction")
    _stored = ok!(store(ctx, :put_submission, [one]))

    {:ok, two} = correction(definition, original, "third", "a competing correction")
    conflict!(store(ctx, :put_submission, [two]), :already_superseded)

    error!(store(ctx, :fetch_submission, ["third"]), :not_found)

    successor = ok!(store(ctx, :fetch_successor, ["first"]))
    same!(Submission.id(successor), "second", "the successor must still be the first one written")
  end

  defp run(:record_no_successor, ctx) do
    definition = published!(ctx, slug: "uncorrected")
    _stored = ok!(store(ctx, :put_submission, [Fixtures.record(definition, id: "only")]))

    error!(store(ctx, :fetch_successor, ["only"]), :not_found)
  end

  defp run(:record_withdraw, ctx) do
    plain = published!(ctx, slug: "withdrawable", assurance: :plain)
    _stored = ok!(store(ctx, :put_submission, [Fixtures.record(plain, id: "plain-w")]))

    withdrawn = ok!(store(ctx, :withdraw_submission, ["plain-w"]))
    ensure!(Submission.withdrawn?(withdrawn), "withdrawing a plain record must change its state")

    fetched = ok!(store(ctx, :fetch_submission, ["plain-w"]))
    same!(fetched, withdrawn, "a withdrawal must return what the next read returns")

    validation!(store(ctx, :withdraw_submission, ["plain-w"]))

    sealed = published!(ctx, slug: "unwithdrawable")
    record = Fixtures.record(sealed, id: "sealed-w")
    _stored = ok!(store(ctx, :put_submission, [record]))

    conflict!(store(ctx, :withdraw_submission, ["sealed-w"]), :sealed_record)

    kept = ok!(store(ctx, :fetch_submission, ["sealed-w"]))
    same!(kept, record, "a refused withdrawal must not have changed the record")
  end

  # --- erasure ---------------------------------------------------------------

  # `@erased` is after every fixture's statutory retention lapses, so a check
  # about erasure is about erasure and not about the calendar. The one check
  # that *is* about the calendar names its own moment.
  @erased ~U[2034-01-01 00:00:00.000000Z]

  defp run(:record_erase, ctx) do
    definition = published!(ctx, slug: "erasable", assurance: :plain, retention: nil)
    record = Fixtures.record(definition, id: "erase-1")
    _stored = ok!(store(ctx, :put_submission, [record]))

    tombstone = Tombstone.of(record, "the subject asked", @erased)
    written = ok!(store(ctx, :erase_submission, ["erase-1", tombstone]))

    same!(written, tombstone, "an erasure must return the tombstone it wrote")

    same!(
      ok!(store(ctx, :fetch_tombstone, ["erase-1"])),
      tombstone,
      "an erasure must return what the next read returns"
    )

    error!(store(ctx, :fetch_submission, ["erase-1"]), :not_found)

    ensure!(
      Enum.all?(ok!(store(ctx, :list_seals, [nil, 100])), &(&1.id != "erase-1")),
      "an erased record must be gone from the store, children and all"
    )
  end

  defp run(:record_erase_sealed, ctx) do
    definition = published!(ctx, slug: "unerasable", retention: nil)
    record = Fixtures.record(definition, id: "erase-sealed")
    _stored = ok!(store(ctx, :put_submission, [record]))

    # The rule is `EhSurveys.Store.Erasure.check/3`'s and every store applies
    # the same one, whatever the caller decided (ADR 0022).
    conflict!(
      store(ctx, :erase_submission, ["erase-sealed", Tombstone.of(record, "asked", @erased)]),
      :sealed_record
    )

    same!(
      ok!(store(ctx, :fetch_submission, ["erase-sealed"])),
      record,
      "a refused erasure must not have touched the record"
    )
  end

  defp run(:record_erase_retained, ctx) do
    definition = published!(ctx, slug: "retained", assurance: :plain)
    record = Fixtures.record(definition, id: "erase-retained")
    _stored = ok!(store(ctx, :put_submission, [record]))

    # The fixture declares seven years from a fill in September 2026, so this
    # moment is inside the obligation and `@erased` is outside it.
    early = Tombstone.of(record, "asked", ~U[2030-01-01 00:00:00.000000Z])

    conflict!(store(ctx, :erase_submission, ["erase-retained", early]), :retained)

    ensure!(
      match?({:ok, _record}, store(ctx, :fetch_submission, ["erase-retained"])),
      "a retained record must still be there"
    )

    _erased =
      ok!(store(ctx, :erase_submission, ["erase-retained", Tombstone.of(record, "asked", @erased)]))

    error!(store(ctx, :fetch_submission, ["erase-retained"]), :not_found)
  end

  defp run(:record_erase_superseded, ctx) do
    definition = published!(ctx, slug: "correctable", assurance: :plain, retention: nil)
    original = Fixtures.record(definition, id: "erase-original")
    _stored = ok!(store(ctx, :put_submission, [original]))

    {:ok, correction} = correction(definition, original, "erase-successor", "a typo")
    _stored = ok!(store(ctx, :put_submission, [correction]))

    # Erasing the predecessor would leave the correction naming nothing, so a
    # chain is erased newest first.
    conflict!(
      store(ctx, :erase_submission, ["erase-original", Tombstone.of(original, "asked", @erased)]),
      :already_superseded
    )

    _successor =
      ok!(
        store(ctx, :erase_submission, [
          "erase-successor",
          Tombstone.of(correction, "asked", @erased)
        ])
      )

    _predecessor =
      ok!(
        store(ctx, :erase_submission, [
          "erase-original",
          Tombstone.of(original, "asked", @erased)
        ])
      )
  end

  defp run(:record_erase_mismatched, ctx) do
    definition = published!(ctx, slug: "mismatched", assurance: :plain, retention: nil)
    record = Fixtures.record(definition, id: "erase-mine")
    other = Fixtures.record(definition, id: "erase-yours")

    _stored = ok!(store(ctx, :put_submission, [record]))
    _stored = ok!(store(ctx, :put_submission, [other]))

    # A store writing a tombstone it was handed is writing an assertion about
    # the record it is deleting, and it is the last party able to check it.
    validation!(
      store(ctx, :erase_submission, ["erase-mine", Tombstone.of(other, "asked", @erased)])
    )

    same!(
      ok!(store(ctx, :fetch_submission, ["erase-mine"])),
      record,
      "a refused erasure must not have removed anything"
    )
  end

  defp run(:record_erase_absent, ctx) do
    definition = published!(ctx, slug: "absent_erase", assurance: :plain, retention: nil)
    record = Fixtures.record(definition, id: "never-stored")

    error!(store(ctx, :fetch_tombstone, ["never-stored"]), :not_found)

    error!(
      store(ctx, :erase_submission, ["never-stored", Tombstone.of(record, "asked", @erased)]),
      :not_found
    )
  end

  defp run(:record_erase_id_spent, ctx) do
    definition = published!(ctx, slug: "spent", assurance: :plain, retention: nil)
    record = Fixtures.record(definition, id: "erase-spent")
    _stored = ok!(store(ctx, :put_submission, [record]))

    _erased =
      ok!(store(ctx, :erase_submission, ["erase-spent", Tombstone.of(record, "asked", @erased)]))

    # A tombstone is written once and says the record with that id is gone. A
    # new record under the same id would make it a permanent, undeletable
    # assertion about a record that is there.
    conflict!(store(ctx, :put_submission, [record]), :erased)

    other = Fixtures.record(definition, id: "erase-spent", subject_ref: "somebody-else")
    conflict!(store(ctx, :put_submission, [other]), :erased)
  end

  # --- sweeps ----------------------------------------------------------------

  defp run(:seals_page, ctx) do
    definition = published!(ctx, slug: "sweepable")

    for id <- ["seal-1", "seal-2", "seal-3"] do
      ok!(store(ctx, :put_submission, [Fixtures.record(definition, id: id)]))
    end

    first = ok!(store(ctx, :list_seals, [nil, 2]))
    ensure!(length(first) == 2, "a page must hold at most the limit")

    ids = Enum.map(first, & &1.id)
    ensure!(ids == Enum.sort(ids), "seals must come back ascending by id")

    rest = ok!(store(ctx, :list_seals, [List.last(ids), 2]))
    after_ids = Enum.map(rest, & &1.id)

    ensure!(
      Enum.all?(after_ids, &(&1 > List.last(ids))),
      "the id a page resumes after is exclusive"
    )

    ensure!(
      ok!(store(ctx, :list_seals, [List.last(after_ids), 2])) == [],
      "a page beyond the last record must be empty"
    )

    # The point of a seal: the stored bytes hash to the stored digest, checked
    # without touching the projection (`canon-v1` §8.2).
    for seal <- first ++ rest do
      same!(Verification.check(seal), :ok, "a stored sealed record must verify from its own bytes")
    end
  end

  defp run(:seals_plain, ctx) do
    definition = published!(ctx, slug: "plain_seals", assurance: :plain)
    _stored = ok!(store(ctx, :put_submission, [Fixtures.record(definition, id: "plain-seal")]))

    [seal] = ok!(store(ctx, :list_seals, [nil, 10]))

    same!(seal.assurance, :plain, "a seal must carry the level the record was made at")
    same!(seal.bytes, nil, "a plain record has no bytes")
    same!(seal.digest, nil, "a plain record has no digest")
    same!(Verification.check(seal), :not_sealed, "and that is not a failure")
  end

  defp run(:references_page, ctx) do
    definition = published!(ctx, slug: "referenced", assurance: :plain, retention: nil)

    _one = ok!(store(ctx, :put_submission, [Fixtures.record(definition, id: "ref-1")]))

    anonymous =
      Fixtures.record(definition,
        draft: Fixtures.draft(definition, id: "anon", subject_ref: nil),
        id: "ref-2"
      )

    _two = ok!(store(ctx, :put_submission, [anonymous]))
    _draft = ok!(drafts(ctx, :insert_draft, [Fixtures.draft(definition, id: "ref-draft")]))

    subjects = ok!(store(ctx, :list_references, [:subject, nil, 100]))

    same!(
      subjects,
      [%Reference{kind: :subject, ref: "subject-1", submissions: 1, drafts: 1}],
      "one entry per distinct reference, counted across records and drafts, " <>
        "and a null reference is not a reference"
    )

    refs = Enum.map(ok!(store(ctx, :list_references, [:device, nil, 100])), & &1.ref)
    ensure!(refs == Enum.sort(refs), "references must come back ascending")

    ensure!(
      ok!(store(ctx, :list_references, [:subject, "subject-1", 100])) == [],
      "the reference a page resumes after is exclusive"
    )
  end

  # --- drafts ----------------------------------------------------------------

  defp run(:draft_round_trip, ctx) do
    definition = published!(ctx, slug: "fillable")
    draft = Fixtures.draft(definition, id: "fill-1")

    stored = ok!(drafts(ctx, :insert_draft, [draft]))
    ensure!(is_integer(stored.lock_version), "a stored draft must carry a version token")

    fetched = ok!(drafts(ctx, :fetch_draft, ["fill-1"]))
    same!(fetched, stored, "a write must return what the next read returns")

    same!(
      Map.drop(Map.from_struct(fetched), [:lock_version]),
      Map.drop(Map.from_struct(draft), [:lock_version]),
      "a stored draft must come back holding what it held"
    )

    {:ok, moved} = Draft.put_answer(fetched, "rating", 2, now: fetched.updated_at)
    updated = ok!(drafts(ctx, :update_draft, [moved]))

    ensure!(
      updated.lock_version > stored.lock_version,
      "an update must move the version token forward"
    )

    same!(
      ok!(drafts(ctx, :fetch_draft, ["fill-1"])),
      updated,
      "an update must return what the next read returns"
    )

    ensure!(drafts(ctx, :delete_draft, ["fill-1"]) == :ok, "deleting a stored draft must succeed")
    error!(drafts(ctx, :fetch_draft, ["fill-1"]), :not_found)
  end

  # A signature drawn halfway through a fill is work the draft keeps, so `ink`
  # is part of the state a store round-trips — and it is a separate check
  # because it is a separate way to get it wrong: the answers can survive
  # perfectly while the geometry is dropped, and the fill then cannot be
  # completed at all (`canon-v1` §6.6.4).
  defp run(:draft_ink, ctx) do
    definition = published!(ctx, slug: "inkable")
    draft = Fixtures.draft(definition, id: "fill-ink")

    {:ok, signed} = Draft.put_ink(draft, "sign", Fixtures.ink(), now: draft.updated_at)
    stored = ok!(drafts(ctx, :insert_draft, [signed]))

    same!(stored.ink, signed.ink, "a stored draft must come back holding its geometry")
    same!(stored.outcomes["sign"], :answered, "signing must record the outcome beside the ink")

    fetched = ok!(drafts(ctx, :fetch_draft, ["fill-ink"]))
    same!(fetched.ink, signed.ink, "a write must return what the next read returns")

    {:ok, declined} = Draft.put_outcome(fetched, "sign", :refused, now: fetched.updated_at)
    updated = ok!(drafts(ctx, :update_draft, [declined]))

    same!(updated.ink, %{}, "declining after signing must leave no geometry behind")

    same!(
      ok!(drafts(ctx, :fetch_draft, ["fill-ink"])).ink,
      %{},
      "a cleared capture must stay cleared through a read"
    )
  end

  defp run(:draft_stale, ctx) do
    definition = published!(ctx, slug: "stale_fill")
    stored = ok!(drafts(ctx, :insert_draft, [Fixtures.draft(definition, id: "stale-1")]))

    {:ok, first} = Draft.put_answer(stored, "rating", 1, now: stored.updated_at)
    {:ok, second} = Draft.put_answer(stored, "rating", 5, now: stored.updated_at)

    _won = ok!(drafts(ctx, :update_draft, [first]))
    conflict!(drafts(ctx, :update_draft, [second]), :stale)

    kept = ok!(drafts(ctx, :fetch_draft, ["stale-1"]))
    same!(kept.answers["rating"], 1, "a stale write must not overwrite a newer fill")
  end

  defp run(:draft_concurrent, ctx) do
    definition = published!(ctx, slug: "concurrent_fill")
    stored = ok!(drafts(ctx, :insert_draft, [Fixtures.draft(definition, id: "race-1")]))

    results =
      [1, 5]
      |> Enum.map(fn rating ->
        Task.async(fn ->
          {:ok, moved} = Draft.put_answer(stored, "rating", rating, now: stored.updated_at)
          drafts(ctx, :update_draft, [moved])
        end)
      end)
      |> Task.await_many(15_000)

    won = Enum.count(results, &match?({:ok, _draft}, &1))
    lost = Enum.count(results, &(&1 == {:error, {:conflict, :stale}}))

    ensure!(
      won == 1 and lost == 1,
      "exactly one concurrent writer must win and the other must be told: #{inspect(results)}"
    )
  end

  defp run(:draft_unstored, ctx) do
    definition = published!(ctx, slug: "never_stored_fill")

    validation!(drafts(ctx, :update_draft, [Fixtures.draft(definition, id: "ghost")]))
  end

  defp run(:draft_insert_twice, ctx) do
    definition = published!(ctx, slug: "twice_fill")
    draft = Fixtures.draft(definition, id: "twice-1")
    _stored = ok!(drafts(ctx, :insert_draft, [draft]))

    conflict!(drafts(ctx, :insert_draft, [draft]), :content_differs)
  end

  defp run(:draft_unpublished, ctx) do
    draft = Fixtures.definition(slug: "unpublished_fill")
    {:ok, definition, _warnings} = Definition.publish(draft)
    _stored = ok!(store(ctx, :put_definition, [draft]))

    conflict!(
      drafts(ctx, :insert_draft, [Fixtures.draft(definition, id: "early-fill")]),
      :unpublished_definition
    )
  end

  defp run(:draft_expiry, ctx) do
    definition = published!(ctx, slug: "expiring_fill")

    expired =
      Fixtures.draft(definition,
        id: "expired-1",
        started_at: ~U[2026-01-01 00:00:00.000000Z],
        expires_at: ~U[2026-01-01 01:00:00.000000Z]
      )

    live = Fixtures.draft(definition, id: "live-1")

    _stored = ok!(drafts(ctx, :insert_draft, [expired]))
    _stored = ok!(drafts(ctx, :insert_draft, [live]))

    fetched = ok!(drafts(ctx, :fetch_draft, ["expired-1"]))

    ensure!(
      Draft.expired?(fetched, ~U[2026-06-01 00:00:00Z]),
      "an expired draft must still be readable, so it can be told from one nobody opened"
    )

    swept = ok!(drafts(ctx, :delete_expired_drafts, [~U[2026-06-01 00:00:00.000000Z]]))
    ensure!(swept == 1, "the sweep must remove exactly the expired draft, and said #{swept}")

    error!(drafts(ctx, :fetch_draft, ["expired-1"]), :not_found)
    _live = ok!(drafts(ctx, :fetch_draft, ["live-1"]))
  end

  defp run(:draft_delete_absent, ctx) do
    error!(drafts(ctx, :delete_draft, ["nonesuch"]), :not_found)
  end

  defp run(:draft_bad_scope, ctx) do
    definition = published!(ctx, slug: "bad_scope_fill")
    draft = Fixtures.draft(definition, id: "bad-scope", scope: %{"who" => self()})

    validation!(drafts(ctx, :insert_draft, [draft]))
  end

  # --- one response per person ----------------------------------------------

  defp run(:one_per_subject, ctx) do
    definition = published!(ctx, slug: "one_per_subject", assurance: :plain)
    grant = grant!(subject_ref: "u_1", one_per: :subject)

    _stored = ok!(store(ctx, :put_submission, [answered(definition, grant, "first")]))

    conflict!(
      store(ctx, :put_submission, [answered(definition, grant, "second")]),
      :already_answered
    )

    error!(store(ctx, :fetch_submission, ["second"]), :not_found)

    # Somebody else's slot is somebody else's.
    other = grant!(subject_ref: "u_2", one_per: :subject)
    _stored = ok!(store(ctx, :put_submission, [answered(definition, other, "third")]))
  end

  defp run(:one_per_key, ctx) do
    definition = published!(ctx, slug: "one_per_key", assurance: :plain)
    grant = grant!(one_per: {:key, "sha256:household_7"})

    _stored = ok!(store(ctx, :put_submission, [answered(definition, grant, "first")]))

    conflict!(
      store(ctx, :put_submission, [answered(definition, grant, "second")]),
      :already_answered
    )
  end

  defp run(:one_per_none, ctx) do
    definition = published!(ctx, slug: "one_per_none", assurance: :plain)
    grant = grant!(subject_ref: "u_1")

    _first = ok!(store(ctx, :put_submission, [answered(definition, grant, "first")]))
    second = ok!(store(ctx, :put_submission, [answered(definition, grant, "second")]))

    ensure!(
      is_nil(Submission.dedup_key(second)),
      "a grant that asks for no slot must produce a record that occupies none"
    )
  end

  defp run(:one_per_across_versions, ctx) do
    first = published!(ctx, slug: "one_per_versions", version: 1, assurance: :plain)
    second = published!(ctx, slug: "one_per_versions", version: 2, assurance: :plain)
    grant = grant!(subject_ref: "u_1", one_per: :subject)

    _stored = ok!(store(ctx, :put_submission, [answered(first, grant, "on_v1")]))

    conflict!(
      store(ctx, :put_submission, [answered(second, grant, "on_v2")]),
      :already_answered
    )
  end

  defp run(:one_per_correction, ctx) do
    definition = published!(ctx, slug: "one_per_corrected", assurance: :plain)
    grant = grant!(subject_ref: "u_1", one_per: :subject)

    original = answered(definition, grant, "original")
    _stored = ok!(store(ctx, :put_submission, [original]))

    {:ok, correction} = correction(definition, original, "successor", "the age was wrong")

    ensure!(
      is_nil(Submission.dedup_key(correction)),
      "a correction must take no slot; its predecessor holds one"
    )

    _stored = ok!(store(ctx, :put_submission, [correction]))
  end

  # --- invitations -----------------------------------------------------------

  defp run(:invitation_round_trip, ctx) do
    {invitation, _token} = minted!("inv_round_trip")

    stored = ok!(invitations(ctx, :put_invitation, [invitation]))
    same!(stored, invitation, "a write must return what the next read returns")

    fetched = ok!(invitations(ctx, :fetch_invitation, ["inv_round_trip"]))
    same!(fetched, invitation, "a stored invitation must come back as it went in")

    ensure!(
      not (inspect(fetched) =~ fetched.token_hash),
      "an invitation must not print the key to its own capability"
    )
  end

  defp run(:invitation_absent, ctx) do
    error!(invitations(ctx, :fetch_invitation, ["nonesuch"]), :not_found)
    error!(invitations(ctx, :revoke_invitation, ["nonesuch", now()]), :not_found)
    error!(invitations(ctx, :redeem_invitation, ["not-a-real-token", now()]), :not_found)
  end

  defp run(:invitation_twice, ctx) do
    {invitation, _token} = minted!("inv_twice")
    _stored = ok!(invitations(ctx, :put_invitation, [invitation]))

    conflict!(invitations(ctx, :put_invitation, [invitation]), :content_differs)
  end

  defp run(:invitation_redeem, ctx) do
    {invitation, token} = minted!("inv_redeem", max_uses: 2, subject_ref: "u_1")
    _stored = ok!(invitations(ctx, :put_invitation, [invitation]))

    {grant, spent} = ok2!(invitations(ctx, :redeem_invitation, [token, now()]))

    same!(grant.subject_ref, "u_1", "redeeming must mint the grant the invitation carries")
    same!(grant.identity_method, "invitation", "the identity method comes from the invitation")
    same!(spent.uses_remaining, 1, "redeeming must spend exactly one use")

    fetched = ok!(invitations(ctx, :fetch_invitation, ["inv_redeem"]))
    same!(fetched, spent, "a redemption must return what the next read returns")
  end

  defp run(:invitation_exhausted, ctx) do
    {invitation, token} = minted!("inv_exhausted")
    _stored = ok!(invitations(ctx, :put_invitation, [invitation]))

    {_grant, _spent} = ok2!(invitations(ctx, :redeem_invitation, [token, now()]))
    conflict!(invitations(ctx, :redeem_invitation, [token, now()]), :exhausted)
  end

  defp run(:invitation_expired, ctx) do
    {invitation, token} = minted!("inv_expired", expires_at: ~U[2026-01-01 00:00:00.000000Z])
    _stored = ok!(invitations(ctx, :put_invitation, [invitation]))

    conflict!(
      invitations(ctx, :redeem_invitation, [token, ~U[2026-06-01 00:00:00.000000Z]]),
      :expired
    )
  end

  defp run(:invitation_revoked, ctx) do
    {invitation, token} = minted!("inv_revoked")
    _stored = ok!(invitations(ctx, :put_invitation, [invitation]))

    revoked = ok!(invitations(ctx, :revoke_invitation, ["inv_revoked", now()]))
    ensure!(not is_nil(revoked.revoked_at), "revoking must record when it happened")

    conflict!(invitations(ctx, :redeem_invitation, [token, now()]), :revoked)

    # Twice is somebody clicking twice, and the first moment is the fact.
    again = ok!(invitations(ctx, :revoke_invitation, ["inv_revoked", now()]))
    same!(again.revoked_at, revoked.revoked_at, "revoking again must keep the first moment")
  end

  defp run(:invitation_concurrent, ctx) do
    {invitation, token} = minted!("inv_race")
    _stored = ok!(invitations(ctx, :put_invitation, [invitation]))

    results =
      [1, 2]
      |> Enum.map(fn _attempt ->
        Task.async(fn -> invitations(ctx, :redeem_invitation, [token, now()]) end)
      end)
      |> Task.await_many(15_000)

    won = Enum.count(results, &match?({:ok, _grant, _invitation}, &1))
    lost = Enum.count(results, &(&1 == {:error, {:conflict, :exhausted}}))

    ensure!(
      won == 1 and lost == 1,
      "a one-use invitation must be redeemed once, whoever asks at the same moment: " <>
        inspect(results)
    )
  end

  defp run(:invitation_sweep, ctx) do
    {expired, _token} = minted!("inv_stale", expires_at: ~U[2026-01-01 00:00:00.000000Z])
    {live, _token} = minted!("inv_live")

    _stored = ok!(invitations(ctx, :put_invitation, [expired]))
    _stored = ok!(invitations(ctx, :put_invitation, [live]))

    swept = ok!(invitations(ctx, :delete_expired_invitations, [~U[2026-06-01 00:00:00.000000Z]]))
    ensure!(swept == 1, "the sweep must remove exactly the expired invitation, and said #{swept}")

    error!(invitations(ctx, :fetch_invitation, ["inv_stale"]), :not_found)
    _live = ok!(invitations(ctx, :fetch_invitation, ["inv_live"]))
  end

  # --- calling a store ------------------------------------------------------

  # Every call goes through here, so that every result is checked against the
  # documented outcomes whatever the check was actually looking for. An
  # undocumented return value is the one failure a reader cannot catch.
  defp store(ctx, function, args) do
    outcome!(ctx.store, function, apply(ctx.store, function, args ++ [ctx.opts]))
  end

  defp drafts(ctx, function, args) do
    outcome!(ctx.drafts, function, apply(ctx.drafts, function, args ++ [ctx.opts]))
  end

  defp invitations(ctx, function, args) do
    outcome!(ctx.invitations, function, apply(ctx.invitations, function, args ++ [ctx.opts]))
  end

  defp outcome!(module, function, result) do
    ensure!(
      Store.outcome?(result),
      "#{inspect(module)}.#{function} answered #{inspect(result)}, " <>
        "which is not one of the documented outcomes"
    )

    result
  end

  # --- helpers --------------------------------------------------------------

  defp now, do: ~U[2026-09-09 10:00:00.000000Z]

  defp grant!(attrs) do
    {:ok, grant} = Grant.new(Keyword.put_new(attrs, :identity_method, "conformance"))
    grant
  end

  # A record made under a grant, so that the slot the grant asks for reaches
  # the store the way a fill would deliver it.
  defp answered(definition, grant, id) do
    draft = Fixtures.draft(definition, id: "draft_#{id}", grant: grant)

    Fixtures.record(definition, id: id, draft: draft, grant: grant)
  end

  # An invitation that has already expired is minted before it expired, which
  # is the only way to have one: `mint/1` refuses an expiry that is not after
  # the moment of minting.
  defp minted!(id, attrs \\ []) do
    expires_at = Keyword.get(attrs, :expires_at, ~U[2030-01-01 00:00:00.000000Z])

    {:ok, invitation, token} =
      Invitation.mint(
        Keyword.merge(
          [
            id: id,
            definition_slug: "conformance",
            identity_method: "invitation",
            created_at: DateTime.add(expires_at, -3600, :second),
            expires_at: expires_at
          ],
          attrs
        )
      )

    {invitation, token}
  end

  defp published!(ctx, opts \\ []) do
    definition = Fixtures.definition(opts)
    _stored = ok!(store(ctx, :put_definition, [definition]))

    {published, _warnings} =
      ok2!(store(ctx, :publish_definition, [definition.slug, definition.version]))

    published
  end

  defp draft_of(definition) do
    %{definition | status: :draft, published_at: nil, published_by: nil, checksum: nil}
  end

  defp relabel(definition, key, label) do
    questions =
      Enum.map(definition.questions, fn question ->
        if question.key == key, do: %{question | label: label}, else: question
      end)

    %{definition | questions: questions}
  end

  defp correction(definition, original, id, reason) do
    draft = Fixtures.draft(definition, id: "correcting", answers: %{"rating" => 5})
    {:ok, traversal} = Fixtures.traverse(definition, draft)

    Submission.correct(original, draft,
      id: id,
      reason: reason,
      definition: definition,
      path: traversal.path,
      channel: "kiosk",
      identity_method: "operator_witnessed",
      signer_role: "subject",
      ink: %{"sign" => Fixtures.ink()},
      submitted_at: ~U[2026-09-08 09:00:00.000000Z],
      received_at: ~U[2026-09-08 09:00:01.000000Z],
      flow_version: "flow-v1"
    )
  end

  defp ok!({:ok, value}), do: value

  defp ok!(other) do
    raise "expected success, and the store answered #{inspect(other)}"
  end

  defp ok2!({:ok, value, warnings}), do: {value, warnings}

  defp ok2!(other) do
    raise "expected success with warnings, and the store answered #{inspect(other)}"
  end

  defp error!({:error, reason}, reason), do: :ok

  defp error!(other, reason) do
    raise "expected {:error, #{inspect(reason)}}, and the store answered #{inspect(other)}"
  end

  defp conflict!(result, reason), do: error!(result, {:conflict, reason})

  defp validation!({:error, {:validation, errors}}) when errors != [], do: :ok

  defp validation!(other) do
    raise "expected a validation error, and the store answered #{inspect(other)}"
  end

  defp same!(actual, expected, description) do
    ensure!(
      actual == expected,
      "#{description}\n\n  stored:   #{inspect(actual, limit: 12)}\n  expected: #{inspect(expected, limit: 12)}"
    )
  end

  defp ensure!(true, _description), do: :ok
  defp ensure!(_false, description), do: raise(description)
end
