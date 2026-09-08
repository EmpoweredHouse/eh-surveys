defmodule EhSurveys.Postgres.Schema do
  @moduledoc """
  Internal version-one schema resource used by `EhSurveys.Migration`.

  These helpers expose resource metadata, not database operations. Only the
  migration runner supplies validated, SQL-quoted schema identifiers.
  """

  @tables ~w(definitions sections questions question_options flow_edges flow_edge_deps
    submissions submission_hashes answers answer_selections submission_path submission_ink drafts)
  @functions ~w(protect_definition protect_submission protect_content require_finalized no_truncate)

  @doc "The version-one data tables, excluding the migration marker."
  @spec tables() :: [String.t()]
  def tables, do: Enum.map(@tables, &("eh_surveys_" <> &1))

  @doc "The version-one zero-argument trigger functions."
  @spec functions() :: [String.t()]
  def functions, do: Enum.map(@functions, &("eh_surveys_" <> &1))

  @doc "Loads ordered SQL statements for a validated, SQL-quoted schema identifier."
  @spec statements(String.t()) :: [String.t()]
  def statements(quoted_schema) do
    :eh_surveys_postgres
    |> :code.priv_dir()
    |> Path.join("sql/v01.sql")
    |> File.read!()
    |> String.replace("@schema@", quoted_schema)
    |> String.split("\n-- next\n", trim: true)
  end
end
