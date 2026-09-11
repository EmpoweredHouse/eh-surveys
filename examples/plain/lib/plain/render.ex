defmodule Plain.Render do
  @moduledoc """
  One record, as HTML, from `EhSurveys.Evidence.of/1` and nothing else.

  ADR 0016 retired the HTML renderer from the library with the words "the
  renderer is about twenty lines in an example". This is that file, and
  `test/render_test.exs` counts the lines so the estimate stays a measurement
  rather than a memory.

  **Nothing here consults a definition.** Every label and option the page shows
  comes out of the record, because `canon-v1` §6.5.1 puts the text the
  respondent saw inside the payload. That is what "a record is self-sufficient"
  means, and rendering it is how you find out whether it is true: change a
  question's wording, publish a new version, and this page still shows the old
  record exactly as it was answered.

  It is also why the library does not ship this. Markup, classes and page
  geometry are a product decision, and `docs/design.md` §4 promises a frontend
  contract with "no markup, no CSS classes, no framework assumptions". Yours
  will look nothing like this one, and it should not.
  """

  alias EhSurveys.Evidence.Bundle
  alias EhSurveys.Evidence.Step

  @doc """
  The record as an HTML fragment.

  Everything from here to the end of the file is the renderer.
  """
  @spec html(Bundle.t()) :: String.t()
  def html(%Bundle{payload: payload} = bundle) do
    """
    <article>
      <h1>#{esc(payload.template.slug)} v#{payload.template.version}</h1>
      <p>Answered #{esc(DateTime.to_iso8601(payload.submitted_at))}, at <b>#{esc(payload.assurance)}</b>.</p>
      <dl>#{Enum.map_join(payload.steps, &step/1)}</dl>
      #{proof(bundle)}
    </article>
    """
  end

  defp step(%Step{} = step), do: "<dt>#{esc(step.label)}</dt><dd>#{answer(step)}</dd>"

  defp answer(%Step{outcome: :answered} = step), do: esc(shown(step.value, step.options))
  defp answer(%Step{outcome: outcome}), do: "<i>#{esc(outcome)}</i>"

  defp shown(value, nil), do: value
  defp shown(value, options), do: Enum.find_value(options, value, &label_for(&1, value))
  defp label_for(%{"value" => value, "label" => label}, value), do: label
  defp label_for(_option, _value), do: nil

  defp proof(%Bundle{digest: nil}), do: "<p>Not sealed: this record carries no proof.</p>"
  defp proof(%Bundle{digest: digest}), do: "<p><code>#{esc(digest)}</code></p>"

  defp esc(term) when not is_binary(term), do: esc(to_string(term))

  defp esc(text),
    do: String.replace(text, ~w(& < > " '), &("&#" <> to_string(:binary.first(&1)) <> ";"))
end
