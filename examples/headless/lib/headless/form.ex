defmodule Headless.Form do
  @moduledoc """
  The definition, as the JSON a client posts.

  The other examples build an `EhSurveys.Definition` struct. This one does not
  hold one at all: it posts a body to `POST /definitions` and then to
  `POST /definitions/:slug/:version/publish`, because the point of a headless
  host is that the Elixir API and the JSON API are the same capability.

  `EhSurveys.Web.Router` adds nothing to the Elixir API and is allowed to take
  nothing away (ADR 0019), so this body is `EhSurveys.Authoring.Params` read
  through JSON and nothing more.
  """

  @slug "aftercare"

  # A classification is the host's own atom, and `EhSurveys.Authoring.Params`
  # will not create one from a request body: `String.to_existing_atom/1`, never
  # `String.to_atom/1`, because an unbounded atom table is a way to bring a node
  # down. So a host authoring `"survey"` over JSON must have mentioned `:survey`
  # somewhere in its **own** code, and this line is that mention. Leave it out
  # and the create is a `422` naming the classification this node does not know.
  @kinds [:survey, :consent]

  @doc "The classifications this example may author, as atoms that exist."
  @spec kinds() :: [atom()]
  def kinds, do: @kinds

  @doc "The slug this example authors."
  @spec slug() :: String.t()
  def slug, do: @slug

  @doc """
  The create body: four questions, one guarded edge, sealed.

  `:sealed` rather than `:plain`, because a record whose bytes can be handed to
  somebody is what makes the evidence export at the end worth running.
  """
  @spec create() :: map()
  def create do
    %{
      "slug" => @slug,
      "kind" => "survey",
      "assurance" => "sealed",
      "signature_required" => "none",
      "entry" => "seen_today",
      "questions" => [
        %{
          "key" => "seen_today",
          "label" => "Were you seen today?",
          "gate" => "blocking",
          "type" => "boolean"
        },
        %{
          "key" => "waited",
          "label" => "How long did you wait, in minutes?",
          "gate" => "required",
          "type" => "number",
          "config" => %{"min" => 0, "max" => 600}
        },
        %{
          "key" => "rebook",
          "label" => "Would you like us to telephone you?",
          "gate" => "required",
          "type" => "boolean"
        },
        %{
          "key" => "notes",
          "label" => "Anything we should know?",
          "gate" => "optional",
          "type" => "long_text"
        }
      ],
      "edges" => %{
        "seen_today" => [
          %{"guard" => ["eq", "seen_today", true], "target" => %{"node" => "waited"}},
          %{"target" => %{"node" => "rebook"}}
        ],
        "waited" => [%{"target" => %{"node" => "notes"}}],
        "rebook" => [%{"target" => %{"node" => "notes"}}],
        "notes" => [%{"target" => %{"terminal" => "done"}}]
      }
    }
  end
end
