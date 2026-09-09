defmodule EhSurveys.FieldType.Attachment do
  @moduledoc """
  A reference to a file the host stores. The answer is an **opaque string**
  supplied by the host (`spec/canon-v1.md` §6.4).

  This library stores no files and has no opinion about where they live. It
  records the reference it was given, and an `AttachmentStore` behaviour — with
  no shipped implementation, stated explicitly rather than implied — is what a
  host puts behind it.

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
