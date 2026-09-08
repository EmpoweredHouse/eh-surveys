defmodule EhSurveys.Conformance.CanonTest do
  @moduledoc """
  Executes every `canon-v1` vector in the shared corpus.

  Green since `M11`, and tagged `:canon` so that it runs in every `mix test`
  rather than only when somebody remembers to ask for it.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Conformance

  @moduletag :conformance
  @moduletag :canon

  vectors = Conformance.load("canon")

  test "the corpus is present and non-empty" do
    assert length(Conformance.load("canon")) > 0,
           "no canon vectors found under #{Conformance.root()}"
  end

  for vector <- vectors do
    @vector vector
    test "#{vector["id"]}: #{vector["description"]}" do
      Conformance.require!(EhSurveys.Canonical.V1, :encode, 1, "M11")

      # `kind` names the entry point, which is what the fixture format's two
      # kinds are for: a payload goes through the function that enforces §6, a
      # value through the one that encodes §3 and §4. Sending a payload to the
      # value entry point would test the encoding while skipping every
      # validation the payload vectors exist to exercise.
      {function, value} =
        case @vector["kind"] do
          "value" -> {:encode, @vector["input"]["value"]}
          "payload" -> {:encode_payload, @vector["input"]["payload"]}
        end

      case @vector["expect"] do
        %{"error" => true} = e ->
          # Any raised error conforms. `spec/vectors/README.md`: error codes are
          # deliberately not part of the contract, and a runner asserts failure
          # rather than a particular failure — so naming a class here would
          # make this runner disagree with the reference runner about whether an
          # implementation conforms.
          assert catch_error(apply(EhSurveys.Canonical.V1, function, [value]))

          _ = e["reason"]

        %{"bytes" => bytes, "sha256" => digest} ->
          encoded = apply(EhSurveys.Canonical.V1, function, [value])
          assert IO.iodata_to_binary(encoded) == bytes
          assert Base.encode16(:crypto.hash(:sha256, bytes), case: :lower) == digest
      end
    end
  end
end
