defmodule EhSurveys.Web.Options do
  @moduledoc """
  What a host has to hand the router when it mounts it, and why each one has no
  default.

  Everything here is checked in `EhSurveys.Web.Router.init/1`, which runs when
  the router is mounted rather than when a request arrives. A misconfiguration
  is therefore a boot failure with a sentence saying what is missing, rather
  than a 500 the first time somebody opens a form.

  ## The options

    * `:store` and `:draft_store` — the `EhSurveys.Store` and
      `EhSurveys.DraftStore` implementations. Required. Both are checked to be
      modules that exist and implement what is about to be called, because a
      module name is an atom whether or not anything of that name exists.
    * `:channel` — the medium this router presents, written into every record
      it produces (`canon-v1` §6.2.1). Required and never defaulted: a host
      with one medium still names it, and `"http"` would be this package
      guessing what the host calls its own front end.
    * `:mint_id` — a zero-argument function, or `{module, function, args}`,
      returning a fresh identifier. Required, because **the library mints
      none** and a client-supplied one is worse than none: with
      `EhSurveys.Access.Public` the draft's id is the only thing between one
      respondent and another's answers, so it has to be unguessable and the
      host is the only party that knows what it uses.
    * `:ttl` — how long a draft opened through this router lives, in the shape
      `EhSurveys.Draft` takes. Required, for the reason a draft requires one:
      in-progress answers that outlive their purpose are the data nobody
      decided to keep.
    * `:context` — a one-argument function turning the `Plug.Conn` into the
      term handed to `EhSurveys.Access.authorize/2`. Defaults to the conn
      itself, which the library never inspects (ADR 0019). A host with its own
      actor struct in `conn.assigns` supplies a function that reaches for it —
      and supplies it as a **named** capture, `&MyApp.actor/1`, if it mounts
      with `Plug.Router`'s `forward/2`: that macro calls `init/1` at compile
      time and stores the result in a module attribute, which an anonymous
      function cannot be escaped into. The default here is a named capture for
      that reason.
    * anything else — passed to the store untouched, which is where `:repo`,
      `:prefix` and `:loaders` travel.
  """

  alias EhSurveys.Draft
  alias EhSurveys.DraftStore
  alias EhSurveys.Store

  @required [:store, :draft_store, :channel, :mint_id, :ttl]

  @typedoc "The validated options, as the router carries them on the conn."
  @type t :: keyword()

  @doc """
  Validates the mount options, raising with what is wrong.

  Raising is right here and nowhere else in this library: this runs at mount,
  the caller is the host's own endpoint rather than a respondent, and a router
  that started anyway would answer every request with the same failure.
  """
  @spec validate!(keyword()) :: t()
  def validate!(opts) when is_list(opts) do
    Enum.each(@required, &required!(opts, &1))

    store!(opts, :store, Store, :put_definition, 2)
    store!(opts, :draft_store, DraftStore, :fetch_draft, 2)
    channel!(opts)
    mint_id!(opts)
    ttl!(opts)
    context!(opts)

    # `&Function.identity/1` and not `& &1`, which is the same function and
    # cannot be mounted. `Plug.Router`'s `forward/2` calls the target's
    # `init/1` at **compile time** and stores the result in a module attribute,
    # and an anonymous function cannot be escaped into one — so the mount this
    # module's own documentation shows raised at compile time in any plain
    # `Plug.Router`, which the suite never noticed because it mounts with
    # `Router.call(conn, Router.init(opts))`. A remote capture escapes.
    Keyword.put_new(opts, :context, &Function.identity/1)
  end

  def validate!(opts) do
    raise ArgumentError,
          "EhSurveys.Web.Router is mounted with a keyword list of options, got: #{inspect(opts)}"
  end

  @doc """
  Every option a host must supply.

  ## Examples

      iex> EhSurveys.Web.Options.required()
      [:store, :draft_store, :channel, :mint_id, :ttl]

  """
  @spec required() :: [atom()]
  def required, do: @required

  @doc """
  Mints an identifier with whatever the host configured.

  ## Examples

      iex> EhSurveys.Web.Options.mint_id(mint_id: fn -> "id_1" end)
      "id_1"

      iex> EhSurveys.Web.Options.mint_id(mint_id: {Integer, :to_string, [7]})
      "7"

  """
  @spec mint_id(t()) :: term()
  def mint_id(opts) do
    case Keyword.fetch!(opts, :mint_id) do
      fun when is_function(fun, 0) -> fun.()
      {module, function, args} -> apply(module, function, args)
    end
  end

  @doc """
  The term this request hands to `EhSurveys.Access.authorize/2`.

  It is the host's, and this package never looks at it — which is precisely
  what lets a host put its own authentication in front of the router and change
  it later without touching anything here.
  """
  @spec context(t(), Plug.Conn.t()) :: term()
  def context(opts, conn), do: Keyword.fetch!(opts, :context).(conn)

  @doc """
  The options as the domain functions take them: everything the host supplied,
  with the request's context resolved and this package's own keys removed.

  `:mint_id` and `:context` are the router's plumbing and are not a store's or
  a fill's business; `:channel` and `:ttl` are both, so they stay.
  """
  @spec for_call(t(), Plug.Conn.t()) :: keyword()
  def for_call(opts, conn) do
    opts
    |> Keyword.drop([:mint_id, :context])
    |> Keyword.put(:context, context(opts, conn))
  end

  defp required!(opts, key) do
    unless Keyword.has_key?(opts, key) do
      raise ArgumentError,
            "EhSurveys.Web.Router needs #{inspect(key)}; see EhSurveys.Web.Options"
    end
  end

  defp store!(opts, key, behaviour, function, arity) do
    module = Keyword.fetch!(opts, key)

    unless is_atom(module) and not is_nil(module) and Code.ensure_loaded?(module) and
             function_exported?(module, function, arity) do
      raise ArgumentError,
            "EhSurveys.Web.Router's #{inspect(key)} must implement #{inspect(behaviour)}, " <>
              "got: #{inspect(module)}"
    end
  end

  defp channel!(opts) do
    case Keyword.fetch!(opts, :channel) do
      name when is_binary(name) and name != "" ->
        :ok

      module when is_atom(module) and not is_nil(module) ->
        :ok

      other ->
        raise ArgumentError,
              "EhSurveys.Web.Router's :channel names the medium a record was presented " <>
                "through, as a name or an EhSurveys.Channel, got: #{inspect(other)}"
    end
  end

  defp mint_id!(opts) do
    case Keyword.fetch!(opts, :mint_id) do
      fun when is_function(fun, 0) ->
        :ok

      {module, function, args} when is_atom(module) and is_atom(function) and is_list(args) ->
        :ok

      other ->
        raise ArgumentError,
              "EhSurveys.Web.Router's :mint_id is a zero-argument function or an " <>
                "{module, function, args}; this library mints no identifiers. Got: " <>
                inspect(other)
    end
  end

  defp ttl!(opts) do
    ttl = Keyword.fetch!(opts, :ttl)

    unless match?(
             {unit, amount}
             when unit in [:minutes, :hours, :days] and is_integer(amount) and amount > 0,
             ttl
           ) do
      raise ArgumentError,
            "EhSurveys.Web.Router's :ttl is #{inspect(Draft)}'s, " <>
              "{:minutes | :hours | :days, positive integer}, got: #{inspect(ttl)}"
    end
  end

  # `fetch/2` rather than `get/2`, because an explicit `context: nil` is not an
  # absent one: `put_new/3` would leave it in place, and every request would
  # then fail with a `BadFunctionError` on `nil.(conn)` — the boot failure this
  # module exists to turn into a sentence, arriving as a 500 instead.
  defp context!(opts) do
    case Keyword.fetch(opts, :context) do
      :error ->
        :ok

      {:ok, fun} when is_function(fun, 1) ->
        :ok

      {:ok, other} ->
        raise ArgumentError,
              "EhSurveys.Web.Router's :context is a one-argument function of the conn, " <>
                "got: #{inspect(other)}"
    end
  end
end
