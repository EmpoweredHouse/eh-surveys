defmodule PlainTest do
  @moduledoc """
  What `mix demo` does not walk.

  The demo is the happy path and checks its own claims as it goes; these are
  the refusals, which a demo cannot show without printing an error and
  continuing as though nothing had happened.
  """
  use ExUnit.Case, async: true

  import ExUnit.CaptureIO

  alias EhSurveys.Definition
  alias EhSurveys.Descriptor
  alias EhSurveys.Grant
  alias EhSurveys.Runner

  describe "the demo" do
    test "runs, narrates and makes every check it claims" do
      checks = capture(fn -> Plain.run() end)

      assert length(checks) >= 13
      assert Enum.all?(checks, &is_binary/1)
    end

    test "prints the record it rendered" do
      output = capture_io(fn -> Plain.run() end)

      assert output =~ "<h1>visit_feedback v1</h1>"
      assert output =~ "What brought you here today?"
      assert output =~ "sha256:"
    end

    test "prints nothing outside latin1, because the gate greps its output" do
      output = capture_io(fn -> Plain.run() end)

      assert output == for(<<byte <- output>>, into: "", do: <<byte>>)
      assert Enum.all?(String.to_charlist(output), &(&1 < 128))
    end
  end

  describe "the form" do
    test "publishes at :plain and at :sealed, and is refused at :signed" do
      for level <- [:plain, :sealed] do
        {published, _warnings} = Plain.Form.published(level)
        assert published.status == :published
      end

      {:ok, draft} =
        Definition.new(
          slug: "visit_feedback",
          kind: :survey,
          assurance: :signed,
          signature_required: :none
        )

      draft = %{draft | questions: Plain.Form.questions(), entry: "reason"}

      assert {:error, errors} = Definition.publish(draft)
      assert Keyword.has_key?(errors, :assurance)
    end
  end

  describe "a transition that is not a legitimate move" do
    setup do
      {published, _warnings} = Plain.Form.published(:sealed)
      {:ok, grant} = Grant.new(identity_method: "anonymous_link")

      {:ok, _descriptor, state} =
        Runner.start(published, grant, channel: "web", ttl: {:hours, 1})

      %{state: state}
    end

    test "answering a question the route has not reached is an error", %{state: state} do
      assert {:error, errors} = Runner.answer(state, "comments", "too early")
      assert is_list(errors)
    end

    test "a value the field type refuses is a reprompt, and nothing moves", %{state: state} do
      assert {:reprompt, errors, descriptor, reprompted} =
               Runner.answer(state, "reason", "sailing")

      assert Descriptor.asking(descriptor).key == "reason"
      assert errors != []
      assert Runner.draft(reprompted).answers == Runner.draft(state).answers
      assert Runner.draft(reprompted).lock_version == Runner.draft(state).lock_version
    end

    test "completing before the terminal is refused, and names the question", %{state: state} do
      assert {:error, errors} = Runner.complete(state, id: "record_early")
      assert is_list(errors) and errors != []
    end
  end

  describe "the renderer" do
    test "escapes an answer that contains markup" do
      html = Plain.Render.html(EhSurveys.Evidence.of(record_answering("<script>x</script>")))

      refute html =~ "<script>"
      assert html =~ "&#60;script&#62;"
    end

    test "marks a skipped optional question rather than leaving it blank" do
      {published, _warnings} = Plain.Form.published(:sealed)
      {:ok, grant} = Grant.new(identity_method: "anonymous_link")

      {:ok, _descriptor, state} =
        Runner.start(published, grant, channel: "web", ttl: {:hours, 1})

      {:ok, _descriptor, state} = Runner.answer(state, "reason", "walk_in")
      {:ok, _descriptor, state} = Runner.answer(state, "would_return", true)
      {:ok, _descriptor, state} = Runner.outcome(state, "comments", :skipped)
      {:ok, record} = Runner.complete(state, id: "record_skipped")

      html = Plain.Render.html(EhSurveys.Evidence.of(record))

      assert html =~ "<dt>Anything you would change?</dt><dd><i>skipped</i></dd>"
    end

    # ADR 0016 retired the library's HTML renderer with the words "the renderer
    # is about twenty lines in an example". An estimate nobody measures stops
    # being true quietly, so this counts. Raising the ceiling is allowed and is
    # a correction to ADR 0016 rather than a change to a number in a test.
    test "is still about twenty lines" do
      lines =
        "lib/plain/render.ex"
        |> File.read!()
        |> String.split("\n")
        |> Enum.drop_while(&(not String.starts_with?(&1, "  @spec html")))
        |> Enum.reject(&(String.trim(&1) == ""))

      assert length(lines) <= 28, "the renderer is #{length(lines)} lines"
    end
  end

  defp record_answering(comment) do
    {published, _warnings} = Plain.Form.published(:sealed)
    {:ok, grant} = Grant.new(identity_method: "anonymous_link")

    {:ok, _descriptor, state} = Runner.start(published, grant, channel: "web", ttl: {:hours, 1})
    {:ok, _descriptor, state} = Runner.answer(state, "reason", "walk_in")
    {:ok, _descriptor, state} = Runner.answer(state, "would_return", true)
    {:ok, _descriptor, state} = Runner.answer(state, "comments", comment)
    {:ok, record} = Runner.complete(state, id: "record_markup")
    record
  end

  defp capture(fun) do
    {result, _output} = with_io(fun)
    result
  end
end
