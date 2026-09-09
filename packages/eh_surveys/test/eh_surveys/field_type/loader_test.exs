defmodule EhSurveys.FieldType.LoaderTest do
  use ExUnit.Case, async: true

  alias EhSurveys.FieldType
  alias EhSurveys.FieldType.Loader

  doctest Loader

  # A host-side field type, defined entirely here: a struct, a `defimpl`, and a
  # loader. No library configuration, no registry entry, nothing appended to a
  # list in `lib/`.
  defmodule Postcode do
    @moduledoc false
    defstruct country: "GB"
  end

  defimpl EhSurveys.FieldType, for: EhSurveys.FieldType.LoaderTest.Postcode do
    def name(_field), do: "postcode"
    def config(field), do: %{"country" => field.country}
    def solicits_answer?(_field), do: true
    def guard_operators(_field), do: %{eq: [:string], ne: [:string]}
    def options(_field), do: nil

    def cast(_field, value) when is_binary(value) and value != "", do: {:ok, value}
    def cast(_field, _raw), do: {:error, {"is not a postcode", []}}

    def canonical_value(_field, value), do: value
  end

  defmodule HostLoader do
    @moduledoc false
    @behaviour EhSurveys.FieldType.Loader

    alias EhSurveys.FieldType.LoaderTest.Postcode

    @impl true
    def from_row(%{"type" => "postcode", "config" => config}) do
      {:ok, %Postcode{country: Map.get(config, "country", "GB")}}
    end

    def from_row(%{"type" => "postcode"}), do: {:ok, %Postcode{}}
    def from_row(_row), do: :unknown
  end

  describe "the built-in types" do
    test "are the fifteen the specification names" do
      assert Loader.built_in() == [
               "attachment",
               "boolean",
               "consent",
               "date",
               "grid",
               "long_text",
               "number",
               "ranking",
               "scale",
               "select_many",
               "select_one",
               "signature",
               "statement",
               "text",
               "time"
             ]
    end

    test "each loads from a row and reports the name it was stored under" do
      config = %{
        "grid" => %{
          "rows" => [%{"value" => "a", "label" => "A"}],
          "columns" => [%{"value" => "y", "label" => "Y"}]
        },
        "ranking" => %{"options" => [%{"value" => "a", "label" => "A"}]},
        "select_many" => %{"options" => [%{"value" => "a", "label" => "A"}]},
        "select_one" => %{"options" => [%{"value" => "a", "label" => "A"}]}
      }

      for type <- Loader.built_in() do
        row = %{"type" => type, "config" => Map.get(config, type, %{})}

        assert {:ok, field} = Loader.load(row), "#{type} did not load"
        assert FieldType.name(field) == type
      end
    end

    test "solicits_value?/1 agrees with the protocol for every built-in type" do
      # The name-keyed answer exists because a flow graph works in names
      # (`EhSurveys.Flow.Node`), and two answers to one question drift unless
      # something asserts they do not. This is that something.
      config = %{
        "grid" => %{
          "rows" => [%{"value" => "a", "label" => "A"}],
          "columns" => [%{"value" => "y", "label" => "Y"}]
        },
        "ranking" => %{"options" => [%{"value" => "a", "label" => "A"}]},
        "select_many" => %{"options" => [%{"value" => "a", "label" => "A"}]},
        "select_one" => %{"options" => [%{"value" => "a", "label" => "A"}]}
      }

      for type <- Loader.built_in() do
        {:ok, field} = Loader.load(%{"type" => type, "config" => Map.get(config, type, %{})})

        assert Loader.solicits_value?(type) == FieldType.solicits_answer?(field),
               "#{type} disagrees with its own protocol implementation"
      end
    end

    test "a name this registry does not own is assumed to solicit a value" do
      assert Loader.solicits_value?("host_colour_picker")
    end

    test "a missing config is an empty one, not a failure" do
      assert Loader.load(%{"type" => "text"}) == {:ok, %FieldType.Text{}}
      assert Loader.load(%{"type" => "text", "config" => nil}) == {:ok, %FieldType.Text{}}
    end

    test "a malformed config fails with the type's own reason" do
      assert Loader.load(%{"type" => "select_one", "config" => %{}}) ==
               {:error, {"options must be a non-empty list", []}}
    end
  end

  describe "an unknown type" do
    test "names what it could not place" do
      assert Loader.load(%{"type" => "carrier_pigeon", "config" => %{}}) ==
               {:error, {"unknown field type %{type}", [type: "carrier_pigeon"]}}
    end

    test "a row that is not a stored field type says what one is" do
      assert {:error, {"a stored field type is %{shape}", _}} = Loader.load(%{"kind" => "text"})
      assert {:error, {"a stored field type is %{shape}", _}} = Loader.load(%{"type" => :text})
    end
  end

  defmodule ClaimingLoader do
    @moduledoc false
    @behaviour EhSurveys.FieldType.Loader

    @impl true
    def from_row(%{"type" => "postcode"}),
      do: {:error, {"postcode needs a %{key}", [key: "country"]}}

    def from_row(_row), do: :unknown
  end

  describe "a host type" do
    test "works through the protocol with no library configuration at all" do
      field = %Postcode{country: "PL"}

      assert FieldType.name(field) == "postcode"
      assert FieldType.cast(field, "SW1A 1AA") == {:ok, "SW1A 1AA"}
      assert FieldType.cast(field, 12) == {:error, {"is not a postcode", []}}
      assert FieldType.canonical_value(field, "SW1A 1AA") == "SW1A 1AA"
      assert FieldType.options(field) == nil
      assert FieldType.solicits_answer?(field)
    end

    test "loads from a row through the host's own loader" do
      row = %{"type" => "postcode", "config" => %{"country" => "PL"}}

      assert Loader.load(row, [HostLoader]) == {:ok, %Postcode{country: "PL"}}
      assert Loader.load(%{"type" => "postcode"}, [HostLoader]) == {:ok, %Postcode{country: "GB"}}
    end

    test "is asked only about names the built-ins do not claim" do
      # The host loader would answer for "text" if it were consulted; it is not,
      # because a stored record's type name must not depend on who reads it.
      assert Loader.load(%{"type" => "text", "config" => %{}}, [HostLoader]) ==
               {:ok, %FieldType.Text{}}
    end

    test "a loader that claims a name and refuses its config stops the chain" do
      # `:unknown` means "not my name". An error means "my name, bad config",
      # and the loader after it is not asked to guess.
      assert Loader.load(%{"type" => "postcode"}, [ClaimingLoader, HostLoader]) ==
               {:error, {"postcode needs a %{key}", [key: "country"]}}
    end

    test "an unknown name still fails after every loader has passed" do
      assert Loader.load(%{"type" => "carrier_pigeon"}, [HostLoader]) ==
               {:error, {"unknown field type %{type}", [type: "carrier_pigeon"]}}
    end
  end
end
