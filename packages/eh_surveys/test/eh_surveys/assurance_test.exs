defmodule EhSurveys.AssuranceTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Assurance

  doctest Assurance

  describe "the ladder" do
    test "has five levels, weakest first" do
      assert Assurance.levels() == [:plain, :sealed, :signed, :timestamped, :qualified]
    end

    test "ranks strictly increase along it" do
      ranks = Enum.map(Assurance.levels(), &Assurance.rank/1)
      assert ranks == Enum.sort(ranks)
      assert ranks == Enum.uniq(ranks)
    end

    test "level?/1 admits nothing else" do
      for level <- Assurance.levels(), do: assert(Assurance.level?(level))
      refute Assurance.level?(:notarised)
      refute Assurance.level?("sealed")
      refute Assurance.level?(nil)
    end

    test "level!/1 reads a level off anything carrying one" do
      assert Assurance.level!(:sealed) == :sealed
      assert Assurance.level!(%{assurance: :signed}) == :signed

      assert_raise ArgumentError, fn -> Assurance.level!(:notarised) end
      assert_raise ArgumentError, fn -> Assurance.level!(%{level: :signed}) end
      assert_raise ArgumentError, fn -> Assurance.level!("signed") end
    end
  end

  describe "satisfies?/2" do
    test "is total over every pair of levels" do
      pairs =
        for provided <- Assurance.levels(),
            required <- Assurance.levels(),
            do: {provided, required, Assurance.satisfies?(provided, required)}

      assert length(pairs) == 25

      for {provided, required, answer} <- pairs do
        assert is_boolean(answer)

        assert answer == Assurance.rank(provided) >= Assurance.rank(required),
               "#{provided} vs #{required} disagrees with the ladder"
      end
    end

    test "every level satisfies itself and everything weaker" do
      for level <- Assurance.levels() do
        assert Assurance.satisfies?(level, level)

        for weaker <- Assurance.levels(), Assurance.rank(weaker) < Assurance.rank(level) do
          assert Assurance.satisfies?(level, weaker)
          refute Assurance.satisfies?(weaker, level)
        end
      end
    end

    test "the weakest level satisfies only a plain requirement" do
      assert Assurance.satisfies?(:plain, :plain)
      refute Assurance.satisfies?(:plain, :sealed)
    end
  end

  describe "compare/2" do
    test "orders the ladder" do
      assert Assurance.compare(:plain, :sealed) == :lt
      assert Assurance.compare(:qualified, :timestamped) == :gt
      assert Assurance.compare(:signed, :signed) == :eq
    end
  end

  describe "cost_profile/1" do
    test "the free levels need no service and no configuration" do
      for level <- [:plain, :sealed, :signed] do
        assert Assurance.cost_profile(level) == %{
                 external_service: :none,
                 cost_per_document: :zero,
                 config_keys: []
               }

        assert Assurance.free?(level)
      end
    end

    test "the paid levels name their service and their configuration key" do
      assert Assurance.cost_profile(:timestamped) == %{
               external_service: :timestamp_authority,
               cost_per_document: :non_zero,
               config_keys: [:timestamp_client]
             }

      assert Assurance.cost_profile(:qualified) == %{
               external_service: :trust_provider,
               cost_per_document: :non_zero,
               config_keys: [:qualified_signer]
             }

      refute Assurance.free?(:timestamped)
      refute Assurance.free?(:qualified)
    end

    test "every config key a level names is a key the library reads" do
      for level <- Assurance.levels(),
          key <- Assurance.cost_profile(level).config_keys do
        assert key in EhSurveys.Config.keys()
      end
    end

    test "highest_free/0 is the strongest level that costs nothing" do
      assert Assurance.highest_free() == :signed
      assert Assurance.free?(Assurance.highest_free())

      for level <- Assurance.levels(),
          Assurance.rank(level) > Assurance.rank(Assurance.highest_free()) do
        refute Assurance.free?(level)
      end
    end

    test "raises rather than defaulting on an unknown level" do
      assert_raise ArgumentError, fn -> Assurance.cost_profile(:notarised) end
    end
  end

  describe "below_current/2" do
    test "finds records sealed below the level their definition now declares" do
      {:ok, draft} =
        EhSurveys.TestDefinition.new_signed(
          slug: "intake",
          kind: :consent,
          assurance: :signed,
          signature_required: :electronic
        )

      {:ok, definition, []} = EhSurveys.Definition.publish(draft)

      records = [
        %{id: 1, assurance: :plain},
        %{id: 2, assurance: :sealed},
        %{id: 3, assurance: :signed},
        %{id: 4, assurance: :timestamped}
      ]

      assert Assurance.below_current(definition, records) == [
               %{id: 1, assurance: :plain},
               %{id: 2, assurance: :sealed}
             ]
    end

    test "takes a bare level too, and keeps the order given" do
      records = [%{id: 1, assurance: :qualified}, %{id: 2, assurance: :plain}]
      assert Assurance.below_current(:sealed, records) == [%{id: 2, assurance: :plain}]
    end

    test "is empty when nothing is behind" do
      assert Assurance.below_current(:plain, [%{assurance: :plain}, %{assurance: :qualified}]) ==
               []

      assert Assurance.below_current(:qualified, []) == []
    end

    test "raises on a record with no level rather than assuming one" do
      assert_raise ArgumentError, fn -> Assurance.below_current(:sealed, [%{id: 1}]) end
    end
  end

  # `M45`, and `/code-review` made it an allow-list rather than "not
  # `:qualified`". The direction is the point: a rung added later must be
  # refused at publication until somebody names it produced, because the defect
  # this milestone closed was a level publishing that nothing had opted in.
  describe "produced?/1" do
    test "every level answers, and only the top rung is unproduced" do
      produced = Enum.filter(EhSurveys.Assurance.levels(), &EhSurveys.Assurance.produced?/1)

      assert produced == [:plain, :sealed, :signed, :timestamped]
      refute EhSurveys.Assurance.produced?(:qualified)
    end

    test "it is a separate question from free?/1" do
      # `:timestamped` costs money and is still produced; the two predicates
      # would agree if either were a rename of the other.
      assert EhSurveys.Assurance.produced?(:timestamped)
      refute EhSurveys.Assurance.free?(:timestamped)
    end

    test "a term that is not a level raises rather than answering true" do
      assert_raise ArgumentError, fn -> EhSurveys.Assurance.produced?(:notarised) end
    end
  end
end
