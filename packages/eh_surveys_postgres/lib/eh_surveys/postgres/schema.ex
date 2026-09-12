defmodule EhSurveys.Postgres.Schema do
  @moduledoc """
  Internal versioned schema resource used by `EhSurveys.Migration`.

  These helpers expose resource metadata, not database operations. Only the
  migration runner supplies validated, SQL-quoted schema identifiers.

  A version's SQL is frozen once published: `v01.sql` is what
  `EhSurveys.Migration` installed the day it shipped and is never edited, so a
  database installed by an old release and one installed by a new one are the
  same database. A change is a new file and a step in the dispatcher.

  Each version above the first also has a `down` file, because removing an
  addition is not the reverse of applying it read backwards — the order
  differs, and the marker's own constraint has to be narrowed after the version
  it permitted is gone rather than before.

  A version may add no table and no function: version 4 adds an index, which
  `M35`'s unversioned page needs in order to read a slug in `submitted_at`
  order without sorting the whole slug first, and version 6 adds one nullable
  column for `subject_required`. Both still have their own file and their own
  step, because "what this release installs" has to be answerable by version
  rather than by reading the SQL.

  Version 6 is additive in the sense `CLAUDE.md` requires of a change reaching
  rows a trigger protects: the column is nullable and `NULL` means `:either`,
  so no existing row is rewritten, backfilled or read differently than it was
  written.
  """

  @versions %{
    1 => %{
      tables: ~w(definitions sections questions question_options flow_edges flow_edge_deps
          submissions submission_hashes answers answer_selections submission_path
          submission_ink drafts),
      functions: ~w(protect_definition protect_submission protect_content
        require_finalized no_truncate)
    },
    2 => %{tables: ~w(invitations), functions: []},
    3 => %{tables: ~w(tombstones), functions: ~w(protect_tombstone)},
    4 => %{tables: [], functions: []},
    5 => %{tables: ~w(submission_timestamps), functions: ~w(protect_timestamp)},
    6 => %{tables: [], functions: []}
  }

  @latest @versions |> Map.keys() |> Enum.max()

  @doc """
  The newest version this release knows how to install.

  ## Examples

      iex> EhSurveys.Postgres.Schema.latest()
      6

  """
  @spec latest() :: pos_integer()
  def latest, do: @latest

  @doc """
  Every installable version, in order.

  ## Examples

      iex> EhSurveys.Postgres.Schema.versions()
      [1, 2, 3, 4, 5, 6]

  """
  @spec versions() :: [pos_integer()]
  def versions, do: @versions |> Map.keys() |> Enum.sort()

  @doc """
  What one version adds: its data tables and its trigger functions, excluding
  the migration marker.

  ## Examples

      iex> EhSurveys.Postgres.Schema.introduces(2)
      %{tables: ["eh_surveys_invitations"], functions: []}

  """
  @spec introduces(pos_integer()) :: %{tables: [String.t()], functions: [String.t()]}
  def introduces(version) do
    added = Map.fetch!(@versions, version)

    %{tables: prefixed(added.tables), functions: prefixed(added.functions)}
  end

  @doc """
  Every data table an installation at this version holds, newest version last.

  ## Examples

      iex> EhSurveys.Postgres.Schema.tables(1) |> Enum.count()
      13

      iex> EhSurveys.Postgres.Schema.tables() |> List.last()
      "eh_surveys_submission_timestamps"

  """
  @spec tables(pos_integer()) :: [String.t()]
  def tables(through \\ @latest), do: accumulated(through, :tables)

  @doc """
  Every trigger function an installation at this version holds.

  ## Examples

      iex> EhSurveys.Postgres.Schema.functions() |> Enum.count()
      7

  """
  @spec functions(pos_integer()) :: [String.t()]
  def functions(through \\ @latest), do: accumulated(through, :functions)

  @doc "Loads the ordered SQL that installs one version, for a quoted schema identifier."
  @spec statements(pos_integer(), String.t()) :: [String.t()]
  def statements(version, quoted_schema), do: read(file(version), quoted_schema)

  @doc """
  Loads the ordered SQL that removes one version, for a quoted schema
  identifier.

  Version 1 has none: removing it is a `DROP TABLE` over everything, which
  `EhSurveys.Migration` builds from `tables/1` so that it can take the locks
  and check for data in the same pass.
  """
  @spec removals(pos_integer(), String.t()) :: [String.t()]
  def removals(version, quoted_schema), do: read(file(version) <> "-down", quoted_schema)

  defp accumulated(through, key) do
    for version <- versions(),
        version <= through,
        name <- Map.fetch!(introduces(version), key),
        do: name
  end

  defp file(version), do: "v" <> String.pad_leading(Integer.to_string(version), 2, "0")

  defp read(name, quoted_schema) do
    :eh_surveys_postgres
    |> :code.priv_dir()
    |> Path.join("sql/#{name}.sql")
    |> File.read!()
    |> String.replace("@schema@", quoted_schema)
    |> String.split("\n-- next\n", trim: true)
  end

  defp prefixed(names), do: Enum.map(names, &("eh_surveys_" <> &1))
end
