defmodule EhSurveys.Results.Interrupted do
  @moduledoc """
  Raised when a store refuses a page in the middle of
  `EhSurveys.Results.stream/3`.

  Every other failure in `EhSurveys.Results` is a value, and this is the one
  place a stream leaves no room for one: an `Enumerable` yields records, and a
  refusal emitted as a record would be read as a record by everything
  downstream — `Enum.count/1` would count it, a CSV writer would write it.
  Poisoning the element type is worse than raising, so the stream raises.

  It is not the shape of an ordinary failure, because it cannot be one:
  authorisation and the filters are settled **before** the stream is built
  (`EhSurveys.Results.stream/3` returns `{:ok, stream}` or the refusal), so
  what remains to go wrong during enumeration is the store, mid-export.

  `cursor` is where the export got to, so a caller can resume from it rather
  than start again: an export that has read four hundred thousand records and
  met a dropped connection should cost one more page, not all of them.
  """

  alias EhSurveys.Store.Filters

  @typedoc "The refusal, and where the export had got to when it arrived."
  @type t :: %__MODULE__{
          __exception__: true,
          slug: String.t(),
          error: term(),
          cursor: Filters.cursor() | nil
        }

  defexception [:slug, :error, :cursor]

  @impl Exception
  def message(%__MODULE__{} = interrupted) do
    "reading #{inspect(interrupted.slug)} stopped at #{inspect(interrupted.cursor)}: " <>
      "the store answered #{inspect(interrupted.error)}. Resume by passing that cursor as " <>
      ":after."
  end
end
