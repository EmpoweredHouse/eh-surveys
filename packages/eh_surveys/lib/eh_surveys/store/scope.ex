defmodule EhSurveys.Store.Scope do
  @moduledoc """
  The `scope` column's codec: a version-tagged, deterministic, data-only
  envelope for opaque host metadata.

  `scope` is the one thing a host may attach to a fill that this library never
  interprets — a tenant, a site, a campaign. `docs/design.md` §2.2 keeps it out
  of `jsonb` on purpose: the five permitted `jsonb` locations are exhaustive,
  and scope is not structure the database has any reason to understand. So it
  is a `bytea`, and this module is what goes into it.

  Three properties, and each one is a decision rather than a detail:

  **Version-tagged.** Every value starts with `ehs1`. A future encoding is
  a new tag beside this one, decodable forever, because a fill from six years
  ago must keep reading. A tag this version does not know is refused rather
  than guessed at.

  **Deterministic.** Erlang external term format with `:deterministic`, which
  orders map keys, so two equal maps produce identical bytes. That is what
  makes `WHERE scope = $1` an equality test over the whole scope — which is the
  only comparison offered. Arbitrary host keys are not a query language, and
  §2.7 says why: a query language in a library is a second database with a
  worse optimiser.

  **Data-only.** `encode/1` refuses a term carrying a process identifier, a
  reference, a port or a function, and `decode/1` reads with `:safe`, so
  decoding cannot create an atom or materialise executable state. A column
  written by one release and read by another is exactly the place where a
  permissive decoder becomes a remote code path.

  ## Atoms round-trip only while they exist

  An atom is data and is permitted, because `%{tenant: "acme"}` is what a host
  will write. But `:safe` decoding will not *create* one, so an atom the node
  has never loaded is a documented decode error rather than a growing atom
  table. Binary keys avoid the question entirely and are what a long-lived
  scope should use.

  ## Examples

      iex> {:ok, bytes} = EhSurveys.Store.Scope.encode(%{"tenant" => "acme"})
      iex> EhSurveys.Store.Scope.decode(bytes)
      {:ok, %{"tenant" => "acme"}}

      iex> EhSurveys.Store.Scope.encode(nil)
      {:ok, nil}

      iex> EhSurveys.Store.Scope.encode(%{"pid" => self()})
      {:error, {"scope carries %{term}, which is not data", [term: :pid]}}

  """

  @tag "ehs1"

  @typedoc "A message and the values it interpolates, as the rest of the library uses."
  @type error :: {String.t(), keyword()}

  @doc """
  The tag every value this version writes begins with.

  ## Examples

      iex> EhSurveys.Store.Scope.tag()
      "ehs1"

  """
  @spec tag() :: String.t()
  def tag, do: @tag

  @doc """
  Whether a term is a scope this module could encode: a map, carrying only
  data.

  Public because a refusal is worth more early than late.
  `EhSurveys.Grant` asks before a fill is opened, so a scope that could not be
  stored is refused at authorisation rather than at the desk where the record
  is written.

  ## Examples

      iex> EhSurveys.Store.Scope.data?(%{"tenant" => "acme"})
      true

      iex> EhSurveys.Store.Scope.data?(%{"who" => self()})
      false

      iex> EhSurveys.Store.Scope.data?("acme")
      false

  """
  @spec data?(term()) :: boolean()
  def data?(term) do
    is_map(term) and not is_struct(term) and data_only(term) == :ok
  end

  @doc """
  Encodes a scope map, or `nil` for a fill that has none.

  Refuses anything that is not a map, and anything inside it that is not data.
  """
  @spec encode(map() | nil) :: {:ok, binary() | nil} | {:error, error()}
  def encode(nil), do: {:ok, nil}

  def encode(scope) when is_map(scope) and not is_struct(scope) do
    case data_only(scope) do
      :ok -> {:ok, @tag <> :erlang.term_to_binary(scope, [:deterministic])}
      {:error, error} -> {:error, error}
    end
  end

  def encode(_scope), do: {:error, {"scope must be a map, or absent", []}}

  @doc """
  Decodes a stored scope, or `nil` for a fill that has none.

  Every failure is an error tuple: an unknown tag, bytes that are not a term,
  a term that is not a map, and a term naming an atom this node has not loaded.
  Nothing here raises, because a row that cannot be decoded must not take down
  the page that was only trying to read the fill beside it.
  """
  @spec decode(binary() | nil) :: {:ok, map() | nil} | {:error, error()}
  def decode(nil), do: {:ok, nil}

  def decode(@tag <> encoded) when is_binary(encoded) do
    case safe_term(encoded) do
      {:ok, scope} when is_map(scope) and not is_struct(scope) -> {:ok, scope}
      {:ok, _other} -> {:error, {"a stored scope must decode to a map", []}}
      {:error, error} -> {:error, error}
    end
  end

  def decode(bytes) when is_binary(bytes) do
    {:error,
     {"a stored scope must begin with a known tag; %{tag} is not one", [tag: prefix(bytes)]}}
  end

  def decode(_bytes), do: {:error, {"a stored scope is binary, or absent", []}}

  defp prefix(bytes), do: binary_part(bytes, 0, min(byte_size(bytes), byte_size(@tag)))

  defp safe_term(encoded) do
    {:ok, :erlang.binary_to_term(encoded, [:safe])}
  rescue
    ArgumentError ->
      {:error,
       {"a stored scope carries a term this node cannot safely read; " <>
          "an unknown atom is the usual cause", []}}
  end

  # Written as an explicit allow-list. A deny-list of the four unsafe kinds
  # would admit whatever a future release adds, and this function's whole job
  # is to be the thing that cannot be surprised.
  #
  # Lists are walked head and tail rather than with `Enum`, so that an improper
  # list — `[1 | 2]`, which a host can hold and `Enum` refuses — is inspected
  # rather than raising out of a function documented to return an error.
  defp data_only(term)
       when is_atom(term) or is_integer(term) or is_float(term) or is_binary(term),
       do: :ok

  defp data_only([]), do: :ok

  defp data_only([head | tail]) do
    with :ok <- data_only(head), do: data_only(tail)
  end

  defp data_only(term) when is_tuple(term), do: data_only(Tuple.to_list(term))

  defp data_only(term) when is_map(term) do
    term
    |> Map.to_list()
    |> Enum.reduce_while(:ok, fn {key, value}, :ok ->
      with :ok <- data_only(key), :ok <- data_only(value) do
        {:cont, :ok}
      else
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end

  defp data_only(term),
    do: {:error, {"scope carries %{term}, which is not data", [term: kind(term)]}}

  # Five kinds, and together with the clauses above they are every term this
  # virtual machine has. A bitstring that is not a whole number of bytes is the
  # one that is easy to miss: `is_binary/1` does not cover it, so without this
  # clause a term the allow-list refuses would raise on its way to being told
  # so.
  defp kind(term) when is_pid(term), do: :pid
  defp kind(term) when is_reference(term), do: :reference
  defp kind(term) when is_port(term), do: :port
  defp kind(term) when is_function(term), do: :function
  defp kind(term) when is_bitstring(term), do: :bitstring
end
