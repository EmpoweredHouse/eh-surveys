defmodule EhSurveys.Store.ScopeTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Store.Scope

  doctest Scope

  describe "a scope that is data" do
    test "round-trips, whatever shape the host chose" do
      for scope <- [
            %{},
            %{"tenant" => "acme"},
            %{"site" => 3, "ratio" => 0.5, "live" => true, "note" => nil},
            %{tenant: :acme},
            %{"path" => ["a", "b"], "pair" => {1, 2}},
            %{"nested" => %{"deep" => %{"deeper" => [1, 2, 3]}}}
          ] do
        assert {:ok, bytes} = Scope.encode(scope)
        assert String.starts_with?(bytes, Scope.tag())
        assert Scope.decode(bytes) == {:ok, scope}
      end
    end

    test "encodes two equal maps to identical bytes, whatever order they were built in" do
      one = %{"a" => 1} |> Map.put("b", 2) |> Map.put("c", 3)
      other = %{"c" => 3} |> Map.put("b", 2) |> Map.put("a", 1)

      assert Scope.encode(one) == Scope.encode(other)
    end

    test "carries an improper list rather than raising on one" do
      assert {:ok, bytes} = Scope.encode(%{"odd" => [1 | 2]})
      assert Scope.decode(bytes) == {:ok, %{"odd" => [1 | 2]}}
    end

    test "is absent as nil, in both directions" do
      assert Scope.encode(nil) == {:ok, nil}
      assert Scope.decode(nil) == {:ok, nil}
    end
  end

  describe "a scope that is not data" do
    test "is refused, named by what it carries" do
      assert Scope.encode(%{"who" => self()}) ==
               {:error, {"scope carries %{term}, which is not data", [term: :pid]}}

      assert Scope.encode(%{"ref" => make_ref()}) ==
               {:error, {"scope carries %{term}, which is not data", [term: :reference]}}

      assert Scope.encode(%{"fun" => fn -> :ok end}) ==
               {:error, {"scope carries %{term}, which is not data", [term: :function]}}

      # This virtual machine always has ports; borrowing one is cheaper and
      # more honest than opening another just to be refused.
      assert Scope.encode(%{"port" => hd(Port.list())}) ==
               {:error, {"scope carries %{term}, which is not data", [term: :port]}}

      # `is_binary/1` does not cover a bitstring that is not a whole number of
      # bytes, so this is the term an allow-list written in guards forgets.
      assert Scope.encode(%{"bits" => <<1::1>>}) ==
               {:error, {"scope carries %{term}, which is not data", [term: :bitstring]}}
    end

    test "is refused wherever it is buried" do
      assert {:error, {_message, [term: :pid]}} =
               Scope.encode(%{"deep" => %{"list" => [1, {:pair, self()}]}})

      assert {:error, {_message, [term: :pid]}} = Scope.encode(%{self() => "as a key"})
    end

    test "is refused when it is not a map at all" do
      assert Scope.encode("tenant") == {:error, {"scope must be a map, or absent", []}}
      assert Scope.encode(tenant: "acme") == {:error, {"scope must be a map, or absent", []}}
    end
  end

  describe "decoding something this version did not write" do
    test "refuses an unknown tag rather than guessing at the bytes" do
      assert {:error, {message, [tag: "ehs9"]}} =
               Scope.decode("ehs9" <> :erlang.term_to_binary(%{}))

      assert message =~ "known tag"
    end

    test "refuses a short binary without reading past its end" do
      assert {:error, {_message, [tag: "eh"]}} = Scope.decode("eh")
    end

    test "refuses bytes that are not a term" do
      assert {:error, {message, []}} = Scope.decode(Scope.tag() <> "not a term")
      assert message =~ "cannot safely read"
    end

    test "refuses a term that is not a map" do
      encoded = Scope.tag() <> :erlang.term_to_binary(["a", "list"], [:deterministic])

      assert Scope.decode(encoded) == {:error, {"a stored scope must decode to a map", []}}
    end

    test "refuses an atom this node has never loaded, rather than creating one" do
      # Built byte by byte rather than with `term_to_binary/1`, because writing
      # the atom in this file would create it and there would be nothing left
      # to refuse. `119` is SMALL_ATOM_UTF8_EXT and `116` is MAP_EXT.
      name = "zzz_scope_atom_" <> Integer.to_string(System.unique_integer([:positive]))

      unknown =
        <<131, 116, 0, 0, 0, 1, 109, 0, 0, 0, 3, "who", 119, byte_size(name), name::binary>>

      assert {:error, {message, []}} = Scope.decode(Scope.tag() <> unknown)
      assert message =~ "unknown atom"
    end

    test "refuses something that is not binary" do
      assert Scope.decode(:not_binary) == {:error, {"a stored scope is binary, or absent", []}}
    end
  end
end
