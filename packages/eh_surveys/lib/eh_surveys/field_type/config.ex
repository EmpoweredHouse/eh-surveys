defmodule EhSurveys.FieldType.Config do
  @moduledoc false
  # Reading `questions.config` — the one per-type `jsonb` tail. Keys arrive as
  # strings because that is how they come back from the database, and an absent
  # key is `nil` rather than an error: a bound that was never set is not a
  # malformed bound.

  # The write direction of the same column. A key whose value is absent is
  # omitted rather than written as null, so that `from_config/1` sees exactly
  # what it would have seen from a config nobody set that key on — which is
  # what makes the two functions inverses rather than merely compatible.
  @spec pack([{String.t(), term()}]) :: map()
  def pack(pairs) do
    for {key, value} <- pairs, not is_nil(value), into: %{}, do: {key, value}
  end

  # Options as `questions.config` and `canon-v1` §6.5.2 both spell them.
  @spec options([EhSurveys.FieldType.Option.t()]) :: [map()]
  def options(options) do
    Enum.map(options, &%{"value" => &1.value, "label" => &1.label})
  end

  @spec integer(map(), String.t()) :: {:ok, integer() | nil} | {:error, {String.t(), keyword()}}
  def integer(config, key) do
    case Map.get(config, key) do
      nil -> {:ok, nil}
      value when is_integer(value) -> {:ok, value}
      _other -> {:error, {"%{key} must be an integer", [key: key]}}
    end
  end

  @spec number(map(), String.t()) :: {:ok, number() | nil} | {:error, {String.t(), keyword()}}
  def number(config, key) do
    case Map.get(config, key) do
      nil -> {:ok, nil}
      value when is_number(value) -> {:ok, value}
      _other -> {:error, {"%{key} must be a number", [key: key]}}
    end
  end

  @spec string(map(), String.t()) :: {:ok, String.t() | nil} | {:error, {String.t(), keyword()}}
  def string(config, key) do
    case Map.get(config, key) do
      nil -> {:ok, nil}
      value when is_binary(value) -> {:ok, value}
      _other -> {:error, {"%{key} must be a string", [key: key]}}
    end
  end

  # The source, not a compiled `Regex`: a compiled pattern is a reference into
  # this virtual machine, and a definition is stored, hashed and compared.
  # Compilation happens here only to refuse a source nothing can compile.
  @spec pattern(map(), String.t()) :: {:ok, String.t() | nil} | {:error, {String.t(), keyword()}}
  def pattern(config, key) do
    with {:ok, source} when is_binary(source) <- string(config, key) do
      case Regex.compile(source) do
        {:ok, _regex} -> {:ok, source}
        {:error, _reason} -> {:error, {"%{key} is not a valid pattern", [key: key]}}
      end
    end
  end

  @spec ordered(term(), term(), String.t(), String.t()) :: :ok | {:error, {String.t(), keyword()}}
  def ordered(nil, _max, _min_key, _max_key), do: :ok
  def ordered(_min, nil, _min_key, _max_key), do: :ok

  def ordered(min, max, min_key, max_key) do
    if min <= max do
      :ok
    else
      {:error, {"%{min_key} is above %{max_key}", [min_key: min_key, max_key: max_key]}}
    end
  end
end
