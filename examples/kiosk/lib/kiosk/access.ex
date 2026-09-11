defmodule Kiosk.Access do
  @moduledoc """
  The kiosk's authorisation, and the two things a `:signed` record needs.

  A kiosk in a waiting room has no login. What it has is an **operator** — the
  member of staff who set the device up and who is the host's identity process
  in person — and a device it is running on. `EhSurveys.Access.authorize/2` is
  handed the session's own context here, not a `Plug.Conn`, because this medium
  is a process rather than a request. The library never inspects either.

  ## `identity_method` is required at every level, including this one

  A library cannot supply an identity process, but it can refuse to let the
  field be forgotten. `"kiosk_operator"` is this example saying, in the record,
  *how* it believes it knows who signed: a member of staff watched them do it.
  That is a weak method honestly recorded, which is worth more than a strong
  one implied.

  ## `:signed` needs two things at once, and they arrive from different places

  `subject_ref` is on the **grant**, because attribution is supplied once, when
  the fill is opened. `signer_role` is supplied at **completion**, because it
  is the capacity the person acted in and that is not known until they sign.
  A definition at `:signed` refuses a record missing either.

  The `subject_ref` here is whatever the host's own records call the person —
  an opaque string the library never parses. `EhSurveys.Grant` is where that
  boundary is documented.
  """

  @behaviour EhSurveys.Access

  alias EhSurveys.Grant

  @doc """
  Answers for a session that names its operator and its subject.

  The context is `%{operator: ..., subject: ...}`, which is this example's own
  shape and not a library type — `context` is `term()` and reaches
  `authorize/2` unread.
  """
  @impl EhSurveys.Access
  def authorize(action, context) do
    case {action, context} do
      {{fill, _reference}, %{operator: operator, subject: subject}}
      when fill in [:open_draft, :continue_draft, :complete] and is_binary(operator) ->
        Grant.new(
          identity_method: "kiosk_operator",
          operator_ref: operator,
          subject_ref: subject
        )

      # The back office, which reads its own work back and may do nothing else.
      {{:read, _reference}, %{clerk: true}} ->
        Grant.new(identity_method: "staff_badge")

      # A kiosk fills forms in. It does not read other people's answers back,
      # export their evidence, correct records or author definitions — and it
      # refuses by allow-list, so an action added to `EhSurveys.Access` in a
      # later release is refused here on the day it is added.
      {_action, _context} ->
        {:error, :not_on_a_kiosk}
    end
  end

  @doc """
  A back-office context, which this example uses only to read its own work back.

  Separate from the kiosk's so that the kiosk's refusals stay refusals: a
  demonstration that reads a record through the device's own grant would be
  demonstrating something else.
  """
  @spec clerk() :: map()
  def clerk, do: %{clerk: true}
end
