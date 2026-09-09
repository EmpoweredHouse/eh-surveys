defmodule EhSurveys.Channel do
  @moduledoc """
  One medium: what it can present, how a reply from it becomes a typed value,
  and — optionally — how a descriptor is drawn on it.

  Three callbacks, and no more, because ADR 0005 rejected the plugin surface
  this could have been. Delivery is a **loop around `EhSurveys.Runner`**, not
  an interface to implement, and this behaviour exists for the one job a loop
  cannot do generically.

  ## Why `normalize/2` exists at all

  Turning a raw reply into a typed answer is two-dimensional: every field type
  against every medium. A callback per pair would be *N × M* implementations.
  With the `EhSurveys.FieldType` protocol keeping one `cast/2` per type and each
  medium supplying one normaliser, it is *N + M*.

  So `cast/2` accepts the values a type genuinely means, and this accepts the
  spellings a medium delivers. `"yeah"` is not a boolean and a voice line
  should not make `EhSurveys.FieldType.Boolean` believe otherwise.

  ## Reprompting is an answer, not an error

  A reply of "maybe" to a yes/no question is neither an answer nor a fault, and
  the right response is to ask again. `normalize/2` says so with
  `{:reprompt, reason}`, `EhSurveys.Runner.answer/4` passes it out unchanged,
  and **nothing is recorded**: the draft does not move and the path gains no
  step, because `flow-v1` §6.1.1 records a node's outcome and not the attempts
  to obtain one. Any number of reprompts leaves the record identical.

  ## Nothing here knows about a session, a socket or a request

  A channel is asked two questions and answers them from its arguments. It
  starts nothing, holds nothing between calls, and is never told who is
  filling. Where the bytes came from and where the reply goes is the loop's,
  and the loop is the host's (`docs/design.md` §4).

  ## A channel is optional

  `EhSurveys.Runner` takes `:channel` as either a module implementing this
  behaviour or a plain name. A host whose loop already hands over typed values
  passes the name: nothing is normalised, no capability is checked, and the
  name is what `canon-v1` §6.2.1 writes into the record. Declaring a module
  buys the two things a name cannot — normalisation, and a definition refused
  before a respondent meets a question the medium cannot show.

  ## Examples

      defmodule MyApp.Sms do
        @behaviour EhSurveys.Channel

        @impl true
        def capabilities do
          {:ok, capabilities} =
            EhSurveys.Channel.Capabilities.new(
              name: "sms",
              field_types: ["boolean", "select_one", "text"],
              handwriting: false,
              option_limit: 9
            )

          capabilities
        end

        @impl true
        def normalize(question, raw) do
          case {EhSurveys.Question.type_name(question), String.downcase(raw)} do
            {"boolean", reply} when reply in ~w(y yes yeah) -> {:ok, true}
            {"boolean", reply} when reply in ~w(n no nope) -> {:ok, false}
            {"boolean", _reply} -> {:reprompt, {"reply %{options}", [options: "YES or NO"]}}
            {_type, _reply} -> {:ok, raw}
          end
        end
      end

  """

  alias EhSurveys.Channel.Capabilities
  alias EhSurveys.Descriptor
  alias EhSurveys.Question

  @typedoc """
  What a normaliser answers: the value to cast, or the reason to ask again.

  The reason is changeset-shaped — a message template and the values it
  interpolates — like every other error in this library, so a host renders and
  translates it beside its own.
  """
  @type normalized :: {:ok, term()} | {:reprompt, {String.t(), keyword()}}

  @doc """
  What this medium can physically present. Static data, computed from nothing.

  Called before a fill starts, so that a definition carrying a question the
  medium cannot show is refused there rather than in the middle of a
  respondent's answers.
  """
  @callback capabilities() :: Capabilities.t()

  @doc """
  Turns a raw reply from this medium into a value the question's field type
  will accept, or says the reply was not an answer and should be asked again.

  Do not validate here. Whether `41` is within a number question's bounds is
  `EhSurveys.FieldType.cast/2`'s question and it is asked next; whether
  `"forty-one"` is a number a text medium meant is this one.
  """
  @callback normalize(Question.t(), term()) :: normalized()

  @doc """
  Draws a descriptor for this medium.

  Optional, and the library never calls it: nothing here renders anything, and
  the descriptor is the contract precisely so that markup is the host's
  (`docs/design.md` §4). It is declared so a medium that does have one obvious
  rendering — a numbered list in a text message — has a conventional place to
  put it, and so that two such media agree on the name.
  """
  @callback render(Descriptor.t(), keyword()) :: term()

  @optional_callbacks render: 2

  @doc """
  Whether a module is usable as a channel.

  A module name is an atom whether or not anything of that name exists, so a
  mistyped one would otherwise raise `UndefinedFunctionError` out of a fill
  that is starting. `EhSurveys.Access` asks the same question of an
  authorisation adapter, for the same reason.

  ## Examples

      iex> EhSurveys.Channel.channel?(MyApp.NoSuchChannel)
      false

      iex> EhSurveys.Channel.channel?("sms")
      false

  """
  @spec channel?(term()) :: boolean()
  def channel?(module) when is_atom(module) and not is_nil(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :capabilities, 0) and
      function_exported?(module, :normalize, 2)
  end

  def channel?(_term), do: false

  @doc """
  The capabilities a channel declares, refusing an answer that is not one.

  Failing closed here matters for the same reason it does in `EhSurveys.Access`:
  a host's channel is ordinary host code, and an answer that is not a
  `EhSurveys.Channel.Capabilities` cannot be read as "everything is permitted".
  """
  @spec capabilities(module()) :: {:ok, Capabilities.t()} | {:error, [Capabilities.error()]}
  def capabilities(module) do
    if channel?(module) do
      declared(module, module.capabilities())
    else
      {:error,
       [
         channel:
           {"%{module} does not implement %{behaviour}", [module: module, behaviour: __MODULE__]}
       ]}
    end
  end

  defp declared(_module, %Capabilities{} = capabilities), do: {:ok, capabilities}

  defp declared(module, other) do
    {:error,
     [
       channel:
         {"%{module} declared %{given}, which is not a %{struct}",
          [module: module, given: inspect(other), struct: Capabilities]}
     ]}
  end

  @doc """
  Whether every question of a definition can be presented through a medium, or
  every reason one cannot.

  This is the middle of ADR 0005's three checks, and it is asked once, when a
  fill starts. Asking it per question as the fill went along would tell a
  respondent halfway through that the form cannot be finished here.
  """
  @spec presentable(Capabilities.t(), [Question.t()]) :: :ok | {:error, [Capabilities.error()]}
  def presentable(%Capabilities{} = capabilities, questions) when is_list(questions) do
    errors = Enum.flat_map(questions, &question_errors(capabilities, &1))

    if errors == [], do: :ok, else: {:error, errors}
  end

  defp question_errors(capabilities, question) do
    case Capabilities.presentable(capabilities, question) do
      :ok -> []
      {:error, errors} -> errors
    end
  end

  @doc """
  Normalises a raw reply through a channel module, or hands it back unchanged
  when there is none.

  Refuses an answer that is not an outcome of `c:normalize/2` — a channel that
  returned something else has not said the value is acceptable, and reading it
  as though it had would put an unnormalised reply through `cast/2`.
  """
  @spec normalize(module() | nil, Question.t(), term()) ::
          normalized() | {:error, [Capabilities.error()]}
  def normalize(nil, _question, raw), do: {:ok, raw}

  def normalize(module, %Question{} = question, raw) when is_atom(module) do
    case module.normalize(question, raw) do
      {:ok, value} ->
        {:ok, value}

      {:reprompt, {message, opts}} when is_binary(message) and is_list(opts) ->
        {:reprompt, {message, opts}}

      other ->
        {:error, [channel: normalize_error(module, other)]}
    end
  end

  defp normalize_error(module, given) do
    {"%{module} answered %{given}, which is not an outcome of %{callback}",
     [module: module, given: inspect(given), callback: "normalize/2"]}
  end
end
