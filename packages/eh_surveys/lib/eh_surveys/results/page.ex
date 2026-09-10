defmodule EhSurveys.Results.Page do
  @moduledoc """
  One page of a read: the rows, where the next one starts, and what was asked
  for.

  ## The page says what it is a page of

  `include` is on the page rather than only in the request, because §2.7's
  supersession rule is the decision a reader most needs to know was made:
  "the reader is told which it asked for". A number produced from a page of
  the chain and read as a number produced from a page of current records is
  wrong in the way nobody notices, and a page that carries the answer makes
  that mistake visible in a log line.

  `versions` is the set of definition versions the **rows on this page** span,
  ascending. It is not the set the whole result spans: a later page may reach
  a version this one did not, and claiming otherwise would be a total this
  page has not counted. `EhSurveys.Results.tally/3` is where the whole span is
  answered, because a tally has counted all of it.

  ## `next` is a cursor, and its absence means the end

  `next` is `nil` when this page reached the end of the result, and otherwise
  the `:after` a caller passes to get the following page —
  `EhSurveys.Store.Filters` documents the shape and the ordering. It is an
  exclusive keyset over a total order, so no row can be missed or repeated by
  paging, whatever is written between two pages.

  It is a **fact and not a guess**, and `more?/1` therefore answers exactly:
  the read asks its store for one row more than the page it will answer with
  and throws the extra one away, so a `next` means a row exists after this
  page. That buys two things worth the extra row. A result that is an exact
  multiple of the limit costs no trailing empty page. And a store that answers
  with a short page for its own reasons does not silently truncate a read —
  which is the failure that reading a short page as the end would produce, and
  it would produce it as a plausible number.
  """

  alias EhSurveys.Results.Answer
  alias EhSurveys.Results.Summary
  alias EhSurveys.Store.Filters

  @type row :: Summary.t() | Answer.t()

  @type t :: %__MODULE__{
          slug: String.t(),
          include: :current | :superseded,
          limit: pos_integer(),
          rows: [row()],
          versions: [pos_integer()],
          next: Filters.cursor() | nil
        }

  @enforce_keys [:slug, :include, :limit]

  defstruct [:slug, :include, :limit, :next, rows: [], versions: []]

  @doc """
  Whether there is another page after this one.

  ## Examples

      iex> alias EhSurveys.Results.Page
      iex> Page.more?(%Page{slug: "intake", include: :current, limit: 100})
      false

      iex> alias EhSurveys.Results.Page
      iex> cursor = %{submitted_at: ~U[2026-09-09 10:00:00Z], id: "s1"}
      iex> Page.more?(%Page{slug: "intake", include: :current, limit: 100, next: cursor})
      true

  """
  @spec more?(t()) :: boolean()
  def more?(%__MODULE__{next: nil}), do: false
  def more?(%__MODULE__{}), do: true
end
