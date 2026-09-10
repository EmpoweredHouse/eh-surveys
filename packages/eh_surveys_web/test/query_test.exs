defmodule EhSurveys.Web.QueryTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Store.Filters
  alias EhSurveys.Web.Query

  doctest Query

  describe "read/1" do
    test "an empty query string is no filters" do
      assert Query.read(%{}) == {:ok, []}
    end

    test "reads every parameter a read accepts" do
      assert {:ok, filters} =
               Query.read(%{
                 "version" => "2",
                 "submitted_from" => "2026-01-01T00:00:00Z",
                 "submitted_until" => "2026-02-01T00:00:00Z",
                 "state" => "withdrawn",
                 "subject_ref" => "u_3",
                 "include" => "superseded",
                 "keys" => "colour, age",
                 "limit" => "25"
               })

      assert filters[:version] == 2
      assert filters[:submitted_from] == ~U[2026-01-01 00:00:00Z]
      assert filters[:submitted_until] == ~U[2026-02-01 00:00:00Z]
      assert filters[:state] == :withdrawn
      assert filters[:subject_ref] == "u_3"
      assert filters[:include] == :superseded
      assert filters[:keys] == ["colour", "age"]
      assert filters[:limit] == 25
    end

    test "an empty value is an absent parameter, except for the subject" do
      # A client that renders its form fields into a query string sends empty
      # ones, and an empty version is not a request for version zero.
      assert Query.read(%{"version" => "", "state" => "", "keys" => "", "limit" => ""}) ==
               {:ok, []}

      # The subject is the exception, and it is the anonymous request: there is
      # no other way to ask for the records that carry no subject.
      assert Query.read(%{"subject_ref" => ""}) == {:ok, [subject_ref: nil]}
    end

    test "every parameter it does not know is named, not ignored" do
      assert {:error, errors} = Query.read(%{"scope" => "any", "order" => "desc"})

      assert Enum.map(errors, &elem(&1, 0)) == ["order", "scope"]

      for {_field, {message, values}} <- errors do
        assert message =~ "is not a filter"
        assert "limit" in values[:parameters]
      end
    end

    test "collects every reason at once" do
      assert {:error, errors} = Query.read(%{"version" => "one", "limit" => "none"})

      assert Enum.map(errors, &elem(&1, 0)) |> Enum.sort() == ["limit", "version"]
    end

    test "the state and the include are matched, never converted" do
      # This package creates no atom from a request: an unbounded atom table is
      # a way to bring a node down.
      assert {:error, [{"state", _reason}]} = Query.read(%{"state" => "pending"})
      assert {:error, [{"include", _reason}]} = Query.read(%{"include" => "everything"})
    end
  end

  describe "a condition" do
    test "is read from one parameter or from several" do
      assert Query.read(%{"answer" => "age:gte:number:18"}) ==
               {:ok, [answers: [{"age", :gte, 18}]]}

      assert Query.read(%{"answer" => ["age:gte:number:18", "agree:eq:boolean:false"]}) ==
               {:ok, [answers: [{"age", :gte, 18}, {"agree", :eq, false}]]}
    end

    test "names its type rather than leaving it to be guessed" do
      assert {:ok, [answers: [{"a", :eq, "18"}]]} = Query.read(%{"answer" => "a:eq:text:18"})
      assert {:ok, [answers: [{"a", :eq, 18}]]} = Query.read(%{"answer" => "a:eq:number:18"})
      assert {:ok, [answers: [{"a", :eq, 18.5}]]} = Query.read(%{"answer" => "a:eq:number:18.5"})
      assert {:ok, [answers: [{"a", :eq, true}]]} = Query.read(%{"answer" => "a:eq:boolean:true"})

      assert {:ok, [answers: [{"a", :lt, ~D[2026-01-01]}]]} =
               Query.read(%{"answer" => "a:lt:date:2026-01-01"})
    end

    test "keeps every colon in its value" do
      assert Query.read(%{"answer" => "report:eq:text:store://report/1.pdf"}) ==
               {:ok, [answers: [{"report", :eq, "store://report/1.pdf"}]]}
    end

    test "reads every operator the library has" do
      for op <- Filters.operators() do
        assert {:ok, [answers: [{"a", ^op, 1}]]} =
                 Query.read(%{"answer" => "a:#{op}:number:1"})
      end
    end

    test "is refused with what it read, and never guessed at" do
      for given <- [
            "age",
            "age:gte",
            "age:gte:number",
            "age:like:number:18",
            "age:gte:integer:18",
            "age:gte:number:old",
            "agree:eq:boolean:yes",
            "seen_on:lt:date:soon"
          ] do
        assert {:error, [{"answer", {message, values}}]} =
                 Query.read(%{"answer" => given}),
               "#{given} was accepted"

        assert message =~ "reads %{given}"
        assert values[:given] == given
      end
    end

    test "a condition that is not a string is refused" do
      assert {:error, [{"answer", {message, _values}}]} = Query.read(%{"answer" => %{"a" => "b"}})
      assert message =~ "a condition is a string"

      assert {:error, [{"answer", _reason}]} = Query.read(%{"answer" => [%{"a" => "b"}]})
    end
  end

  describe "a cursor" do
    test "is the three members a page's next returned" do
      assert Query.read(%{
               "after_submitted_at" => "2026-09-07T08:30:00.123456Z",
               "after_id" => "r_41"
             }) == {:ok, [after: %{submitted_at: ~U[2026-09-07 08:30:00.123456Z], id: "r_41"}]}

      assert Query.read(%{
               "after_submitted_at" => "2026-09-07T08:30:00.123456Z",
               "after_id" => "r_41",
               "after_question" => "colour"
             }) ==
               {:ok,
                [
                  after: %{
                    submitted_at: ~U[2026-09-07 08:30:00.123456Z],
                    id: "r_41",
                    question_key: "colour"
                  }
                ]}
    end

    test "half of one is a malformed request, not a page from the beginning" do
      for given <- [
            %{"after_id" => "r_41"},
            %{"after_submitted_at" => "2026-09-07T08:30:00Z"},
            %{"after_question" => "colour"},
            %{"after_id" => "r_41", "after_question" => "colour"},
            # An empty member is a missing one here, and nowhere else: read as
            # absent it would answer the first page to a request that asked for
            # the third, and a client looping on `next` would never leave it.
            %{"after_submitted_at" => "", "after_id" => "r_41"},
            %{"after_submitted_at" => "2026-09-07T08:30:00Z", "after_id" => ""}
          ] do
        assert {:error, [{"after_id", {message, _values}}]} = Query.read(given),
               "#{inspect(given)} was accepted"

        assert message =~ "both required by a cursor"
      end
    end

    test "a moment that is not a moment is refused" do
      assert {:error, [{"after_submitted_at", _reason}]} =
               Query.read(%{"after_submitted_at" => "yesterday", "after_id" => "r_41"})
    end
  end

  describe "parameters/0" do
    test "is every parameter, and there is no scope among them" do
      assert Enum.sort(Query.parameters()) == Query.parameters()
      refute "scope" in Query.parameters()

      for name <- ~w(version submitted_from submitted_until state subject_ref include keys limit
                     answer after_submitted_at after_id after_question) do
        assert name in Query.parameters()
      end
    end
  end
end
