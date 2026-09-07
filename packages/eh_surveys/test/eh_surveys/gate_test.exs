defmodule EhSurveys.GateTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Gate

  doctest Gate

  describe "the three gates" do
    test "are ordered, weakest first" do
      assert Gate.gates() == [:optional, :required, :blocking]
      ranks = Enum.map(Gate.gates(), &Gate.rank/1)
      assert ranks == Enum.sort(ranks)
      assert ranks == Enum.uniq(ranks)
    end

    test "gate?/1 admits nothing else" do
      for gate <- Gate.gates(), do: assert(Gate.gate?(gate))
      refute Gate.gate?(:mandatory)
      refute Gate.gate?("required")
      refute Gate.gate?(nil)
    end

    test "gate!/1 reads a gate off anything carrying one" do
      assert Gate.gate!(:required) == :required
      assert Gate.gate!(%{key: "consent", gate: :blocking}) == :blocking

      assert_raise ArgumentError, fn -> Gate.gate!(:mandatory) end
      assert_raise ArgumentError, fn -> Gate.gate!(%{key: "consent"}) end
      assert_raise ArgumentError, fn -> Gate.gate!(["blocking"]) end
    end
  end

  describe "what each gate means" do
    test "an answer is expected at required and above" do
      refute Gate.answer_expected?(:optional)
      assert Gate.answer_expected?(:required)
      assert Gate.answer_expected?(:blocking)
    end

    test "only blocking stops the fill" do
      refute Gate.blocking?(:optional)
      refute Gate.blocking?(:required)
      assert Gate.blocking?(:blocking)
    end
  end

  describe "permits_outcome?/2" do
    test "a blocking node refuses skipped and refused, per flow-v1 §6.2.3" do
      refute Gate.permits_outcome?(:blocking, :skipped)
      refute Gate.permits_outcome?(:blocking, :refused)
      assert Gate.permits_outcome?(:blocking, :answered)
      assert Gate.permits_outcome?(:blocking, :presented)
    end

    test "a required node records a refusal rather than losing it" do
      assert Gate.permits_outcome?(:required, :refused)
      assert Gate.permits_outcome?(:required, :skipped)
    end

    test "is total over every gate and outcome pair" do
      outcomes = [:answered, :skipped, :refused, :presented]

      pairs =
        for gate <- Gate.gates(), outcome <- outcomes do
          {gate, outcome, Gate.permits_outcome?(gate, outcome)}
        end

      assert length(pairs) == 12
      for {_gate, _outcome, answer} <- pairs, do: assert(is_boolean(answer))

      refused = for {gate, outcome, false} <- pairs, do: {gate, outcome}
      assert refused == [{:blocking, :skipped}, {:blocking, :refused}]
    end

    test "raises on an outcome outside the four" do
      assert_raise FunctionClauseError, fn -> Gate.permits_outcome?(:optional, :abandoned) end
    end
  end
end
