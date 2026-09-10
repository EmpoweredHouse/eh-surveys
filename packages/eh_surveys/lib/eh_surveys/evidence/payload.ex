defmodule EhSurveys.Evidence.Payload do
  @moduledoc """
  What the digest covers: `canon-v1` §6.1's fifteen members, projected.

  This struct exists to draw one line. A bundle carries the record's
  identifier, the moment it was received, its state and what it supersedes —
  and **none of those is in any digest.** They are columns beside the bytes. So
  the members the bytes do cover sit here, together, and a reader who wants to
  know what the digest secures reads this struct's members rather than guessing
  from a flat map.

  ## The fifteen, and where they went

  Eleven are members here, one to one: `assurance`, `canon`, `channel`,
  `device_ref`, `flow`, `identity_method`, `operator_ref`, `signer_role`,
  `subject_ref`, `submitted_at` and `template`.

  Four — `answers`, `ink`, `path` and `questions` — are `steps`. All four are
  keyed by the path, so the path is a spine and one ordered list carries every
  fact in them exactly once, in presentation order. See
  `EhSurveys.Evidence.Step` and `EhSurveys.Evidence`.

  ## It is not the payload, and that is deliberate

  `canon-v1` §8.2 forbids verifying a record against a reconstruction, and this
  is a reconstruction. It is shaped differently from the encoded payload on
  purpose: a projection that looked like the payload would be an invitation to
  compare the two, and a reader who ran that comparison and lost would conclude
  the record was broken when what had drifted was the projection.
  `EhSurveys.Evidence.verify/1` reads the bytes.
  """

  alias EhSurveys.Assurance
  alias EhSurveys.Evidence.Step

  @enforce_keys [
    :assurance,
    :canon,
    :channel,
    :identity_method,
    :submitted_at,
    :template,
    :steps
  ]

  defstruct [
    :assurance,
    :canon,
    :flow,
    :channel,
    :identity_method,
    :signer_role,
    :subject_ref,
    :operator_ref,
    :device_ref,
    :submitted_at,
    :template,
    :steps
  ]

  @typedoc "The definition version the respondent answered (`canon-v1` §6.9)."
  @type template :: %{slug: String.t(), version: pos_integer()}

  @type t :: %__MODULE__{
          assurance: Assurance.level(),
          canon: String.t(),
          flow: String.t() | nil,
          channel: String.t(),
          identity_method: String.t(),
          signer_role: String.t() | nil,
          subject_ref: String.t() | nil,
          operator_ref: String.t() | nil,
          device_ref: String.t() | nil,
          submitted_at: DateTime.t(),
          template: template(),
          steps: [Step.t()]
        }

  defimpl Inspect do
    import Inspect.Algebra

    # Total on purpose: a partially built struct still prints, because an
    # `Inspect` that raises turns the log line this redaction exists for into a
    # crash.
    def inspect(payload, opts) do
      fields = %{
        template: template(payload),
        assurance: payload.assurance,
        canon: payload.canon,
        submitted_at: payload.submitted_at,
        steps: steps(payload)
      }

      concat(["#EhSurveys.Evidence.Payload<", to_doc(fields, opts), ">"])
    end

    defp template(%{template: %{slug: slug, version: version}}), do: "#{slug} v#{version}"
    defp template(%{template: other}), do: inspect(other)

    defp steps(%{steps: steps}) when is_list(steps), do: "#{length(steps)} redacted"
    defp steps(%{steps: other}), do: inspect(other)
  end
end
