defmodule EhSurveys.Store.Normalize do
  @moduledoc false
  # The conversions every row mapper needs, in one place so that two of them
  # cannot disagree about what a stored moment or a stored classification is.

  alias EhSurveys.Key

  @type error :: {atom() | String.t(), {String.t(), keyword()}}

  @doc """
  Applies a function returning `{:ok, [item]}` or `{:error, errors}` across an
  enumerable, keeping **every** error rather than the first.

  An author fixing a definition sees all of one kind at once, which is the
  convention `EhSurveys.Flow.Graph` already set.
  """
  @spec collect(Enumerable.t(), (term() -> {:ok, [term()]} | {:error, [error()]})) ::
          {:ok, [term()]} | {:error, [error()]}
  def collect(enumerable, fun) do
    {items, errors} =
      Enum.reduce(enumerable, {[], []}, fn element, {items, errors} ->
        case fun.(element) do
          {:ok, produced} -> {[produced | items], errors}
          {:error, produced} -> {items, [produced | errors]}
        end
      end)

    case Enum.concat(Enum.reverse(errors)) do
      [] -> {:ok, items |> Enum.reverse() |> Enum.concat()}
      errors -> {:error, errors}
    end
  end

  @doc """
  A moment as `timestamptz(6)` holds it: UTC, at microsecond precision.

  Both halves matter for a round trip. The column is UTC, so a moment in
  another zone comes back in this one and would not compare equal to what was
  written; and it holds six fractional digits, so a moment carrying fewer comes
  back carrying six. Normalising on the way out means the value a store hands
  back is the value it will read.

  Converting *to* UTC needs no time zone database — a `DateTime` carries its
  own offsets — so this cannot fail for a moment. Anything that is not one is
  an error rather than an exception out of `DateTime`.
  """
  @spec moment(DateTime.t() | nil, atom() | String.t()) ::
          {:ok, DateTime.t() | nil} | {:error, [error()]}
  def moment(nil, _field), do: {:ok, nil}

  def moment(%DateTime{} = moment, _field) do
    utc = DateTime.shift_zone!(moment, "Etc/UTC")

    {:ok, %{utc | microsecond: {elem(utc.microsecond, 0), 6}}}
  end

  def moment(_other, field) do
    {:error, [{field, {"must be a %{struct}", [struct: DateTime]}}]}
  end

  @doc """
  A stored classification back as the atom a definition carries.

  `String.to_existing_atom/1`, never `String.to_atom/1`: `kind` is a host's own
  vocabulary, written from an atom literal in the host's code, and creating one
  from a column would let stored data grow this node's atom table. A row naming
  a classification the running code no longer has is an error a reader can act
  on — the host removed a kind while rows still use it.
  """
  @spec kind(term()) :: {:ok, atom()} | {:error, [error()]}
  def kind(name) when is_binary(name) do
    if Key.valid?(name) do
      {:ok, String.to_existing_atom(name)}
    else
      {:error, [kind: {"must match %{pattern}", [pattern: Key.pattern()]}]}
    end
  rescue
    ArgumentError ->
      {:error,
       [
         kind: {"names the classification %{kind}, which this node does not know", [kind: name]}
       ]}
  end

  def kind(name) when is_atom(name) and not is_nil(name), do: {:ok, name}

  def kind(name) do
    {:error, [kind: {"is %{given}, which is not a classification", [given: inspect(name)]}]}
  end

  @doc """
  A stored member of a fixed vocabulary back as its atom, by lookup rather than
  by conversion.

  The vocabularies — outcomes, gates, assurance levels, statuses — are closed,
  so a stored value is either one of them or the row is wrong. Nothing here
  turns a column into an atom.
  """
  @spec member(term(), [atom()], atom() | String.t()) :: {:ok, atom()} | {:error, [error()]}
  def member(value, permitted, field) when is_atom(value) do
    if value in permitted do
      {:ok, value}
    else
      {:error, [{field, member_error(value, permitted)}]}
    end
  end

  def member(value, permitted, field) when is_binary(value) do
    case Enum.find(permitted, &(Atom.to_string(&1) == value)) do
      nil -> {:error, [{field, member_error(value, permitted)}]}
      found -> {:ok, found}
    end
  end

  def member(value, permitted, field), do: {:error, [{field, member_error(value, permitted)}]}

  defp member_error(value, permitted) do
    {"is %{given}, and must be one of %{permitted}", [given: inspect(value), permitted: permitted]}
  end
end
