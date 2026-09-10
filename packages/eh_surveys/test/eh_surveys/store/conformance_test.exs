# Four stores that each break the contract in one way, so the suite's own
# failure paths are exercised. A conformance suite nothing can fail is worse
# than none: it reports every store as conforming.
defmodule EhSurveys.Store.ConformanceTest.Undocumented do
  @moduledoc false
  def fetch_definition(_slug, _version, _opts), do: {:error, :timeout}
end

defmodule EhSurveys.Store.ConformanceTest.Permissive do
  @moduledoc false
  def fetch_definition(_slug, _version, _opts), do: {:ok, :whatever}
  def fetch_published_definition(_slug, _opts), do: {:ok, :whatever}
end

defmodule EhSurveys.Store.ConformanceTest.Empty do
  @moduledoc false
  def put_definition(_definition, _opts), do: {:error, :not_found}
end

defmodule EhSurveys.Store.ConformanceTest.Warningless do
  @moduledoc false
  alias EhSurveys.Store.Conformance.Fixtures

  def put_definition(definition, _opts), do: {:ok, definition}

  def publish_definition(_slug, _version, _opts) do
    {:ok, elem(EhSurveys.Definition.publish(Fixtures.definition()), 1)}
  end
end

defmodule EhSurveys.Store.ConformanceTest.Forgetful do
  @moduledoc false
  alias EhSurveys.Store.Conformance.Fixtures

  def put_definition(definition, _opts), do: {:ok, definition}
  def fetch_definition(_slug, _version, _opts), do: {:ok, Fixtures.definition(slug: "elsewhere")}
end

defmodule EhSurveys.Store.ConformanceTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Store.Conformance
  alias EhSurveys.Store.Conformance.Fixtures
  alias EhSurveys.Store.Conformance.HostLoader
  alias EhSurveys.Store.Conformance.HostType
  alias EhSurveys.Store.ConformanceTest.Empty
  alias EhSurveys.Store.ConformanceTest.Forgetful
  alias EhSurveys.Store.ConformanceTest.Permissive
  alias EhSurveys.Store.ConformanceTest.Undocumented
  alias EhSurveys.Store.ConformanceTest.Warningless

  doctest Fixtures

  describe "the suite" do
    test "runs one check per name, and every name is a check the module has" do
      names = Enum.map(Conformance.checks(), &elem(&1, 1))

      assert length(names) == length(Enum.uniq(names))
      assert length(names) > 30, "the suite is thinner than it was"

      descriptions = Enum.map(Conformance.checks(), &elem(&1, 0))
      assert Enum.all?(descriptions, &is_binary/1)
      assert length(descriptions) == length(Enum.uniq(descriptions))
    end
  end

  defp stores(module), do: %{store: module, drafts: module, invitations: module}

  # The suite's own failure paths. A conformance suite that cannot fail is
  # worse than none: it reports a store as conforming whatever the store does.
  describe "a store that does not conform" do
    test "fails when it answers with something undocumented" do
      assert_raise RuntimeError, ~r/not one of the documented outcomes/, fn ->
        Conformance.check!(:definition_absent, stores(Undocumented), %{})
      end
    end

    test "fails when it reports success where the contract says not found" do
      assert_raise RuntimeError, ~r/expected \{:error, :not_found\}/, fn ->
        Conformance.check!(:definition_absent, stores(Permissive), %{})
      end
    end

    test "fails when it reports not found where the contract expects a record" do
      assert_raise RuntimeError, ~r/expected success/, fn ->
        Conformance.check!(:definition_round_trip, stores(Empty), %{})
      end
    end

    test "fails when it reports two values where the contract expects warnings" do
      assert_raise RuntimeError, ~r/expected success with warnings/, fn ->
        Conformance.check!(:publish_freezes, stores(Warningless), %{})
      end
    end

    test "fails when it refuses in the wrong way" do
      assert_raise RuntimeError, ~r/expected a validation error/, fn ->
        Conformance.check!(:definition_already_published, stores(Empty), %{})
      end
    end

    test "fails when what it stored is not what it returns" do
      assert_raise RuntimeError, ~r/must return what the next read returns/, fn ->
        Conformance.check!(:definition_round_trip, stores(Forgetful), %{})
      end
    end
  end

  describe "the timestamp client the suite brings" do
    test "implements the behaviour, which is all publication asks of it" do
      assert EhSurveys.Timestamp.Client.implemented_by?(EhSurveys.Store.Conformance.Client)
    end

    test "refuses, because a store contract is about storing a token and not obtaining one" do
      assert EhSurveys.Store.Conformance.Client.request(<<0x30, 0x00>>, []) ==
               {:error, :not_requested}
    end
  end

  describe "the host field type the suite brings" do
    test "is loaded through the host loader and nothing in the library" do
      row = %{
        "type" => HostType.name(),
        "config" => %{
          "options" => [%{"value" => "north", "label" => "North"}],
          "allow_other" => true
        }
      }

      assert {:ok, type} = EhSurveys.FieldType.Loader.load(row, Fixtures.loaders())
      assert type.allow_other
      assert EhSurveys.FieldType.cast(type, "elsewhere") == {:ok, "elsewhere"}
    end

    test "refuses a choice it does not offer when other choices are not allowed" do
      {:ok, type} =
        HostType.from_config(%{"options" => [%{"value" => "north", "label" => "North"}]})

      assert EhSurveys.FieldType.cast(type, "south") == {:error, {"is not one of the options", []}}
      assert EhSurveys.FieldType.cast(type, 3) == {:error, {"is not one of the options", []}}
    end

    test "refuses a configuration it cannot read" do
      assert {:error, {message, _options}} =
               HostType.from_config(%{
                 "options" => [%{"value" => "north", "label" => "North"}],
                 "allow_other" => "yes"
               })

      assert message =~ "must be true or false"

      assert {:error, {message, []}} = HostType.from_config(%{})
      assert message =~ "non-empty list"
    end

    test "loads with no configuration at all through the loader's second clause" do
      assert {:error, _error} = HostLoader.from_row(%{"type" => HostType.name()})
      assert HostLoader.from_row(%{"type" => "boolean"}) == :unknown
      assert HostLoader.from_row(%{}) == :unknown
      assert HostLoader.option_keys("boolean") == :unknown
    end
  end

  describe "the fixtures" do
    test "use every built-in type and the host type exactly once" do
      definition = Fixtures.definition()

      names = Enum.map(definition.questions, &EhSurveys.Question.type_name/1)

      assert Enum.sort(names) ==
               Enum.sort(EhSurveys.FieldType.Loader.built_in() ++ [HostType.name()])
    end

    test "publish without an error, which is what makes them a fixture" do
      assert {:ok, _published, _warnings} =
               EhSurveys.Definition.publish(Fixtures.definition())
    end

    test "reach the declining terminal when consent is refused" do
      {:ok, published, _warnings} = EhSurveys.Definition.publish(Fixtures.definition())
      draft = Fixtures.draft(published, answers: %{"consent" => false})

      assert {:ok, traversal} = Fixtures.traverse(published, draft)
      assert traversal.terminal == "declined"
      assert Enum.map(traversal.path, & &1.question) == ["consent"]
    end
  end
end
