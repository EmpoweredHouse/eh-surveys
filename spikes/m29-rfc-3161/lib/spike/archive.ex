defmodule Spike.Archive do
  @moduledoc """
  The material a token is verified against, years later.

  This struct **is** criterion 5's answer, and it is deliberately small: what
  is not a field here is not something verification consumes, and every field
  is one the criterion's withholding tests can empty.

  Two fields rather than one, because they are different kinds of fact.
  `anchors` are certificates trusted because a host decided to trust them;
  `certificates` are certificates believed because a chain leads to an anchor.
  Collapsing them into one pool would make an archived intermediate a trust
  anchor by accident, which is the one mistake in this area that turns a
  verification into a formality.

  What is **not** here, and each absence is a finding rather than an omission:

  * **A clock.** Certificate validity is judged at the token's own `genTime`,
    and `genTime` is inside the token. An archive that had to record "the
    moment this was valid" would be an archive that could be wrong about it.
  * **The record's bytes or digest.** They are the record's, and
    `EhSurveys.Submission` already holds them. Copying them here would make a
    second source of truth about what was stamped, which is the mistake `M22`
    refused for the evidence bundle.
  * **Revocation information.** Not because it does not matter — it matters,
    and `docs/adr/0030` records that as the largest single thing this spike
    did not implement. It is absent because nothing in the verification path
    below consumes it, and putting a field here that nothing reads would be
    exactly the "archive the right thing" mistake dressed up as diligence.
  """

  @enforce_keys [:anchors]
  defstruct anchors: [], certificates: []

  @type t :: %__MODULE__{anchors: [binary()], certificates: [binary()]}

  @doc """
  An archive over DER-encoded certificates.

  `:anchors` are the trust anchors; `:certificates` are intermediates and, for
  a token that carries none, the signer.
  """
  @spec new(keyword()) :: t()
  def new(opts) do
    %__MODULE__{
      anchors: Keyword.get(opts, :anchors, []),
      certificates: Keyword.get(opts, :certificates, [])
    }
  end

  @doc """
  The archive with one certificate withheld, by common name.

  Criterion 5 is not "here is a list"; it is "here is a list, and each item on
  it has been shown to matter". This function is how each item is withheld, and
  it lives beside the struct rather than in a test because an archival list
  whose minimality is only asserted in a test file is a list nobody can check
  against the thing being archived.
  """
  @spec without(t(), String.t()) :: t()
  def without(%__MODULE__{} = archive, common_name) do
    %__MODULE__{
      anchors: Enum.reject(archive.anchors, &(Spike.Certificate.common_name(&1) == common_name)),
      certificates:
        Enum.reject(archive.certificates, &(Spike.Certificate.common_name(&1) == common_name))
    }
  end
end
