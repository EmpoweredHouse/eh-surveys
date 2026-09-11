defmodule Studio.Access do
  @moduledoc """
  Three roles in one application, and the refusals between them.

  This is the first example holding an author and a respondent in the same
  process. `examples/headless` splits its parties across bearer tokens a script
  chooses between, which proves the vocabulary; it does not prove that a
  running application keeps them apart, because nothing there is tempted to
  blur them. A studio is: the same person runs both screens while building a
  form, and the cheapest way to make that pleasant is one permissive context.

  So the two refusals are the point rather than the leftovers.

  **A respondent cannot reach the builder.** Filling a form is not authoring
  one, and a fill screen that could publish would make every published version
  reachable from a link handed to a member of the public.

  **An author cannot read a record back.** This is the one that surprises, and
  `examples/headless` records it too: the widest yes in the vocabulary is
  `{:export_evidence, id}`, and the party who *wrote* the definition does not
  have it — nor `{:read, id}`. Designing a form is not a reason to read the
  answers, and a host that conflated them would have built a survey tool whose
  author sees every respondent by default.

  ## Two surfaces hand over two different things, and only this file knows

  `context` reaching `EhSurveys.Access.authorize/2` is `term()` and the library
  never looks inside it. That matters here more than in the other examples,
  because this one has two surfaces: `EhSurveys.Web.Router` hands over the
  whole `Plug.Conn`, and a LiveView calling `EhSurveys.Fill` hands over a map
  it is holding in its socket.

  Both arrive here and `role/1` is the one function that knows the difference —
  four lines, in the host, where a host's identity arrangement belongs. The
  alternative was two `Access` implementations for one application, which is
  two places for one rule to drift.

  ## `:signed` needs two things, and they arrive from different places

  `subject_ref` is on the **grant**, supplied once when the fill opens.
  `signer_role` arrives at **completion**, because it is the capacity the
  person acted in and is not known until they have signed.
  """

  @behaviour EhSurveys.Access

  alias EhSurveys.Grant

  @doc """
  Answers for the three contexts this example makes, and refuses everything
  else.

  The last clause is an allow-list's closing refusal rather than a catch-all
  permit: an action added to `EhSurveys.Access` in a later release is refused
  here on the day it is added, rather than on the day somebody remembers this
  file.
  """
  @impl EhSurveys.Access
  def authorize(action, context) do
    case {action, role(context)} do
      # The back office builds forms. It reads nothing.
      {{authoring, _slug}, %{role: :author, who: who}}
      when authoring in [:create_definition, :edit_definition, :publish_definition] and
             is_binary(who) ->
        Grant.new(identity_method: "studio_login", operator_ref: who)

      # A respondent fills one in. It authors nothing and reads nothing back,
      # including its own answers once they are sealed.
      {{filling, _reference}, %{role: :respondent, subject: subject}}
      when filling in [:open_draft, :continue_draft, :complete] and is_binary(subject) ->
        Grant.new(identity_method: "studio_link", subject_ref: subject)

      # Whoever checks a record afterwards, which is a third party and not
      # either of the first two.
      {{reading, _reference}, %{role: :verifier, who: who}}
      when reading in [:read, :export_evidence] and is_binary(who) ->
        Grant.new(identity_method: "studio_login", operator_ref: who)

      {_action, _context} ->
        {:error, :not_permitted_in_this_studio}
    end
  end

  # The conn is what the router passes; the map is what a LiveView holds. A
  # conn with no role on it is a request through a pipeline that did not put
  # one there, and it refuses — the same way an unconfigured `Access` refuses,
  # and for the same reason.
  defp role(%Plug.Conn{} = conn), do: Map.get(conn.private, :studio_role, :none)
  defp role(%{role: _role} = context), do: context
  defp role(_other), do: :none

  @doc "The back office's context: builds definitions, reads nothing."
  @spec author() :: map()
  def author, do: %{role: :author, who: "forms_team"}

  @doc "A respondent's context, naming whoever the host's records call them."
  @spec respondent(String.t()) :: map()
  def respondent(subject), do: %{role: :respondent, subject: subject}

  @doc "The context that reads a record back and exports its evidence."
  @spec verifier() :: map()
  def verifier, do: %{role: :verifier, who: "records_office"}
end
