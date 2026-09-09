defmodule EhSurveys.ChannelTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Channel
  alias EhSurveys.Channel.Capabilities
  alias EhSurveys.ChatChannel
  alias EhSurveys.FieldType
  alias EhSurveys.Question
  alias EhSurveys.Store.Conformance.Fixtures

  doctest Channel
  doctest Capabilities

  defmodule NotACapability do
    @moduledoc false
    @behaviour Channel

    @impl Channel
    def capabilities, do: %{name: "sms"}

    @impl Channel
    def normalize(_question, raw), do: {:ok, raw}
  end

  defmodule Confused do
    @moduledoc false
    @behaviour Channel

    @impl Channel
    def capabilities do
      {:ok, capabilities} = Capabilities.new(name: "confused")
      capabilities
    end

    # A host adapter is ordinary host code, and one day it returns `nil` from a
    # `case` that missed a clause.
    @impl Channel
    def normalize(_question, _raw), do: nil
  end

  defp question(key, type, opts \\ []) do
    {:ok, question} =
      Question.new(%{
        key: key,
        label: Keyword.get(opts, :label, "A question"),
        gate: :optional,
        type: type
      })

    question
  end

  describe "recognising a channel" do
    test "a module that is not loaded, or does not implement it, is not one" do
      refute Channel.channel?(MyApp.NoSuchChannel)
      refute Channel.channel?(EhSurveys.Question)
      refute Channel.channel?(nil)
      refute Channel.channel?("chat")
      assert Channel.channel?(ChatChannel)
    end

    test "capabilities that are not capabilities are a refusal, not a pass" do
      assert {:error, [channel: {message, opts}]} = Channel.capabilities(NotACapability)
      assert message =~ "is not a"
      assert opts[:struct] == Capabilities
    end

    test "a module that is not a channel says what it is missing" do
      assert {:error, [channel: {message, opts}]} = Channel.capabilities(EhSurveys.Question)
      assert message =~ "does not implement"
      assert opts[:behaviour] == Channel
    end
  end

  describe "capabilities" do
    test "an unrestricted medium presents everything the library has" do
      {:ok, capabilities} = Capabilities.unrestricted("kiosk")

      for question <- Fixtures.definition().questions do
        assert Capabilities.presentable(capabilities, question) == :ok
      end
    end

    test "a name that is not an identifier is refused" do
      assert {:error, [name: _reason]} = Capabilities.new(name: "a text message")
      assert {:error, [name: _reason]} = Capabilities.new(name: nil)
    end

    test "field_types is :all or a non-empty list of names" do
      assert {:ok, _capabilities} = Capabilities.new(name: "sms", field_types: :all)
      assert {:ok, _capabilities} = Capabilities.new(name: "sms", field_types: ["boolean"])
      assert {:error, [field_types: _reason]} = Capabilities.new(name: "sms", field_types: [])

      assert {:error, [field_types: _reason]} =
               Capabilities.new(name: "sms", field_types: ["Not A Name"])

      assert {:error, [field_types: _reason]} =
               Capabilities.new(name: "sms", field_types: "boolean")
    end

    test "handwriting and option_limit are checked as data" do
      assert {:error, [handwriting: _reason]} = Capabilities.new(name: "sms", handwriting: "no")
      assert {:error, [option_limit: _reason]} = Capabilities.new(name: "sms", option_limit: 0)
      assert {:error, [option_limit: _reason]} = Capabilities.new(name: "sms", option_limit: "nine")
      assert {:ok, _capabilities} = Capabilities.new(name: "sms", option_limit: nil)
    end

    test "a type the medium does not list is refused, naming both" do
      {:ok, capabilities} = Capabilities.new(name: "sms", field_types: ["boolean"])

      assert {:error, [{"notes", {message, opts}}]} =
               Capabilities.presentable(capabilities, question("notes", %FieldType.Text{}))

      assert message =~ "cannot present"
      assert opts[:type] == "text"
      assert opts[:channel] == "sms"
    end

    test "handwriting is separate from the type list, so a signature can be shown and not captured" do
      {:ok, capabilities} =
        Capabilities.new(name: "sms", field_types: ["signature"], handwriting: false)

      assert {:error, [{"sign", {message, _opts}}]} =
               Capabilities.presentable(capabilities, question("sign", %FieldType.Signature{}))

      assert message =~ "cannot capture handwriting"
    end

    test "an option ceiling is a physical limit, and counts what is offered" do
      {:ok, capabilities} = Capabilities.new(name: "sms", option_limit: 2)

      three =
        question("colour", %FieldType.SelectOne{
          options: [
            %FieldType.Option{value: "red", label: "Red"},
            %FieldType.Option{value: "blue", label: "Blue"},
            %FieldType.Option{value: "green", label: "Green"}
          ]
        })

      assert {:error, [{"colour", {message, opts}}]} =
               Capabilities.presentable(capabilities, three)

      assert message =~ "presents at most"
      assert opts[:given] == 3
      assert opts[:limit] == 2

      # A type with no options is unaffected by a ceiling on them.
      assert Capabilities.presentable(capabilities, question("notes", %FieldType.Text{})) == :ok
    end

    test "every reason a question cannot be shown is reported at once" do
      {:ok, capabilities} =
        Capabilities.new(name: "sms", field_types: ["boolean"], handwriting: false, option_limit: 1)

      assert {:error, errors} =
               Capabilities.presentable(capabilities, question("sign", %FieldType.Signature{}))

      assert length(errors) == 2
    end

    test "presentable/2 over a definition reports every question that cannot be shown" do
      capabilities = ChatChannel.capabilities()

      assert {:error, errors} =
               Channel.presentable(capabilities, Fixtures.definition().questions)

      keys = errors |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

      assert "sign" in keys
      assert "times" in keys
      refute "consent" in keys
    end

    test "built_in_types/0 is the loader's list, for a medium declaring a subset" do
      assert Capabilities.built_in_types() == EhSurveys.FieldType.Loader.built_in()
    end
  end

  describe "normalising" do
    test "no channel module hands the value through unchanged" do
      assert Channel.normalize(nil, question("agree", %FieldType.Boolean{}), "yeah") ==
               {:ok, "yeah"}
    end

    test "a medium turns its own spellings into values the type accepts" do
      agree = question("agree", %FieldType.Boolean{})

      assert Channel.normalize(ChatChannel, agree, "Yes") == {:ok, true}
      assert Channel.normalize(ChatChannel, agree, " nope ") == {:ok, false}
    end

    test "a reply that is neither an answer nor an error asks again" do
      agree = question("agree", %FieldType.Boolean{})

      assert {:reprompt, {message, opts}} = Channel.normalize(ChatChannel, agree, "maybe")
      assert message == "reply %{options}"
      assert opts[:options] == "YES or NO"
    end

    test "an option is named by its label, which is what a person types" do
      colour =
        question("colour", %FieldType.SelectOne{
          options: [
            %FieldType.Option{value: "north_site", label: "North"},
            %FieldType.Option{value: "south_site", label: "South"}
          ]
        })

      assert Channel.normalize(ChatChannel, colour, "north") == {:ok, "north_site"}
      assert {:reprompt, _reason} = Channel.normalize(ChatChannel, colour, "east")
    end

    test "a free-text answer keeps the case it was typed in" do
      name = question("name", %FieldType.Text{})

      assert Channel.normalize(ChatChannel, name, "Ada Lovelace") == {:ok, "Ada Lovelace"}
    end

    test "an answer that is not an outcome of the callback is refused, not read as a yes" do
      agree = question("agree", %FieldType.Boolean{})

      assert {:error, [channel: {message, opts}]} = Channel.normalize(Confused, agree, "yes")
      assert message =~ "is not an outcome of"
      assert opts[:callback] == "normalize/2"
    end
  end

  describe "rendering" do
    test "is optional, and the library never calls it" do
      Code.ensure_loaded!(ChatChannel)

      assert function_exported?(ChatChannel, :render, 2)

      assert ChatChannel.render(
               %EhSurveys.Descriptor{
                 definition: %{slug: "form", version: 1},
                 channel: "chat",
                 status: :complete,
                 questions: [],
                 path: [],
                 errors: %{},
                 progress: %{questions: 0, recorded: 0, answered: 0, fraction: 0.0},
                 actions: [%{action: :complete}]
               },
               []
             ) == "Thank you."

      # Nothing in the library calls it: a channel that does not implement it is
      # a perfectly ordinary channel, and every fill in this suite runs through
      # `"kiosk"`, which is a name and has no module at all.
      refute :render in Enum.map(EhSurveys.Runner.__info__(:functions), &elem(&1, 0))
    end
  end
end
