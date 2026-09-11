defmodule EhSurveys.FieldType.Attachment do
  @moduledoc """
  A reference to a file the host stores. The answer is an **opaque string**
  supplied by the host (`spec/canon-v1.md` §6.4).

  This library stores no files and has no opinion about where they live. It
  records the reference it was given and nothing else: nothing here opens,
  reads, moves or deletes a file.

  There is **no `AttachmentStore` behaviour**, and that is a decision rather
  than an omission. This library would never call one, so declaring it would
  buy a published contract for callbacks nothing invokes — and choosing the
  callbacks would mean deciding whether a store is content-addressed and what
  deletion means, which is the same kind of claim this type declines to make
  below. The seam is the host's: put the file where your infrastructure already
  puts files and hand back the string. ADR 0035.

  The type therefore carries no `max_bytes` and no accepted-media list.
  Constraints on a file are enforced where the file is, and a bound this
  library could not check would be a claim it could not keep.

  ## Examples

      iex> alias EhSurveys.FieldType
      iex> FieldType.cast(%FieldType.Attachment{}, "s3://bucket/9f3a.pdf")
      {:ok, "s3://bucket/9f3a.pdf"}

      iex> alias EhSurveys.FieldType
      iex> FieldType.cast(%FieldType.Attachment{}, "")
      {:error, {"is not an attachment reference", []}}

  """

  defstruct []

  @type t :: %__MODULE__{}

  @doc "Builds the type from `questions.config`, which this type does not use."
  @spec from_config(map()) :: {:ok, t()}
  def from_config(_config), do: {:ok, %__MODULE__{}}

  defimpl EhSurveys.FieldType do
    def guard_operators(_field), do: %{}

    def config(_field), do: %{}

    def name(_field), do: "attachment"
    def solicits_answer?(_field), do: true
    def options(_field), do: nil

    def cast(_field, value) when is_binary(value) and value != "", do: {:ok, value}
    def cast(_field, _raw), do: {:error, {"is not an attachment reference", []}}

    def canonical_value(_field, value) when is_binary(value), do: value
  end
end
