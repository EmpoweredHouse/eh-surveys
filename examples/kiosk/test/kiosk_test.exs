defmodule KioskTest do
  @moduledoc """
  What `mix demo` does not walk, and the counterfactual it cannot show.

  The demo kills a session and watches the fill come back. That proves a
  resume works; on its own it does not prove **why**, because a resume that
  would have worked anyway proves nothing about where the draft lives. So the
  first test here runs the same fill with the state held only in a process and
  shows that it leaves no row to come back to.
  """
  use ExUnit.Case, async: false

  alias EhSurveys.Descriptor
  alias EhSurveys.Fill
  alias EhSurveys.Grant
  alias EhSurveys.Runner
  alias Kiosk.Session
  alias Kiosk.Sessions

  setup_all do
    Kiosk.Schema.install()
    {_definition, _warnings} = Kiosk.Form.publish(opts())
    :ok
  end

  setup context do
    device = "device_#{System.unique_integer([:positive])}"
    on_exit(fn -> Sessions.detach(device) end)
    Map.put(context, :device, device)
  end

  describe "where the draft lives" do
    test "a fill held only in a process leaves nothing to come back to", %{device: device} do
      # The same fill, driven through `EhSurveys.Runner` — which is pure, and
      # writes nothing anywhere. This is what a session that kept its state in
      # memory would have.
      {:ok, published} = published()
      {:ok, grant} = Grant.new(identity_method: "kiosk_operator", subject_ref: "someone")
      id = Kiosk.Ids.mint()

      {:ok, _descriptor, state} =
        Runner.start(published, grant, id: id, channel: Kiosk.Channel, ttl: {:hours, 2})

      {:ok, _descriptor, state} = Runner.outcome(state, "leaflet", :presented)
      {:ok, descriptor, _state} = Runner.answer(state, "understood", "true")

      assert Descriptor.asking(descriptor).key == "consent"

      # Two answers recorded, and no row anywhere. Nothing survives the process
      # holding `state`, and there is nothing for another one to resume from.
      assert Fill.descriptor(id, [{:device_ref, device} | opts()]) == {:error, :not_found}
    end

    test "the same fill through a session is a row after every move", %{device: device} do
      {:ok, _pid} = Sessions.attach(device, context())
      {:ok, draft_id} = Session.draft_id(device)

      {:ok, _descriptor} = Session.outcome(device, "leaflet", :presented)
      {:ok, _descriptor} = Session.answer(device, "understood", "true")

      # Read straight out of the store, with no session involved.
      assert {:ok, draft} = Fill.draft(draft_id, [{:device_ref, device} | opts()])
      assert Map.keys(draft.answers) == ["understood"]
      assert draft.outcomes["leaflet"] == :presented
    end

    test "a resumed session refuses a draft that is not there", %{device: device} do
      assert {:error, _reason} = Sessions.reattach(device, "no_such_draft", context())
    end
  end

  describe "the session" do
    test "is one per device and refuses a second", %{device: device} do
      {:ok, pid} = Sessions.attach(device, context())

      assert {:error, {:already_started, ^pid}} = Sessions.attach(device, context())
    end

    test "stops itself when nothing has happened for its idle time", %{device: device} do
      {:ok, pid} =
        DynamicSupervisor.start_child(
          Kiosk.Sessions,
          {Session, device_ref: device, context: context(), idle: 20}
        )

      reference = Process.monitor(pid)

      assert_receive {:DOWN, ^reference, :process, ^pid, :normal}, 2_000
      assert Kiosk.Registry.await_gone(device) == :ok
    end

    test "answers nothing for a device with no session", %{device: device} do
      assert Session.descriptor(device) == {:error, :no_session}
      assert Session.answer(device, "understood", "true") == {:error, :no_session}
    end

    test "detaching leaves the draft, which is the point of it being a row", %{device: device} do
      {:ok, _pid} = Sessions.attach(device, context())
      {:ok, draft_id} = Session.draft_id(device)
      :ok = Sessions.detach(device)

      assert Kiosk.Registry.whereis(device) == nil
      assert {:ok, _pid} = Sessions.attach(device, context())
      assert {:ok, _draft} = Fill.draft(draft_id, [{:device_ref, device} | opts()])
    end
  end

  describe "authorisation on a device" do
    test "a kiosk may fill and may not read, export, correct or author" do
      for action <- [:read, :export_evidence, :correct, :erase, :create_definition] do
        assert Kiosk.Access.authorize({action, "anything"}, context()) ==
                 {:error, :not_on_a_kiosk}
      end
    end

    test "a context with no operator is refused even for a fill" do
      assert Kiosk.Access.authorize({:open_draft, "treatment_consent"}, %{subject: "x"}) ==
               {:error, :not_on_a_kiosk}
    end

    test "the grant records how this host believes it knows who signed" do
      assert {:ok, grant} = Kiosk.Access.authorize({:open_draft, "treatment_consent"}, context())
      assert grant.identity_method == "kiosk_operator"
      assert grant.operator_ref == "counter_staff_4"
    end
  end

  describe "the channel" do
    test "declares that it can capture handwriting, which :signed needs" do
      capabilities = Kiosk.Channel.capabilities()

      assert capabilities.handwriting
      assert "signature" in capabilities.field_types
    end

    test "asks again rather than erring when a screen sends neither yes nor no" do
      question = Enum.find(Kiosk.Form.questions(), &(&1.key == "understood"))

      assert {:reprompt, {message, opts}} = Kiosk.Channel.normalize(question, "maybe")
      assert message =~ "yes or no"
      assert opts[:given] == "maybe"
    end

    test "does not normalise what a type already accepts" do
      question = Enum.find(Kiosk.Form.questions(), &(&1.key == "concerns"))

      assert Kiosk.Channel.normalize(question, "a sentence") == {:ok, "a sentence"}
    end
  end

  describe "the pad" do
    test "refuses pixels, because pixels bind a signature to one device" do
      assert {:error, errors} =
               Kiosk.Pad.capture(%{"strokes" => [[[0, 0], [10, 10]]], "w" => 640, "h" => 200})

      assert errors != []
    end

    test "refuses a payload that is not a capture at all" do
      assert {:error, _errors} = Kiosk.Pad.capture(%{"signature" => "scribble"})
    end

    test "reduces once, and the reduction is smaller than the pen" do
      strokes = [for(step <- 0..400, do: [step / 400, 0.5 + 0.2 * :math.sin(step / 40)])]

      {:ok, reduced} = Kiosk.Pad.capture(%{"strokes" => strokes, "w" => 640, "h" => 200})
      {:ok, captured} = EhSurveys.Ink.new(%{strokes: strokes, w: 640, h: 200})
      measured = Kiosk.Pad.reduction(captured, reduced)

      assert measured.after < measured.before
      assert measured.deviation <= Kiosk.Pad.epsilon()
    end

    test "reducing what is already reduced changes nothing, so a double pass is visible" do
      strokes = [for(step <- 0..400, do: [step / 400, 0.5 + 0.2 * :math.sin(step / 40)])]

      {:ok, once} = Kiosk.Pad.capture(%{"strokes" => strokes, "w" => 640, "h" => 200})
      {:ok, twice} = Kiosk.Pad.capture(%{"strokes" => once.strokes, "w" => 640, "h" => 200})

      assert once.strokes == twice.strokes
    end
  end

  defp published do
    EhSurveys.Postgres.Store.fetch_published_definition(Kiosk.Form.slug(), opts())
  end

  defp context, do: %{operator: "counter_staff_4", subject: "patient_ref_from_the_host"}

  defp opts do
    [
      store: EhSurveys.Postgres.Store,
      draft_store: EhSurveys.Postgres.Store,
      channel: Kiosk.Channel,
      context: context(),
      repo: Kiosk.Repo,
      prefix: Kiosk.Schema.prefix()
    ]
  end
end
