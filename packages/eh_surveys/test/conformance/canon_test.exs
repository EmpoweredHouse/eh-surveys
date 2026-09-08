defmodule EhSurveys.Conformance.CanonTest do
  @moduledoc """
  Executes every `canon-v1` vector in the shared corpus.

  Red until `M11`. See `EhSurveys.Conformance.require!/4`.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Conformance

  @moduletag :conformance

  vectors = Conformance.load("canon")

  test "the corpus is present and non-empty" do
    assert length(Conformance.load("canon")) > 0,
           "no canon vectors found under #{Conformance.root()}"
  end

  for vector <- vectors do
    @vector vector
    test "#{vector["id"]}: #{vector["description"]}" do
      Conformance.require!(EhSurveys.Canonical.V1, :encode, 1, "M11")

      value =
        case @vector["kind"] do
          "value" -> @vector["input"]["value"]
          "payload" -> @vector["input"]["payload"]
        end

      case @vector["expect"] do
        %{"error" => true} = e ->
          # Any raised error conforms. `spec/vectors/README.md`: error codes are
          # deliberately not part of the contract, and a runner asserts failure
          # rather than a particular failure — so naming a class here would
          # make this runner disagree with the reference runner about whether an
          # implementation conforms.
          assert catch_error(apply(EhSurveys.Canonical.V1, :encode, [value]))

          _ = e["reason"]

        %{"bytes" => bytes, "sha256" => digest} ->
          encoded = apply(EhSurveys.Canonical.V1, :encode, [value])
          assert IO.iodata_to_binary(encoded) == bytes
          assert Base.encode16(:crypto.hash(:sha256, bytes), case: :lower) == digest
      end
    end
  end
end
