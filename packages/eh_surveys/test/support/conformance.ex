defmodule EhSurveys.Conformance do
  @moduledoc """
  Loads the shared conformance corpus from `spec/vectors`.

  The corpus is **not copied** into this package. Both this suite and the
  JavaScript suite read the same files, so the two implementations cannot drift
  apart by someone editing one side.
  """

  @root Path.expand("../../../../spec/vectors", __DIR__)

  @doc "The absolute path to the corpus root."
  @spec root() :: Path.t()
  def root, do: @root

  @doc """
  Every vector under `spec/vectors/<version>/<group>`, decoded, sorted by id.
  """
  @spec load(String.t(), String.t()) :: [map()]
  def load(group, version \\ "v1") do
    @root
    |> Path.join("#{version}/#{group}/*.json")
    |> Path.wildcard()
    |> Enum.map(&decode!/1)
    |> Enum.sort_by(& &1["id"])
  end

  defp decode!(path) do
    case Jason.decode(File.read!(path)) do
      {:ok, vector} ->
        vector

      {:error, reason} ->
        raise """
        corpus file could not be decoded: #{path}

        #{Exception.message(reason)}

        The fixture format is the lowest common denominator of both runtimes'
        JSON. See spec/vectors/README.md, "What the corpus cannot carry".
        """
    end
  end

  @doc """
  Fails with a message naming what is missing, rather than an
  `UndefinedFunctionError` from somewhere inside a test.

  The corpus is red on purpose until the implementation milestones land, and a
  red run has to say *why* to be worth anything.
  """
  @spec require!(module(), atom(), arity(), String.t()) :: :ok
  def require!(module, fun, arity, milestone) do
    if Code.ensure_loaded?(module) and function_exported?(module, fun, arity) do
      :ok
    else
      raise """
      not implemented: #{inspect(module)}.#{fun}/#{arity}

      The conformance corpus is executed from the first commit and is red until
      #{milestone} implements this. That is deliberate: the corpus is the
      contract, and the implementation is written to satisfy it rather than the
      corpus being written to describe the implementation.

      Specification: spec/canon-v1.md, spec/flow-v1.md
      Current milestone: IMPLEMENTATION.md
      """
    end
  end
end
