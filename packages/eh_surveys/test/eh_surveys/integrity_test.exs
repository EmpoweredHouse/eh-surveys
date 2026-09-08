defmodule EhSurveys.IntegrityTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Integrity

  doctest Integrity

  describe "digest/2" do
    test "is tagged from the first record, per §7.3 and §7.4" do
      tagged = Integrity.digest("canon-v1")

      assert {:ok, "sha256", hex} = Integrity.split(tagged)
      assert String.length(hex) == 64
      assert hex =~ ~r/^[0-9a-f]{64}$/

      # There is no function here that can produce an untagged digest, which is
      # the cheapest way to keep §7.4's promise: an untagged digest column
      # cannot be migrated once two algorithms are in use.
      refute Enum.any?(Integrity.__info__(:functions), fn {name, _arity} ->
               name in [:hash, :raw_digest, :hex]
             end)
    end

    test "agrees with a digest computed outside this library" do
      # The corpus README computes it with shasum; this is the same value.
      assert Integrity.digest("") ==
               "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    end

    test "takes iodata, and flattening changes nothing" do
      assert Integrity.digest(["can", ["on", ["-v1"]]]) == Integrity.digest("canon-v1")
    end

    test "refuses an algorithm this version does not write" do
      assert_raise ArgumentError, ~r/§7\.2/, fn -> Integrity.digest("x", "md5") end
    end
  end

  describe "verify/2" do
    test "is true only for the bytes that produced the digest" do
      tagged = Integrity.digest("the record")

      assert Integrity.verify("the record", tagged)
      refute Integrity.verify("the recorD", tagged)
      refute Integrity.verify("the record ", tagged)
      refute Integrity.verify("", tagged)
    end

    test "reads the algorithm from the tag, per §8.1" do
      tagged = Integrity.digest("the record", "sha256")
      assert Integrity.verify("the record", tagged)
    end

    test "answers false rather than raising on anything it cannot compute" do
      # A verification function that raised would turn "this record cannot be
      # checked" into an outage on a page that was only trying to show it.
      for tagged <- ["md5:deadbeef", "sha256", "", ":", "sha256:", nil, 42, %{}] do
        refute Integrity.verify("the record", tagged), inspect(tagged)
      end
    end

    test "a digest of the right shape but the wrong value is false" do
      refute Integrity.verify("the record", "sha256:" <> String.duplicate("0", 64))
    end
  end

  describe "split/1" do
    test "separates the halves, and refuses anything that is not tagged" do
      assert Integrity.split("sha256:abc") == {:ok, "sha256", "abc"}
      assert Integrity.split("sha256:abc:def") == {:ok, "sha256", "abc:def"}
      assert Integrity.split("sha256") == :error
      assert Integrity.split("sha256:") == :error
      assert Integrity.split(":abc") == :error
      assert Integrity.split(nil) == :error
    end
  end

  describe "algorithms" do
    test "this version writes sha256, and can verify everything it writes" do
      assert Integrity.algorithm() == "sha256"
      assert Integrity.algorithm() in Integrity.algorithms()

      for algorithm <- Integrity.algorithms() do
        tagged = Integrity.digest("x", algorithm)
        assert Integrity.verify("x", tagged)
      end
    end
  end
end
