defmodule EhSurveys.Command do
  @moduledoc false
  # The half of `mix eh_surveys.verify` and `mix eh_surveys.orphans` that has
  # nothing to do with Mix: resolving the host's `EhSurveys.Deployment` module,
  # and turning one of `EhSurveys.Authoring`'s six outcomes into a sentence.
  #
  # Here rather than in the tasks so that both commands say the same thing when
  # they fail, and so that what they say can be tested without running a task.

  alias EhSurveys.Deployment

  @doc """
  Resolves a host module name into the option list it exports.

  Answers `{:error, sentence}` rather than raising, because the caller is a
  `mix` task and `Mix.raise/1` is what turns a sentence into a non-zero exit.
  The module must be compiled and must export `options/0` returning a keyword
  list; anything else is a sentence naming which of those failed.
  """
  @spec options(String.t()) :: {:ok, keyword()} | {:error, String.t()}
  def options(name) when is_binary(name) do
    with {:ok, module} <- resolve(name) do
      exported(module, name)
    end
  end

  @doc """
  One of `EhSurveys.Authoring`'s failures as a sentence for an operator.

  Messages are templates carrying their values everywhere else in this library,
  so that a host translates them in its own domain. A `mix` command is the one
  place with no host to translate them, and it is the end of the line — so this
  is where a template is rendered, and nowhere earlier.

  It renders **members and reasons**, never a stored value: an answer never
  reaches an error here, and `EhSurveys.Submission.load/1` carries a canon
  clause rather than the encoder's message for exactly that reason.
  """
  @spec describe(term()) :: String.t()
  def describe({:validation, errors}) when is_list(errors) do
    "the request was refused: " <> Enum.map_join(errors, "; ", &render/1)
  end

  def describe({:unauthorized, refusal}), do: "authorisation refused: #{inspect(refusal)}"
  def describe({:conflict, reason}), do: "the store refused: #{reason}"
  def describe(:not_found), do: "not found"
  def describe(other), do: inspect(other)

  @doc """
  One changeset-shaped error as a sentence, with its values interpolated.

  ## Examples

      iex> EhSurveys.Command.render({:store, {"must be a %{thing}", [thing: "module"]}})
      "store must be a module"

  """
  @spec render(term()) :: String.t()
  def render({field, {message, values}}) when is_list(values) do
    "#{field} " <> interpolate(message, values)
  end

  def render(other), do: inspect(other)

  defp interpolate(message, values) do
    Enum.reduce(values, message, fn {key, value}, rendered ->
      String.replace(rendered, "%{#{key}}", stringify(value))
    end)
  end

  defp stringify(value) when is_binary(value), do: value
  defp stringify(value) when is_atom(value), do: inspect(value)
  defp stringify(%DateTime{} = value), do: DateTime.to_iso8601(value)
  defp stringify(value), do: inspect(value)

  defp resolve(name) do
    module = Module.safe_concat([name])

    case Code.ensure_loaded(module) do
      {:module, ^module} -> {:ok, module}
      _uncompiled -> {:error, "no compiled project module #{name}"}
    end
  rescue
    ArgumentError -> {:error, "no compiled project module #{name}"}
  end

  defp exported(module, name) do
    if function_exported?(module, :options, 0) do
      case module.options() do
        opts when is_list(opts) ->
          if Keyword.keyword?(opts) do
            {:ok, opts}
          else
            {:error, "#{name}.options/0 must return a keyword list"}
          end

        _other ->
          {:error, "#{name}.options/0 must return a keyword list"}
      end
    else
      {:error, "#{name} must export options/0; see #{inspect(Deployment)}"}
    end
  end
end
