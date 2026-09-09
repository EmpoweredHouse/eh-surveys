defmodule EhSurveys.Access.Public do
  @moduledoc """
  Anybody may fill in the form. Nobody may read what anybody filled in.

  A public survey is a real thing — a feedback link, a sign-up sheet, an
  anonymous questionnaire — and it needs an adapter, because the alternative is
  every host writing the same six lines. What it must not be is a shortcut past
  authorisation, so this adapter is narrower than its name suggests and the
  narrowing is the point.

  ## What it grants

  `:open_draft`, `:continue_draft` and `:complete` — the three actions of
  filling something in. The grant is anonymous: no subject, no operator, an
  `identity_method` of `"public"`, no scope, and no limit on how many responses
  arrive.

  ## What it refuses, and why that is not an oversight

  Everything else, which is `:correct`, `:read`, `:export_evidence`, `:erase`
  and the three authoring actions — `:create_definition`, `:edit_definition`
  and `:publish_definition`. Public **filling in** is a product decision a host
  makes all the time; public **reading of everybody else's answers**, public
  export of evidence bundles, public erasure of somebody's record, and a public
  form builder are different decisions that nobody makes by configuring
  something called `Public`. Granting them here would be a permissive default
  wearing a name that hides it, which is the one thing an authorisation
  component may never do.

  It refuses by allow-list rather than by deny-list, so an action added to
  `EhSurveys.Access` in a later release is refused here on the day it is added
  and not on the day somebody remembers this file. `:erase` is the first
  action to have arrived that way, and this paragraph was not what made it
  refused (ADR 0023).

  A host that genuinely wants public reads writes its own adapter. It is a
  module, a `@behaviour` and a `case`, and it is then a decision somebody made
  on purpose and can find in a diff.

  ## The draft id is the whole of the security

  `:continue_draft` has to be granted or a public fill cannot survive a
  refreshed page. With no authentication, the draft's identifier is the only
  thing between one respondent and another's half-finished answers — so a host
  using this adapter **must mint unguessable draft ids**. Sequential ids and a
  public form are an enumeration of everybody's answers.

  Anonymity also settles which definitions this can be used for: an anonymous
  grant is refused against a definition at `:signed` or above, by
  `EhSurveys.Grant.check/2`. A signature whose signatory cannot be named is not
  a documentary-form signature.

  ## Examples

      iex> {:ok, grant} = EhSurveys.Access.Public.authorize({:complete, "sub_1"}, nil)
      iex> {grant.subject_ref, grant.identity_method, grant.one_per}
      {nil, "public", :none}

      iex> EhSurveys.Access.Public.authorize({:read, "sub_1"}, nil)
      {:error, {:not_public, :read}}

  """

  @behaviour EhSurveys.Access

  alias EhSurveys.Grant

  @filling [:open_draft, :continue_draft, :complete]

  @identity_method "public"

  @doc """
  The `identity_method` every record made under this adapter carries.

  It is a constant rather than a configurable value because it is a statement
  of fact: nobody was identified. A host with an actual identity process has
  one to name, and naming it is writing an adapter.

  ## Examples

      iex> EhSurveys.Access.Public.identity_method()
      "public"

  """
  @spec identity_method() :: String.t()
  def identity_method, do: @identity_method

  @doc """
  The three actions this adapter grants.

  ## Examples

      iex> EhSurveys.Access.Public.granted()
      [:open_draft, :continue_draft, :complete]

  """
  @spec granted() :: [atom()]
  def granted, do: @filling

  @impl EhSurveys.Access
  def authorize({action, _reference}, _context) when action in @filling do
    Grant.new(identity_method: @identity_method)
  end

  def authorize({action, _reference}, _context), do: {:error, {:not_public, action}}
end
