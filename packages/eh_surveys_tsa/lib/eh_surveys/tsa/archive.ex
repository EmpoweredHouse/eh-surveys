defmodule EhSurveys.Tsa.Archive do
  @moduledoc """
  The material a token is verified against, years later.

  It is deliberately small: what is not a field here is not something
  verification consumes, and every field is one the withholding tests can
  empty. ADR 0030's archival list came back at three certificates and one
  non-certificate, and each was shown to matter by being withheld — an item
  that can be dropped with no consequence does not belong on a list a record's
  proof depends on.

  Two fields rather than one, because they are different kinds of fact.
  `anchors` are certificates trusted because a host decided to trust them;
  `certificates` are certificates believed because a chain leads to an anchor.
  Collapsing them into one pool would make an archived intermediate a trust
  anchor by accident, which is the one mistake in this area that turns a
  verification into a formality.

  ## Where one comes from

  Two places, and the difference is the whole reason this struct exists rather
  than a bare list.

  At **stamping** time the anchors are the host's: an argument to
  `EhSurveys.Tsa.stamp/2`, never anything the authority sent back. A response's
  own certificates go into `certificates`, where a chain has to reach an anchor
  before any of them counts.

  At **verification** time the archive is `of/1` over the
  `EhSurveys.Timestamp` that was stored, so a record verifies against the
  anchor that was valid when it was stamped rather than against whatever the
  deployment trusts this year. `EhSurveys.Timestamp` says why that is data
  rather than configuration.

  ## What is not here

  A clock, the record's bytes, and revocation information. Each absence is a
  finding rather than an omission, and `EhSurveys.Timestamp`'s documentation is
  where each one is argued.
  """

  alias EhSurveys.Timestamp
  alias EhSurveys.Tsa.Certificate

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
  The archive a stored timestamp carries.

  This is the only way a verification of a stored record gets its trust
  anchors, and it is why `EhSurveys.Store.put_timestamp/2` writes both lists
  beside the token in one row.
  """
  @spec of(Timestamp.t()) :: t()
  def of(%Timestamp{anchors: anchors, certificates: certificates}) do
    %__MODULE__{anchors: anchors, certificates: certificates}
  end

  @doc """
  The archive with one certificate withheld, by common name.

  A list of what to archive is not the same as a list each of whose items has
  been shown to matter, and this function is how each item is withheld. It
  lives beside the struct rather than in a test file because an archival list
  whose minimality is only asserted in a test is a list nobody can check
  against the thing being archived.
  """
  @spec without(t(), String.t()) :: t()
  def without(%__MODULE__{} = archive, common_name) do
    %__MODULE__{
      anchors: Enum.reject(archive.anchors, &(Certificate.common_name(&1) == common_name)),
      certificates:
        Enum.reject(archive.certificates, &(Certificate.common_name(&1) == common_name))
    }
  end
end
