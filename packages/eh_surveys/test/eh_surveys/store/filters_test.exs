defmodule EhSurveys.Store.FiltersTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Grant
  alias EhSurveys.Store.Filters
  alias EhSurveys.Store.Scope

  doctest Filters

  defp grant!(attrs \\ []) do
    {:ok, grant} = Grant.new(Keyword.put_new(attrs, :identity_method, "staff_sso"))
    grant
  end

  defp new!(given, opts \\ []) do
    {:ok, filters} =
      Filters.new(
        "intake",
        given,
        Keyword.get_lazy(opts, :grant, &grant!/0),
        Keyword.get(opts, :read, :answers)
      )

    filters
  end

  describe "new/4" do
    test "defaults are the safe ones" do
      filters = new!([])

      assert filters.slug == "intake"
      assert filters.include == :current, "a superseded record is excluded by default"
      assert filters.scope == {:is, nil}, "an unscoped grant reads the records with no scope"
      assert filters.state == nil, "a withdrawn record is not hidden by default"
      assert filters.limit == Filters.default_limit()
      assert filters.keys == nil
      assert filters.answers == []
      assert filters.after == nil
    end

    test "reads every column" do
      filters =
        new!(
          version: 3,
          submitted_from: ~U[2026-01-01 00:00:00Z],
          submitted_until: ~U[2026-02-01 00:00:00Z],
          state: :withdrawn,
          subject_ref: "u_1",
          keys: ["colour", "colour", "age"],
          include: :superseded,
          limit: 7
        )

      assert filters.version == 3
      assert filters.state == :withdrawn
      assert filters.subject_ref == {:is, "u_1"}
      assert filters.keys == ["colour", "age"], "a key named twice is one key"
      assert filters.include == :superseded
      assert filters.limit == 7
    end

    test "an absent subject and an explicit nil are different requests" do
      assert new!([]).subject_ref == nil
      assert new!(subject_ref: nil).subject_ref == {:is, nil}
    end

    test "collects every reason at once, rather than the first" do
      assert {:error, errors} =
               Filters.new("intake", [version: 0, state: :pending, limit: -1], grant!(), :answers)

      assert Keyword.keys(errors) |> Enum.sort() == [:limit, :state, :version]
    end

    test "a page cannot exceed the maximum, and is not clamped to it" do
      assert new!(limit: Filters.max_limit()).limit == Filters.max_limit()

      assert {:error, [limit: {message, values}]} =
               Filters.new("intake", [limit: Filters.max_limit() + 1], grant!(), :answers)

      assert message =~ "between 1 and %{max} rows"
      assert values[:max] == Filters.max_limit()
    end

    test "a map of filters is read as a keyword list, and anything else is not" do
      assert new!(%{limit: 5}).limit == 5

      assert {:error, [filters: _]} = Filters.new("intake", "limit=5", grant!(), :answers)
      assert {:error, [filters: _]} = Filters.new("intake", ["limit"], grant!(), :answers)
    end

    test "an explicit nil is an absent filter, for every column that has one" do
      # A host building filters from optional request parameters produces
      # `nil`s, and a `nil` that meant "select nothing" would answer a
      # different question from the one it was asked.
      filters =
        new!(
          version: nil,
          submitted_from: nil,
          submitted_until: nil,
          state: nil,
          keys: nil,
          answers: nil,
          include: nil,
          limit: nil,
          after: nil
        )

      assert filters.version == nil
      assert filters.submitted_from == nil
      assert filters.submitted_until == nil
      assert filters.state == nil
      assert filters.keys == nil
      assert filters.answers == []
      assert filters.include == :current
      assert filters.limit == Filters.default_limit()
      assert filters.after == nil
    end

    test "a value of the wrong shape is refused, naming the column" do
      for {given, field} <- [
            {[version: "3"], :version},
            {[version: 1.5], :version},
            {[submitted_from: ~N[2026-01-01 00:00:00]], :submitted_from},
            {[submitted_until: "2026-01-01"], :submitted_until},
            {[state: "complete"], :state},
            {[subject_ref: 7], :subject_ref},
            {[subject_ref: ""], :subject_ref},
            {[keys: "colour"], :keys},
            {[keys: []], :keys},
            {[keys: ["Colour"]], :keys},
            {[answers: "age > 3"], :answers},
            {[include: "current"], :include},
            {[limit: 1.5], :limit},
            {[after: [id: "s_1"]], :after}
          ] do
        assert {:error, errors} = Filters.new("intake", given, grant!(), :answers),
               "#{inspect(given)} was accepted"

        assert Keyword.has_key?(errors, field), "#{inspect(given)} named #{inspect(errors)}"
      end
    end

    test "a slug that is not a string is refused rather than matched against a pattern" do
      assert {:error, [slug: {message, _values}]} = Filters.new(:intake, [], grant!(), :answers)
      assert message =~ "named by its slug"

      assert {:error, [slug: _]} = Filters.new("Intake Form", [], grant!(), :answers)
    end

    test "a cursor carries a moment and an identifier, and an answer's key" do
      cursor = %{submitted_at: ~U[2026-01-01 00:00:00Z], id: "s_1"}
      assert new!(after: cursor).after == cursor

      answer = Map.put(cursor, :question_key, "colour")
      assert new!(after: answer).after == answer

      for bad <- [%{id: "s_1"}, %{submitted_at: ~U[2026-01-01 00:00:00Z]}, %{}] do
        assert {:error, [after: _]} = Filters.new("intake", [after: bad], grant!(), :answers)
      end

      assert {:error, [after: {message, _values}]} =
               Filters.new(
                 "intake",
                 [after: Map.put(cursor, :question_key, "Colour")],
                 grant!(),
                 :answers
               )

      assert message =~ "question_key"

      assert {:error, [after: {message, _values}]} =
               Filters.new(
                 "intake",
                 [after: Map.put(cursor, :question_key, :colour)],
                 grant!(),
                 :answers
               )

      assert message =~ "question_key"
    end
  end

  describe "conditions" do
    test "the value's own type says which generated column is read" do
      filters =
        new!(
          answers: [
            {"name", :eq, "Ada"},
            {"age", :gte, 18},
            {"agree", :ne, false},
            {"seen_on", :lt, ~D[2026-01-01]}
          ]
        )

      assert Enum.map(filters.answers, & &1.type) == [:text, :number, :boolean, :date]
      assert Enum.map(filters.answers, & &1.op) == [:eq, :gte, :ne, :lt]
      assert Enum.map(filters.answers, & &1.key) == ["name", "age", "agree", "seen_on"]
    end

    test "a boolean is equal or not, and nothing else" do
      for op <- [:lt, :lte, :gt, :gte] do
        assert {:error, [answers: {message, values}]} =
                 Filters.new("intake", [answers: [{"agree", op, true}]], grant!(), :answers)

        assert message =~ "a boolean is equal or not"
        assert values[:op] == op
      end
    end

    test "a value the columns cannot hold is refused" do
      for value <- [nil, %{"a" => 1}, ["a"], self(), ~T[10:00:00]] do
        assert {:error, [answers: {message, _values}]} =
                 Filters.new("intake", [answers: [{"a", :eq, value}]], grant!(), :answers)

        assert message =~ "a value is a string, a number, a boolean or a Date"
      end
    end

    test "a condition that is not a triple is refused with what it was" do
      assert {:error, [answers: {message, _values}]} =
               Filters.new("intake", [answers: ["age > 3"]], grant!(), :answers)

      assert message =~ "{question key, operator, value}"
    end
  end

  describe "matches?/3" do
    test "reads the column the schema would have generated" do
      assert Filters.matches?(%{key: "a", op: :eq, type: :text, value: "x"}, "text", "x")
      assert Filters.matches?(%{key: "a", op: :gte, type: :number, value: 4}, "scale", 4)
      assert Filters.matches?(%{key: "a", op: :eq, type: :boolean, value: true}, "consent", true)

      assert Filters.matches?(
               %{key: "a", op: :lte, type: :date, value: ~D[2026-01-01]},
               "date",
               "2026-01-01"
             )
    end

    test "an absent column matches nothing, and that includes a negation" do
      # `value_number` is null for a `text` answer, and `NULL <> 4` is not true.
      refute Filters.matches?(%{key: "a", op: :ne, type: :number, value: 4}, "text", "4")
      refute Filters.matches?(%{key: "a", op: :eq, type: :number, value: 4}, "text", "4")
      refute Filters.matches?(%{key: "a", op: :ne, type: :boolean, value: true}, "text", "yes")
      refute Filters.matches?(%{key: "a", op: :ne, type: :date, value: ~D[2026-01-01]}, "text", "x")
    end

    test "a date compares as a date, on equality as well as on a range" do
      assert Filters.matches?(
               %{key: "a", op: :eq, type: :date, value: ~D[2026-01-01]},
               "date",
               "2026-01-01"
             )

      refute Filters.matches?(
               %{key: "a", op: :ne, type: :date, value: ~D[2026-01-01]},
               "date",
               "2026-01-01"
             )

      assert Filters.matches?(
               %{key: "a", op: :gt, type: :date, value: ~D[2026-01-01]},
               "date",
               "2026-06-01"
             )
    end

    test "a number compares numerically, as a numeric column does" do
      assert Filters.matches?(%{key: "a", op: :eq, type: :number, value: 1}, "number", 1.0)
      assert Filters.matches?(%{key: "a", op: :eq, type: :number, value: 1.0}, "number", 1)
    end

    test "a date that is not a date has no column" do
      assert Filters.column("date", "not a date", :date) == :absent
      assert Filters.column("date", "2026-13-01", :date) == :absent
    end

    test "the number and boolean columns are generated only for their types" do
      assert Filters.column("number", 3, :number) == {:ok, 3}
      assert Filters.column("scale", 3, :number) == {:ok, 3}
      assert Filters.column("text", 3, :number) == :absent

      assert Filters.column("boolean", true, :boolean) == {:ok, true}
      assert Filters.column("consent", true, :boolean) == {:ok, true}
      assert Filters.column("text", true, :boolean) == :absent

      # Any string answer has a `value_text`, whatever its type.
      assert Filters.column("select_one", "red", :text) == {:ok, "red"}
    end
  end

  describe "scope/2" do
    test "a grant's scope is encoded once, so equality is over bytes" do
      {:ok, bytes} = Scope.encode(%{"tenant" => "acme"})

      assert Filters.scope(grant!(scope: %{"tenant" => "acme"}), []) == {:ok, {:is, bytes}}
    end

    test "a scoped grant refuses every widening, including a matching one" do
      grant = grant!(scope: %{"tenant" => "acme"})

      for given <- [[scope: :any], [scope: nil], [scope: %{"tenant" => "acme"}]] do
        assert {:error, [scope: {message, []}]} = Filters.scope(grant, given)
        assert message =~ "is fixed by the grant"
      end
    end

    test "an unscoped grant reads no scope, one scope, or every scope" do
      grant = grant!()

      assert Filters.scope(grant, []) == {:ok, {:is, nil}}
      assert Filters.scope(grant, scope: nil) == {:ok, {:is, nil}}
      assert Filters.scope(grant, scope: :any) == {:ok, :any}

      {:ok, bytes} = Scope.encode(%{"tenant" => "other"})
      assert Filters.scope(grant, scope: %{"tenant" => "other"}) == {:ok, {:is, bytes}}
    end

    test "a scope that is not data is a validation error rather than an exception" do
      assert {:error, [scope: _]} = Filters.scope(grant!(), scope: %{"pid" => self()})
      assert {:error, [scope: _]} = Filters.scope(grant!(), scope: "acme")
      assert {:error, [scope: _]} = Filters.scope(grant!(), scope: 3)
    end
  end

  describe "permitted/1" do
    test "each read accepts what can mean something for it" do
      assert :keys not in Filters.permitted(:submissions)
      assert :keys in Filters.permitted(:answers)
      assert :keys in Filters.permitted(:tally)

      assert :limit in Filters.permitted(:submissions)
      assert :limit not in Filters.permitted(:tally)
      assert :after not in Filters.permitted(:tally)
    end

    test "every read accepts every column" do
      for read <- Filters.reads() do
        for column <- [
              :version,
              :submitted_from,
              :submitted_until,
              :state,
              :subject_ref,
              :scope,
              :answers,
              :include
            ] do
          assert column in Filters.permitted(read)
        end
      end
    end

    test "a read the library does not know has no clause" do
      assert_raise FunctionClauseError, fn -> Filters.permitted(:everything) end
      assert_raise FunctionClauseError, fn -> Filters.new("intake", [], grant!(), :everything) end
    end
  end
end
