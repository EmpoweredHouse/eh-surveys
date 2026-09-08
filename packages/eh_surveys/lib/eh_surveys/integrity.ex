defmodule EhSurveys.Integrity do
  @moduledoc """
  Digests over canonical bytes, tagged with the algorithm that produced them.

  `spec/canon-v1.md` §7. Two rules from it shape this whole module:

  **A digest is always tagged** (§7.3, §7.4) — `sha256:` followed by 64
  lowercase hexadecimal characters. Tagging is required from the first record
  ever written, not from the day a second algorithm is needed: retention for
  this class of record is measured in decades, and there is no correct way to
  read a bare digest column once two algorithms are in use. A function here
  cannot produce an untagged digest, which is the cheapest way to keep that
  promise.

  **Verification reads the stored bytes and nothing else** (§8.1, §8.2).
  `verify/2` takes bytes and a tagged digest. It has no way to reach a
  definition, an answer projection or a database, because a reconstruction that
  has drifted produces a false failure — or, worse, a false success.

  Adding an algorithm later is additive (§7.5): a second digest is computed over
  the same immutable bytes and recorded beside the first. A digest is never
  replaced and bytes are never re-encoded.
  """

  @algorithms %{"sha256" => :sha256}

  @default "sha256"

  @typedoc "A digest in its text form: the algorithm name, `:`, lowercase hex."
  @type tagged :: String.t()

  @doc """
  The algorithm this version uses, per §7.2.

  ## Examples

      iex> EhSurveys.Integrity.algorithm()
      "sha256"

  """
  @spec algorithm() :: String.t()
  def algorithm, do: @default

  @doc """
  Every algorithm this module can verify, which is every algorithm any record
  written by it can name.

  ## Examples

      iex> EhSurveys.Integrity.algorithms()
      ["sha256"]

  """
  @spec algorithms() :: [String.t()]
  def algorithms, do: Map.keys(@algorithms)

  @doc """
  Digests iodata and returns the tagged text form.

  ## Examples

      iex> EhSurveys.Integrity.digest("")
      "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

      iex> EhSurveys.Integrity.digest(["can", ["on", "-v1"]])
      ...> == EhSurveys.Integrity.digest("canon-v1")
      true

  """
  @spec digest(iodata(), String.t()) :: tagged()
  def digest(bytes, algorithm \\ @default)

  def digest(bytes, algorithm) when is_map_key(@algorithms, algorithm) do
    hex =
      @algorithms
      |> Map.fetch!(algorithm)
      |> :crypto.hash(bytes)
      |> Base.encode16(case: :lower)

    algorithm <> ":" <> hex
  end

  def digest(_bytes, algorithm) do
    raise ArgumentError,
          "unknown digest algorithm #{inspect(algorithm)}; " <>
            "this version writes #{inspect(@default)} (canon-v1 §7.2)"
  end

  @doc """
  Whether these bytes still digest to this tagged digest.

  The algorithm is read from the tag, per §8.1: a record names the algorithm it
  was written with, so a record written under an older one keeps verifying
  after a newer one is introduced.

  Returns `false` for a malformed tag or an algorithm this version cannot
  compute — never `true`, and never an exception. A verification function that
  raised would turn "this record cannot be checked" into an outage on a page
  that was only trying to display it.

  ## Examples

      iex> tagged = EhSurveys.Integrity.digest("canon-v1")
      iex> EhSurveys.Integrity.verify("canon-v1", tagged)
      true

      iex> tagged = EhSurveys.Integrity.digest("canon-v1")
      iex> EhSurveys.Integrity.verify("canon-v2", tagged)
      false

      iex> EhSurveys.Integrity.verify("canon-v1", "md5:deadbeef")
      false

  """
  @spec verify(iodata(), tagged()) :: boolean()
  def verify(bytes, tagged) when is_binary(tagged) do
    with [algorithm, _hex] <- String.split(tagged, ":", parts: 2),
         true <- is_map_key(@algorithms, algorithm) do
      digest(bytes, algorithm) == tagged
    else
      _other -> false
    end
  end

  def verify(_bytes, _tagged), do: false

  @doc """
  Splits a tagged digest into its algorithm and its hexadecimal halves.

  ## Examples

      iex> EhSurveys.Integrity.split("sha256:abc")
      {:ok, "sha256", "abc"}

      iex> EhSurveys.Integrity.split("abc")
      :error

  """
  @spec split(tagged()) :: {:ok, String.t(), String.t()} | :error
  def split(tagged) when is_binary(tagged) do
    case String.split(tagged, ":", parts: 2) do
      [algorithm, hex] when algorithm != "" and hex != "" -> {:ok, algorithm, hex}
      _other -> :error
    end
  end

  def split(_tagged), do: :error
end
