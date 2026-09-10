defmodule EhSurveys.Store.SubmissionTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Definition
  alias EhSurveys.Integrity
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Store.Submission, as: Rows
  alias EhSurveys.Submission

  defp loaders, do: [loaders: Fixtures.loaders()]

  defp published(opts \\ []) do
    {:ok, published, _warnings} = Definition.publish(Fixtures.definition(opts))
    published
  end

  defp rows!(record, definition) do
    {:ok, rows} = Rows.to_rows(record, definition, loaders())
    rows
  end

  describe "what the rows carry" do
    test "the path in presentation order, with the edge ordinal that was taken" do
      definition = published()
      rows = rows!(Fixtures.record(definition), definition)

      assert Enum.map(rows.path, & &1.position) == Enum.to_list(0..15)
      assert Enum.map(rows.path, & &1.question_key) == Fixtures.keys()

      consent = hd(rows.path)
      assert consent.edge_position == 1, "the unguarded second edge was the one taken"
      assert consent.outcome == :answered

      terms = Enum.find(rows.path, &(&1.question_key == "terms"))
      assert terms.outcome == :presented
    end

    test "one answer row per answered question that solicits a value" do
      definition = published()
      rows = rows!(Fixtures.record(definition), definition)

      keys = Enum.map(rows.answers, & &1.question_key)

      refute "terms" in keys, "a statement contributes no answer (canon-v1 §6.4.2)"
      refute "sign" in keys, "a signature's geometry is in ink, not in answers"
      assert "age" in keys
      assert Enum.find(rows.answers, &(&1.question_key == "age")).value == 37.5
    end

    test "the answer's own type, so a stored answer names the question it belongs to" do
      definition = published()
      rows = rows!(Fixtures.record(definition), definition)

      assert Enum.find(rows.answers, &(&1.question_key == "clinic")).question_type ==
               "conformance_choice"
    end

    test "a selection projection wherever the options are stored as rows" do
      definition = published()
      rows = rows!(Fixtures.record(definition), definition)

      by_key = Map.new(rows.answers, &{&1.question_key, &1.selections})

      assert by_key["colour"] == [%{position: 0, option_value: "red"}]

      assert by_key["symptoms"] == [
               %{position: 0, option_value: "cough"},
               %{position: 1, option_value: "fever"}
             ]

      assert by_key["priorities"] == [
               %{position: 0, option_value: "speed"},
               %{position: 1, option_value: "cost"}
             ]

      assert by_key["clinic"] == [%{position: 0, option_value: "north"}]
      assert by_key["times"] == [], "a grid's answer stays in the heterogeneous value"
      assert by_key["age"] == [], "a type with no options projects no selection"
    end

    test "no selection for a host type whose options stay in its configuration" do
      definition = published()
      {:ok, rows} = Rows.to_rows(Fixtures.record(definition), definition, loaders: [])

      assert Enum.find(rows.answers, &(&1.question_key == "clinic")).selections == []
    end

    test "the ink as its own columns, with captured_with left to the milestone that owns it" do
      definition = published()
      rows = rows!(Fixtures.record(definition), definition)

      assert [%{question_key: "sign", w: 400, h: 200, strokes: strokes}] = rows.ink
      assert strokes == [[[0.0, 0.0], [0.5, 0.25], [1.0, 1.0]]]
      refute Map.has_key?(hd(rows.ink), :captured_with)
    end

    test "one hash row, over the bytes the record was sealed with" do
      definition = published()
      record = Fixtures.record(definition)
      rows = rows!(record, definition)

      assert [%{algo: "sha256", digest: digest, computed_at: computed_at}] = rows.hashes

      assert Integrity.digest(Submission.bytes(record)) ==
               "sha256:" <> Base.encode16(digest, case: :lower)

      assert computed_at == Submission.received_at(record)
    end

    test "no hash row and no bytes for a plain record, but still a flow version" do
      definition = published(slug: "plain_rows", assurance: :plain)
      rows = rows!(Fixtures.record(definition), definition)

      assert rows.hashes == []
      assert is_nil(rows.signed_payload)
      assert rows.flow_version == "flow-v1"
    end

    test "refuses a record that names no flow specification" do
      definition = published(slug: "flowless", assurance: :plain)
      record = Fixtures.record(definition, flow_version: nil)

      assert {:error, [flow_version: {message, []}]} = Rows.to_rows(record, definition, loaders())
      assert message =~ "at every level"
    end

    test "refuses a digest whose hexadecimal half cannot be read" do
      definition = published(slug: "bad_digest")
      record = Fixtures.record(definition)
      members = %{digest: "sha3_512:not-hexadecimal"}

      # A record naming an algorithm this version cannot compute loads without
      # its digest being checked, so an unreadable one can reach a write.
      assert {:ok, unreadable} = reseal(record, definition, members)

      assert {:error, [digest: {message, _options}]} =
               Rows.to_rows(unreadable, definition, loaders())

      assert message =~ "lowercase"
    end

    test "the scope as a tagged envelope rather than as a map" do
      definition = published()
      rows = rows!(Fixtures.record(definition), definition)

      assert is_binary(rows.scope)
      assert String.starts_with?(rows.scope, EhSurveys.Store.Scope.tag())
    end
  end

  describe "the default options" do
    test "are no host loaders, which a record of built-in types needs none of" do
      definition = published(slug: "builtin_record")
      record = Fixtures.record(definition)

      assert {:ok, rows} = Rows.to_rows(record, definition)
      assert {:ok, loaded} = Rows.from_rows(rows, definition)

      assert Submission.answers(loaded)["clinic"] == "north",
             "a host type's answer is a value, and reading one needs no loader"
    end
  end

  describe "a record a store must not write" do
    test "refuses a record with no id" do
      definition = published()

      assert {:error, [id: {message, []}]} =
               Rows.to_rows(Fixtures.record(definition, id: nil), definition, loaders())

      assert message =~ "identified by whatever stores it"
    end

    test "refuses a definition that is not the version the record pinned" do
      definition = published()
      other = published(slug: "elsewhere")

      assert {:error, [definition: {message, _options}]} =
               Rows.to_rows(Fixtures.record(definition), other, loaders())

      assert message =~ "the record pinned"
    end

    test "refuses an unpublished definition" do
      definition = published()

      assert {:error, [definition: {message, []}]} =
               Rows.to_rows(Fixtures.record(definition), Fixtures.definition(), loaders())

      assert message =~ "must be published"
    end

    test "refuses a definition whose level disagrees with the record's" do
      definition = published()
      relevelled = %{definition | assurance: :signed}

      assert {:error, [assurance: {_message, options}]} =
               Rows.to_rows(Fixtures.record(definition), relevelled, loaders())

      assert options[:level] == :sealed
      assert options[:declared] == :signed
    end

    test "refuses a snapshot the pinned definition does not reconstruct" do
      definition = published()
      record = Fixtures.record(definition)
      relabelled = relabel(definition, "age", "How old are you?")

      assert {:error, [questions: {message, _options}]} =
               Rows.to_rows(record, relabelled, loaders())

      assert message =~ "reconstructed from its pinned definition"
    end

    test "refuses a scope that is not data" do
      definition = published()
      draft = Fixtures.draft(definition, scope: %{"who" => self()})

      assert {:error, [scope: {message, [term: :pid]}]} =
               Rows.to_rows(Fixtures.record(definition, draft: draft), definition, loaders())

      assert message =~ "not data"
    end

    test "refuses geometry that is not the §6.7 shape" do
      definition = published()

      record =
        Fixtures.record(definition, ink: %{"sign" => %{"h" => 200, "strokes" => [], "w" => 0}})

      assert {:error, [{"sign", {message, _options}}]} = Rows.to_rows(record, definition, loaders())
      assert message =~ "canon-v1 §6.7"
    end

    test "refuses something that is not a definition" do
      definition = published()

      assert {:error, [definition: _]} =
               Rows.to_rows(Fixtures.record(definition), :nothing, loaders())
    end
  end

  describe "rows a store must not return" do
    test "refuse a version the definition does not match" do
      definition = published()
      rows = rows!(Fixtures.record(definition), definition)

      assert {:error, [definition: _]} =
               Rows.from_rows(rows, published(slug: "elsewhere"), loaders())
    end

    test "refuse a level nothing declares" do
      definition = published()
      rows = %{rows!(Fixtures.record(definition), definition) | assurance: "notarised"}

      assert {:error, [assurance: _]} = Rows.from_rows(rows, definition, loaders())
    end

    test "refuse a state nothing declares" do
      definition = published()
      rows = %{rows!(Fixtures.record(definition), definition) | state: "abandoned"}

      assert {:error, [state: _]} = Rows.from_rows(rows, definition, loaders())
    end

    test "refuse an outcome nothing declares" do
      definition = published()

      rows =
        Map.update!(rows!(Fixtures.record(definition), definition), :path, fn [first | rest] ->
          [%{first | outcome: "abandoned"} | rest]
        end)

      assert {:error, [{"consent", _}]} = Rows.from_rows(rows, definition, loaders())
    end

    test "refuse a path that is not a list of rows" do
      definition = published()
      rows = %{rows!(Fixtures.record(definition), definition) | path: %{}}

      assert {:error, [path: _]} = Rows.from_rows(rows, definition, loaders())
    end

    test "refuse hashes that are not a list of rows" do
      definition = published()
      rows = %{rows!(Fixtures.record(definition), definition) | hashes: %{}}

      assert {:error, [hashes: _]} = Rows.from_rows(rows, definition, loaders())
    end

    test "refuse a hash row with no digest bytes" do
      definition = published()

      rows =
        Map.update!(rows!(Fixtures.record(definition), definition), :hashes, fn [row] ->
          [%{row | digest: ""}]
        end)

      assert {:error, [digest: {message, []}]} = Rows.from_rows(rows, definition, loaders())
      assert message =~ "no digest bytes"
    end

    test "refuse a scope this node cannot read" do
      definition = published()
      rows = %{rows!(Fixtures.record(definition), definition) | scope: "ehs9-something-else"}

      assert {:error, [scope: _]} = Rows.from_rows(rows, definition, loaders())
    end

    test "refuse a projection that no longer encodes to the stored bytes" do
      definition = published()

      rows =
        Map.update!(rows!(Fixtures.record(definition), definition), :answers, fn answers ->
          Enum.map(answers, fn
            %{question_key: "age"} = row -> %{row | value: 38.5}
            row -> row
          end)
        end)

      assert {:error, [signed_payload: {message, []}]} =
               Rows.from_rows(rows, definition, loaders())

      assert message =~ "the projection"
    end

    test "refuse something that is not a definition" do
      definition = published()
      rows = rows!(Fixtures.record(definition), definition)

      assert {:error, [definition: _]} = Rows.from_rows(rows, :nothing, loaders())
    end
  end

  describe "several digests over one set of bytes" do
    test "prefer the algorithm this version can compute" do
      definition = published()
      record = Fixtures.record(definition)
      rows = rows!(record, definition)
      [sha256] = rows.hashes

      future = %{algo: "sha3_512", digest: <<1, 2, 3>>, computed_at: sha256.computed_at}

      assert {:ok, loaded} =
               Rows.from_rows(%{rows | hashes: [future, sha256]}, definition, loaders())

      assert Submission.digest(loaded) == Submission.digest(record)
      assert Submission.verify(loaded) == :ok
    end

    test "report an algorithm this version cannot compute rather than calling the record broken" do
      definition = published()
      record = Fixtures.record(definition)
      rows = rows!(record, definition)

      future = %{
        algo: "sha3_512",
        digest: <<1, 2, 3>>,
        computed_at: ~U[2026-09-07 08:30:01.000000Z]
      }

      assert {:ok, loaded} = Rows.from_rows(%{rows | hashes: [future]}, definition, loaders())
      assert Submission.verify(loaded) == {:error, :unknown_algorithm}
      assert Submission.bytes(loaded) == Submission.bytes(record)
    end
  end

  describe "to_candidate/1" do
    test "carries the identity, the digest and the moment, and nothing else" do
      definition = published()
      record = Fixtures.record(definition)
      rows = rows!(record, definition)

      assert {:ok, candidate} =
               Rows.to_candidate(%{
                 id: rows.id,
                 submitted_at: rows.submitted_at,
                 hashes: rows.hashes
               })

      assert candidate.id == rows.id
      assert candidate.digest == Submission.digest(record)
      assert candidate.submitted_at == rows.submitted_at

      # Three fields: a stamp needs the digest, and a host prioritising by age
      # needs the moment. No bytes, no answers, no path.
      assert candidate |> Map.from_struct() |> Map.keys() |> Enum.sort() ==
               [:digest, :id, :submitted_at]
    end

    test "applies the same digest-choice rule to_seal/1 applies" do
      # One rule, one place: which hash row is *the* digest has a §7.5 reading
      # in it, and a stamp taken over the wrong one of a record's digests would
      # be a token binding to bytes nobody asked about.
      definition = published()
      record = Fixtures.record(definition)
      rows = rows!(record, definition)
      [sha256] = rows.hashes
      future = %{algo: "sha3_512", digest: <<1, 2, 3>>, computed_at: sha256.computed_at}

      hashes = [future, sha256]
      assert {:ok, seal} = Rows.to_seal(%{rows | hashes: hashes})

      assert {:ok, candidate} =
               Rows.to_candidate(%{id: rows.id, submitted_at: rows.submitted_at, hashes: hashes})

      assert candidate.digest == seal.digest
    end

    test "a record with no hash row is an error rather than a candidate with no digest" do
      # Unreachable in the PostgreSQL adapter, where the hash row of a sealed
      # record cannot be removed — asserted there. A store that lost one is
      # still a store, and this says so rather than handing back a candidate a
      # stamp cannot be taken over.
      assert Rows.to_candidate(%{id: "sub_1", submitted_at: nil, hashes: []}) ==
               {:error, [digest: {"is stored with no digest bytes", []}]}
    end

    test "a hash row with no digest bytes is the error that row deserves" do
      assert {:error, [digest: {message, _}]} =
               Rows.to_candidate(%{
                 id: "sub_1",
                 submitted_at: nil,
                 hashes: [%{algo: "sha256", digest: "", computed_at: nil}]
               })

      assert message =~ "no digest bytes"
    end
  end

  describe "snapshot/2" do
    test "is what the payload's questions member holds, for the nodes on the path" do
      definition = published()
      record = Fixtures.record(definition)

      assert Rows.snapshot(definition, Submission.path(record)) == Submission.questions(record)
    end

    test "carries the option labels as well as their values" do
      definition = published()
      snapshot = Rows.snapshot(definition, [%{question: "colour", edge: 0, outcome: :answered}])

      assert snapshot["colour"]["options"] == [
               %{"label" => "Red", "value" => "red"},
               %{"label" => "Blue", "value" => "blue"}
             ]
    end

    test "ignores a path step naming a question the definition does not declare" do
      definition = published()

      assert Rows.snapshot(definition, [%{question: "ghost", edge: 0, outcome: :answered}]) == %{}
    end
  end

  defp reseal(record, definition, changes) do
    rows = rows!(record, definition)

    Submission.load(
      Map.merge(
        %{
          id: rows.id,
          definition_slug: rows.definition_slug,
          definition_version: rows.definition_version,
          assurance: rows.assurance,
          state: rows.state,
          channel: rows.channel,
          identity_method: rows.identity_method,
          signer_role: rows.signer_role,
          subject_ref: rows.subject_ref,
          operator_ref: rows.operator_ref,
          device_ref: rows.device_ref,
          scope: Submission.context(record).scope,
          submitted_at: rows.submitted_at,
          received_at: rows.received_at,
          answers: Submission.answers(record),
          path: Submission.path(record),
          ink: Submission.ink(record),
          questions: Submission.questions(record),
          signed_payload: rows.signed_payload,
          digest: Submission.digest(record),
          canon_version: rows.canon_version,
          flow_version: rows.flow_version,
          supersedes_id: nil,
          superseded_reason: nil
        },
        changes
      )
    )
  end

  defp relabel(definition, key, label) do
    questions =
      Enum.map(definition.questions, fn question ->
        if question.key == key, do: %{question | label: label}, else: question
      end)

    %{definition | questions: questions}
  end
end
