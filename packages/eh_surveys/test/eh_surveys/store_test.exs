defmodule EhSurveys.StoreTest do
  use ExUnit.Case, async: true

  alias EhSurveys.Store

  doctest Store

  describe "the documented outcomes" do
    test "are success, not found, conflict and validation" do
      assert Store.outcome?(:ok)
      assert Store.outcome?({:ok, :anything})
      assert Store.outcome?({:ok, :anything, []})
      assert Store.outcome?({:ok, :anything, [assurance: {"is lower", []}]})
      assert Store.outcome?({:error, :not_found})

      for reason <- [
            :content_differs,
            :stale,
            :published_definition,
            :sealed_record,
            :unpublished_definition,
            :missing_predecessor,
            :already_superseded
          ] do
        assert Store.outcome?({:error, {:conflict, reason}}), "#{reason} is a documented conflict"
      end

      assert Store.outcome?({:error, {:validation, [slug: {"must match %{pattern}", []}]}})
      assert Store.outcome?({:error, {:validation, [{"notes", {"is not text", []}}]}})
    end

    test "do not include a conflict nobody documented" do
      refute Store.outcome?({:error, {:conflict, :the_disk_is_full}})
    end

    test "do not include an empty or misshapen validation list" do
      refute Store.outcome?({:error, {:validation, []}})
      refute Store.outcome?({:error, {:validation, :slug}})
      refute Store.outcome?({:error, {:validation, [:slug]}})
      refute Store.outcome?({:error, {:validation, [{1, {"a message", []}}]}})
      refute Store.outcome?({:error, {:validation, [slug: {:not_a_message, []}]}})
      refute Store.outcome?({:error, {:validation, [slug: {"a message", %{}}]}})
    end

    test "do not include anything else a store might be tempted to return" do
      refute Store.outcome?(:error)
      refute Store.outcome?({:error, :timeout})
      refute Store.outcome?({:ok, :definition, :warnings})
      refute Store.outcome?(nil)
    end
  end

  describe "the behaviour itself" do
    test "declares every operation the conformance suite exercises" do
      callbacks = Store.behaviour_info(:callbacks)

      for expected <- [
            put_definition: 2,
            fetch_definition: 3,
            fetch_published_definition: 2,
            publish_definition: 3,
            delete_definition: 3,
            put_submission: 2,
            fetch_submission: 2,
            fetch_successor: 2,
            withdraw_submission: 2
          ] do
        assert expected in callbacks, "#{inspect(expected)} is missing from the behaviour"
      end
    end

    test "keeps drafts in their own behaviour, because a draft is not a record" do
      assert EhSurveys.DraftStore.behaviour_info(:callbacks) |> Enum.sort() ==
               [
                 delete_draft: 2,
                 delete_expired_drafts: 2,
                 fetch_draft: 2,
                 insert_draft: 2,
                 update_draft: 2
               ]
    end
  end
end
