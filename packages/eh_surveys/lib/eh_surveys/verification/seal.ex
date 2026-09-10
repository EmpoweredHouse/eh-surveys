defmodule EhSurveys.Verification.Seal do
  @moduledoc """
  What a stored record needs in order to be checked against its own digest, and
  nothing else.

  A store answers `EhSurveys.Store.list_seals/3` with these. It is **not** a
  read surface and it is not a small record: it exists because a digest cannot
  be checked without the bytes it was taken over, and `canon-v1` §8.2 forbids
  checking one against a reconstruction. So the bytes travel exactly as far as
  the verification that consumes them — `EhSurveys.Verification` reads them,
  hashes them and discards them, and no answer, projection or byte leaves a
  sweep (ADR 0023).

  Reading answers back is `EhSurveys.Results`', behind `{:read, reference}`,
  with the filters and the scope isolation a read path needs. Nothing here is a way around that: a
  seal names the algorithm and the versions and carries the opaque bytes, and
  the only thing this library does with the bytes is hash them.

  `Inspect` redacts the bytes for the reason `EhSurveys.Submission`'s does: the
  likeliest real leak in this design is an error tracker printing a struct.
  """

  alias EhSurveys.Assurance
  alias EhSurveys.Integrity

  @enforce_keys [:id, :assurance, :canon_version]

  defstruct [:id, :assurance, :canon_version, :flow_version, :digest, :bytes]

  @type t :: %__MODULE__{
          id: String.t(),
          assurance: Assurance.level(),
          canon_version: String.t(),
          flow_version: String.t() | nil,
          digest: Integrity.tagged() | nil,
          bytes: binary() | nil
        }

  defimpl Inspect do
    import Inspect.Algebra

    def inspect(seal, opts) do
      fields = %{
        id: seal.id,
        assurance: seal.assurance,
        canon: seal.canon_version,
        digest: seal.digest,
        bytes: bytes(seal)
      }

      concat(["#EhSurveys.Verification.Seal<", to_doc(fields, opts), ">"])
    end

    defp bytes(%{bytes: nil}), do: nil
    defp bytes(%{bytes: bytes}), do: "#{byte_size(bytes)} bytes redacted"
  end
end
