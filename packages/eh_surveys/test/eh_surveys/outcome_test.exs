defmodule EhSurveys.OutcomeTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Gate
  alias EhSurveys.Outcome

  doctest Outcome

  test "there are four, and they are the four the specification names" do
    assert Outcome.outcomes() == [:answered, :skipped, :refused, :presented]
  end

  test "outcome?/1 admits nothing else" do
    for outcome <- Outcome.outcomes(), do: assert(Outcome.outcome?(outcome))

    for term <- [:abandoned, :answered_late, "skipped", nil] do
      refute Outcome.outcome?(term), inspect(term)
    end
  end

  test "only :answered carries a value, per canon-v1 §6.4.2 and §6.4.3" do
    assert Outcome.carries_value?(:answered)

    for outcome <- [:skipped, :refused, :presented] do
      refute Outcome.carries_value?(outcome)
    end
  end

  test "carries_value?/1 refuses a term that is not an outcome" do
    assert_raise FunctionClauseError, fn -> Outcome.carries_value?(:abandoned) end
  end

  test "the gate reads its vocabulary from here rather than keeping a copy" do
    # `Gate.permits_outcome?/2` accepts exactly these four and nothing else, so
    # the two modules cannot drift apart.
    for outcome <- Outcome.outcomes() do
      assert is_boolean(Gate.permits_outcome?(:optional, outcome))
    end

    assert_raise FunctionClauseError, fn -> Gate.permits_outcome?(:optional, :abandoned) end
  end
end
