defmodule EhSurveys.Flow.GuardSupport do
  @moduledoc """
  Validates declarative compatibility for the existing flow evaluator.

  Host types may restrict its operators, never introduce new operations or
  literal representations. Built-in names retain their normative declarations.
  This is a validator, not a second evaluator.
  """
  alias EhSurveys.FieldType.Loader

  @scalar [:boolean, :integer, :decimal, :string]
  @ordered [:integer, :decimal, :string]
  @operators [:eq, :ne, :lt, :lte, :gt, :gte, :in, :not_in, :contains]

  @doc "Checks operator names, non-empty distinct kind lists and evaluator compatibility."
  @spec validate(term()) :: :ok | {:error, {String.t(), keyword()}}
  def validate(declaration) when is_map(declaration) and not is_struct(declaration) do
    if Enum.all?(declaration, &entry?/1) and coherent?(declaration),
      do: :ok,
      else: invalid()
  end

  def validate(_declaration), do: invalid()

  @doc "Resolves built-ins through their protocol; host names require an explicit declaration."
  @spec resolve(term(), term()) :: {:ok, map()} | {:error, {String.t(), keyword()}}
  def resolve(type, declaration) do
    case Loader.guard_operators(type) do
      {:ok, expected} ->
        if declaration == nil or declaration == expected, do: {:ok, expected}, else: invalid()

      :unknown ->
        with :ok <- validate(declaration), do: {:ok, declaration}
    end
  end

  defp entry?({op, kinds}) when op in @operators and is_list(kinds) and length(kinds) > 0 do
    allowed = if op in [:lt, :lte, :gt, :gte], do: @ordered, else: @scalar

    Enum.all?(kinds, &(&1 in allowed)) and length(kinds) == length(Enum.uniq(kinds)) and
      family?(kinds)
  end

  defp entry?(_entry), do: false

  # A single answer cannot be both scalar and a container, or both text and
  # numeric. Numeric kinds are the one interoperable pair (§4.3.4).
  defp coherent?(declaration) do
    (not Map.has_key?(declaration, :contains) or map_size(declaration) == 1) and
      family?(Enum.flat_map(declaration, fn {_, kinds} -> kinds end))
  end

  defp family?(kinds) do
    kinds
    |> Enum.map(fn kind -> if kind in [:integer, :decimal], do: :number, else: kind end)
    |> Enum.uniq()
    |> length() <= 1
  end

  defp invalid, do: {:error, {"invalid guard operator declaration", []}}
end
