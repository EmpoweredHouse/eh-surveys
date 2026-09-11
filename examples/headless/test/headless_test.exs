defmodule HeadlessTest do
  @moduledoc """
  What `mix demo` does not walk: the refusals, and the two refusals that are
  the same HTTP status and different application situations.
  """
  use ExUnit.Case, async: false

  alias Headless.Client
  alias Headless.Form

  setup_all do
    Headless.Schema.install()
    {201, _body} = Client.post("/definitions", "author", Form.create())
    {200, _body} = Client.post("/definitions/#{Form.slug()}/1/publish", "author", %{})
    :ok
  end

  defp opened do
    {201, descriptor} = Client.post("/definitions/#{Form.slug()}/fills", "respondent", %{})
    descriptor["draft_id"]
  end

  describe "a reprompt and a validation error share a status and are told apart" do
    test "a value the field type refuses is a reprompt: ask the respondent again" do
      draft = opened()
      {200, _body} = answer(draft, "seen_today", true)

      assert {422, body} = answer(draft, "waited", 900)
      assert body["error"] == "reprompt"
    end

    test "a request that is not a legitimate move is a validation error: fix the request" do
      draft = opened()

      assert {422, body} = answer(draft, "waited", 10)
      assert body["error"] == "validation"
    end

    test "a reprompt writes nothing, so the next read is where it was" do
      draft = opened()
      {200, _body} = answer(draft, "seen_today", true)
      {422, _body} = answer(draft, "waited", 900)

      assert {200, descriptor} = Client.get("/fills/#{draft}", "respondent")
      assert Enum.map(descriptor["path"], & &1["question"]) == ["seen_today"]
    end
  end

  describe "the router's own refusals" do
    test "a body that is not JSON is 400" do
      draft = opened()
      url = String.to_charlist(Headless.Application.base_url() <> "/fills/#{draft}/answers")

      headers = [
        {~c"authorization", ~c"Bearer respondent"},
        {~c"accept", ~c"application/json"}
      ]

      {:ok, {{_version, status, _reason}, _headers, body}} =
        :httpc.request(:post, {url, headers, ~c"application/json", "{not json"}, [],
          body_format: :binary
        )

      assert {status, Jason.decode!(body)["error"]} == {400, "malformed_body"}
    end

    test "a route this router does not have is 404" do
      assert {404, body} = Client.get("/nothing/here", "clerk_north")
      assert body["error"] == "no_route"
    end

    # Two 404s, and they come from different modules. This one never reaches
    # the library: `Headless.Endpoint` forwards `/surveys` and answers the rest
    # itself, which is what "a router, not a server" means from the host's side.
    test "a path outside the forward is the host's 404, not the library's" do
      url = ~c"http://127.0.0.1:#{Headless.Application.port()}/elsewhere"

      {:ok, {{_version, status, _reason}, _headers, body}} =
        :httpc.request(:get, {url, []}, [], body_format: :binary)

      assert {status, Jason.decode!(body)["error"]} == {404, "no_route_in_this_example"}
    end

    test "a draft that does not exist is 404, and not a 500" do
      assert {404, body} = Client.get("/fills/no_such_draft", "respondent")
      assert body["error"] == "not_found"
    end
  end

  describe "authorisation fails closed" do
    test "an unrecognised token is refused everything" do
      assert {403, _body} = Client.get("/definitions/#{Form.slug()}/submissions", "guest")
      assert {403, _body} = Client.post("/definitions/#{Form.slug()}/fills", "guest", %{})
    end

    test "a clerk may read and may not author" do
      assert {403, _body} = Client.post("/definitions", "clerk_north", Form.create())
    end

    test "a respondent may not correct a record" do
      assert {403, _body} =
               Client.post("/submissions/anything/corrections", "respondent", %{
                 "draft_id" => "x",
                 "reason" => "y"
               })
    end

    test "each branch reads only its own records" do
      draft = opened()
      {200, _body} = answer(draft, "seen_today", false)
      {200, _body} = answer(draft, "rebook", false)
      {200, _body} = outcome(draft, "notes", "skipped")
      {201, %{"id" => id}} = Client.post("/fills/#{draft}/complete", "respondent", %{})

      assert {200, _body} = Client.get("/submissions/#{id}", "clerk_north")
      assert {404, _body} = Client.get("/submissions/#{id}", "clerk_south")
    end
  end

  describe "the identifiers" do
    test "are the host's, unguessable, and never repeat" do
      minted = for _each <- 1..500, do: Headless.Ids.mint()

      assert Enum.uniq(minted) == minted
      assert Enum.all?(minted, &(byte_size(&1) >= 20))
    end
  end

  defp answer(draft, question, value) do
    Client.post("/fills/#{draft}/answers", "respondent", %{
      "question" => question,
      "value" => value
    })
  end

  defp outcome(draft, question, outcome) do
    Client.post("/fills/#{draft}/outcomes", "respondent", %{
      "question" => question,
      "outcome" => outcome
    })
  end
end
