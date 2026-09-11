defmodule EhSurveys.Authoring do
  @moduledoc """
  Creating, editing and publishing definitions: the operations, with
  authorisation in front of them and a store behind them.

  `EhSurveys.Definition` is the pure half — what a definition is, what
  publishing checks, what a version means. `EhSurveys.Store` is the durable
  half. This is the third thing, and it is the only one either surface calls:
  an Elixir host, and `eh_surveys_web`'s router, run **these** functions. That
  is what keeps a JSON API from acquiring a capability the Elixir API lacks, or
  losing one (ADR 0019), and it is checked by putting the same scenario through
  both.

  ## Six outcomes: the store's four, plus two

  `EhSurveys.Store` documents four — success, `:not_found`, a conflict, a
  validation error — and everything here answers with one of them or with one
  of two more:

    * `{:error, {:unauthorized, refusal}}` — `EhSurveys.Access` said no, and
      `t:EhSurveys.Access.refusal/0` says which of the four kinds of no it was.
      The host's own reason travels inside it untouched.
    * `{:error, {:reprompt, errors}}` — only from `EhSurveys.Fill`, and named
      here because the two modules share this type.

  Nothing raises for data, which is `EhSurveys.Store`'s rule and applies to
  everything the caller can get wrong: a misspelt member, an unknown field
  type, a slug that is not a slug. The one exception is a **store** that
  answers with something outside its own behaviour, which is a defect in code
  rather than data — see `checked/1`.

  ## Authorisation happens first, and a refusal writes nothing

  Every function asks `EhSurveys.Access.authorize/3` before it reads or writes
  anything at all. A denial therefore cannot have mutated the store, which is
  the property worth having rather than the property worth assuming — and the
  suite proves it by counting rows on both sides of a refusal.

  ## Editing a published version creates a new one

  A published version is immutable; that invariant is not negotiable and no
  function here bends it. So `update_definition/4` naming a published version
  does what an author means by it: it derives the **next** version as a draft
  (`EhSurveys.Definition.draft_from/1`), applies the changes to that, and
  stores it — returning a definition whose `version` is not the one that was
  asked for. That is deliberate and it is why the version comes back rather
  than being assumed.

  It refuses rather than overwriting when a draft of the next version already
  exists: two authors editing the same published form would otherwise silently
  replace each other's work.

  ## What is not here

  **Reading a definition back.** `EhSurveys.Results` owns reads, and with them
  the filters, the paging and the scope isolation a read path needs; a read
  added here would have none of those and would be the shortcut everything
  after it went through. It reads records rather than definitions, deliberately
  (ADR 0021), and a host that needs a definition back holds the one
  `create_definition/2` or `publish_definition/3` returned.

  ## Options

  Every function takes one keyword list, and passes it on to the store
  untouched — so the implementation's own options (`:repo`, `:prefix`,
  `:loaders`) travel with it.

    * `:store` — the `EhSurveys.Store` implementation. Required.
    * `:context` — the host's term, handed to `EhSurveys.Access.authorize/2`
      and **never inspected**. Defaults to `nil`.
    * `:config` — an `EhSurveys.Config`. Defaults to `EhSurveys.Config.resolve/1`.
    * `:loaders` — host field-type loaders, used to read a type name and by the
      store to read one back.
  """

  alias EhSurveys.Access
  alias EhSurveys.Authoring.Params
  alias EhSurveys.Definition
  alias EhSurveys.Grant
  alias EhSurveys.Key
  alias EhSurveys.Store

  @typedoc """
  Everything one of these functions may answer with instead of success: the
  store's four outcomes and the two this layer adds.
  """
  @type error ::
          :not_found
          | {:conflict, Store.conflict() | :draft_exists}
          | {:validation, [Store.validation_error()]}
          | {:unauthorized, Access.refusal()}
          | {:reprompt, [Store.validation_error()]}

  @doc """
  Creates a definition draft.

  `attrs` is anything `EhSurveys.Authoring.Params.definition/2` reads: a map
  with string or atom keys, holding either plain data or the structs an Elixir
  caller already has. A definition with no questions is legal here — an empty
  draft is a useful thing and only `publish_definition/3` refuses one.

  Asks `{:create_definition, slug}`. The slug comes from the attributes, so an
  unreadable one is a validation error before anything is authorised: there is
  nothing to ask about until the request names a form.

  Returns the definition as the store will read it back.
  """
  @spec create_definition(map() | keyword(), keyword()) ::
          {:ok, Definition.t()} | {:error, error()}
  def create_definition(attrs, opts) do
    with {:ok, store} <- fetch_store(opts),
         {:ok, attributes} <- read(attrs, opts),
         {:ok, slug} <- slug(attributes),
         {:ok, _grant} <- authorize({:create_definition, slug}, opts),
         {:ok, definition} <- build(attributes) do
      unwrap(store.put_definition(definition, opts), store)
    end
  end

  @doc """
  Replaces the content of a definition draft, or derives the next version of a
  published one.

  `attrs` is read the same way `create_definition/2` reads it, and every member
  it carries replaces what the stored definition had. Members it does not carry
  are left alone, so a builder renaming one label sends one member — which is
  what the normalised schema exists to make cheap (design §2.2).

  `slug` and `version` cannot be changed through here: a definition is
  identified by them, and an edit that moved either would be a different
  definition wearing the same request. Supplying either is a validation error
  rather than a silent no-op.

  Asks `{:edit_definition, slug}`.

  ## On a published version

  Returns a **new draft version**, per the module documentation. The version in
  the returned definition is the one that was written, and it is not the one
  that was asked for.
  """
  @spec update_definition(String.t(), pos_integer(), map() | keyword(), keyword()) ::
          {:ok, Definition.t()} | {:error, error()}
  def update_definition(slug, version, attrs, opts) do
    with {:ok, store} <- fetch_store(opts),
         {:ok, attributes} <- read_changes(attrs, opts),
         :ok <- unclaimed(attributes),
         {:ok, _grant} <- authorize({:edit_definition, slug}, opts),
         {:ok, stored} <- unwrap(store.fetch_definition(slug, version, opts), store),
         {:ok, editable} <- editable(store, stored, opts),
         {:ok, edited} <- build(editable, attributes) do
      unwrap(store.put_definition(edited, opts), store)
    end
  end

  @doc """
  Publishes the draft stored under a slug and version, freezing it.

  The store does the work in one transaction holding the definition's own lock:
  it reads the draft, finds the previously published version of the slug,
  analyses and freezes it (ADR 0012 and ADR 0014). Nothing here re-implements
  that, because publishing a definition somebody analysed a moment ago is
  exactly the race the lock exists for.

  Asks `{:publish_definition, slug}`, and records the grant's actor as
  `published_by`: the operator when the grant names one, otherwise the subject.
  A grant naming neither publishes with no attribution, which is legal and is
  what an unattributed automated publication is.

  An explicit `:published_by` wins, **including an explicit `nil`**. A caller
  that says who published it has said so, and a caller that says nobody did has
  also said so; substituting the grant's actor for the second would be this
  function overriding a decision it was handed. A caller that means "use the
  grant's" omits the option.

  Returns `{:ok, published, warnings}`. Warnings never block —
  `EhSurveys.Definition.publish/2` says which they are and why lowering an
  assurance level is one of them.
  """
  @spec publish_definition(String.t(), pos_integer(), keyword()) ::
          {:ok, Definition.t(), [Store.validation_error()]} | {:error, error()}
  def publish_definition(slug, version, opts) do
    with {:ok, store} <- fetch_store(opts),
         {:ok, grant} <- authorize({:publish_definition, slug}, opts) do
      unwrap_warnings(store.publish_definition(slug, version, published_by(opts, grant)), store)
    end
  end

  @doc """
  Deletes a definition **draft**.

  Only a draft: a published version is `{:conflict, :published_definition}`,
  because a version somebody may already have answered is not something to
  remove. Asks `{:edit_definition, slug}` — removing a draft of a form is the
  same authority as changing it, and it is not the authority to publish.
  """
  @spec delete_definition(String.t(), pos_integer(), keyword()) :: :ok | {:error, error()}
  def delete_definition(slug, version, opts) do
    with {:ok, store} <- fetch_store(opts),
         {:ok, _grant} <- authorize({:edit_definition, slug}, opts) do
      unwrap_ack(store.delete_definition(slug, version, opts), store)
    end
  end

  @doc """
  Reads one version of a definition back, published or still a draft.

  Asks `{:edit_definition, slug}`, and the reason it is not an eleventh action
  is `delete_definition/3` two functions above: removing a draft asks the same
  thing, and a read is strictly less than a removal. The `/definitions` family
  is the **authoring** surface, and its authority is "may change this form".

  A client that only renders a form needs none of this. It opens a fill and
  reads `EhSurveys.Descriptor`, which since `M39` carries each field type's
  own `config` — so the cheap authorisation here is safe precisely because a
  renderer has somewhere else to go.

  ## Examples

      iex> EhSurveys.Authoring.fetch_definition("nothing", 1, store: EhSurveys.MemoryStore)
      {:error, {:unauthorized, {:denied, :no_access_implementation_is_configured}}}

  """
  @spec fetch_definition(String.t(), pos_integer(), keyword()) ::
          {:ok, Definition.t()} | {:error, error()}
  def fetch_definition(slug, version, opts) do
    with {:ok, store} <- fetch_store(opts),
         {:ok, _grant} <- authorize({:edit_definition, slug}, opts) do
      unwrap(store.fetch_definition(slug, version, opts), store)
    end
  end

  @doc """
  Reads the **published** version of a definition back.

  A slug whose only versions are drafts is `{:error, :not_found}` here and still
  reachable by `fetch_definition/3`: "not published yet" and "does not exist"
  are different facts, and a caller about to show a form to somebody must not be
  handed a draft by accident. The refusal is the bare atom `t:error/0` already
  lists, not a tagged tuple — a host matching on one it read in a sentence would
  have written a clause that never fires.

  Asks `{:edit_definition, slug}`, for the reason `fetch_definition/3` gives.
  """
  @spec fetch_published_definition(String.t(), keyword()) ::
          {:ok, Definition.t()} | {:error, error()}
  def fetch_published_definition(slug, opts) do
    with {:ok, store} <- fetch_store(opts),
         {:ok, _grant} <- authorize({:edit_definition, slug}, opts) do
      unwrap(store.fetch_published_definition(slug, opts), store)
    end
  end

  # --- the pieces ---------------------------------------------------------------

  defp read(attrs, opts), do: wrap(Params.definition(attrs, opts))

  defp read_changes(attrs, opts), do: wrap(Params.changes(attrs, opts))

  defp wrap({:ok, attributes}), do: {:ok, attributes}
  defp wrap({:error, errors}), do: {:error, {:validation, errors}}

  # Checked for shape before anything is authorised, which is what
  # `EhSurveys.Access.slug?/1` is for: asking a host whether an actor may create
  # `"Intake Form"` is asking about a definition that cannot exist, and the
  # answer — whichever it is — tells nobody anything.
  defp slug(attributes) do
    # `Params.definition/2` requires the member, so it is here. What is checked
    # is its shape.
    slug = Keyword.fetch!(attributes, :slug)

    if Access.slug?(slug) do
      {:ok, slug}
    else
      {:error, {:validation, [slug: {"must match %{pattern}", [pattern: Key.pattern()]}]}}
    end
  end

  defp unclaimed(attributes) do
    claimed =
      for field <- [:slug, :version], Keyword.has_key?(attributes, field) do
        {field, {"identifies the definition and cannot be changed by editing it", []}}
      end

    if claimed == [], do: :ok, else: {:error, {:validation, claimed}}
  end

  defp build(attributes) do
    case Definition.new(attributes) do
      {:ok, definition} -> {:ok, definition}
      {:error, errors} -> {:error, {:validation, errors}}
    end
  end

  # An edit goes back through the constructor rather than straight into the
  # struct, so that a definition assembled by editing is exactly as valid as
  # one assembled by creating. The two paths validating differently is how a
  # value nobody could create arrives by being edited in.
  defp build(%Definition{} = editable, attributes) do
    editable |> struct(attributes) |> Map.from_struct() |> build()
  end

  # A published version is immutable, so an edit of one is the next version.
  # Refusing when that version already exists is the whole of the concurrency
  # story here: `put_definition/2` would otherwise replace another author's
  # draft with this one, and neither author would be told.
  defp editable(_store, %Definition{status: :draft} = definition, _opts), do: {:ok, definition}

  defp editable(store, %Definition{} = published, opts) do
    # `draft_from/1` refuses only a definition that is already a draft, and
    # this clause has matched a published one.
    {:ok, next} = Definition.draft_from(published)

    case checked(store.fetch_definition(next.slug, next.version, opts), store) do
      {:error, :not_found} -> {:ok, next}
      {:ok, _existing} -> {:error, {:conflict, :draft_exists}}
      {:error, error} -> {:error, error}
    end
  end

  defp published_by(opts, grant) do
    case Keyword.get(opts, :published_by, actor(grant)) do
      nil -> opts
      actor -> Keyword.put(opts, :published_by, actor)
    end
  end

  defp actor(%Grant{operator_ref: operator}) when is_binary(operator), do: operator
  defp actor(%Grant{subject_ref: subject}), do: subject

  @doc """
  Authorises an action and returns the grant, or the refusal wrapped the way
  everything in this layer wraps one.

  Public because `EhSurveys.Fill` asks the same question with the same wrapper,
  and because a host writing its own operation beside these two should ask it
  the same way rather than inventing a second shape for "no".
  """
  @spec authorize(Access.action(), keyword()) :: {:ok, Grant.t()} | {:error, error()}
  def authorize(action, opts) do
    case Access.authorize(action, Keyword.get(opts, :context), config(opts)) do
      {:ok, grant} -> {:ok, grant}
      {:error, refusal} -> {:error, {:unauthorized, refusal}}
    end
  end

  @doc """
  The store implementation an option list names, or the validation error a
  caller that named none should see.

  A module name is an atom whether or not anything of that name exists, so it
  is checked here rather than raising `UndefinedFunctionError` out of an
  operation — the same check `EhSurveys.Access` makes of an authorisation
  adapter and `EhSurveys.Channel` makes of a channel.
  """
  @spec fetch_store(keyword()) :: {:ok, module()} | {:error, error()}
  def fetch_store(opts) do
    module = Keyword.get(opts, :store)

    if is_atom(module) and not is_nil(module) and Code.ensure_loaded?(module) and
         function_exported?(module, :put_definition, 2) do
      {:ok, module}
    else
      {:error,
       {:validation, [store: {"must be a module implementing %{behaviour}", [behaviour: Store]}]}}
    end
  end

  defp config(opts) do
    case Keyword.fetch(opts, :config) do
      {:ok, config} -> [config: config]
      :error -> []
    end
  end

  @doc """
  A store's answer, checked to be one — raising, and naming what it said, when
  it is not.

  `EhSurveys.Store` documents four outcomes and nothing else, and
  `EhSurveys.Store.outcome?/1` exists because a host store is ordinary host
  code that will one day answer with a fifth. `EhSurveys.Access` refuses a
  misbehaving adapter's answer rather than reading it as a yes; this cannot do
  the same, because there is no safe reading of an answer that does not say
  whether the write happened.

  So it raises, and it raises **here** — at the boundary the answer crossed,
  naming the store and what it said — rather than becoming a
  `FunctionClauseError` in whatever is three layers up. That is the reading
  `EhSurveys.Store`'s own documentation gives: a caller can do nothing useful
  with an infrastructure failure that it cannot do with the exception, and a
  store that broke its contract is a defect in code rather than data it read.

  Every other failure in this layer is a value.

  The module is named because a host configures two of them and they may
  differ: "a store answered `{:error, :timeout}`" sends somebody to read both,
  and naming the one that said it is most of the diagnosis.
  """
  @spec checked(term(), module()) :: term()
  def checked(answer, store) do
    if Store.outcome?(answer) do
      answer
    else
      raise ArgumentError,
            "#{inspect(store)} answered #{inspect(answer)}, which is not an outcome of " <>
              "#{inspect(Store)}. See its documentation for the four, and " <>
              "#{inspect(Store)}.outcome?/1 for the check."
    end
  end

  # A store is a module named at runtime, so nothing here can know what it
  # returns — and without a declared shape the whole layer's return type
  # becomes whatever a store might say. These three carry a specification for
  # that reason: they are the boundary at which "what a host module answered"
  # becomes "one of the six outcomes", and Dialyzer checks the rest of the
  # module against it.

  @spec unwrap(term(), module()) :: {:ok, term()} | {:error, error()}
  defp unwrap(answer, store) do
    case checked(answer, store) do
      {:ok, value} -> {:ok, value}
      {:error, error} -> {:error, error}
    end
  end

  @spec unwrap_warnings(term(), module()) ::
          {:ok, term(), [Store.validation_error()]} | {:error, error()}
  defp unwrap_warnings(answer, store) do
    case checked(answer, store) do
      {:ok, value, warnings} -> {:ok, value, warnings}
      {:error, error} -> {:error, error}
    end
  end

  @spec unwrap_ack(term(), module()) :: :ok | {:error, error()}
  defp unwrap_ack(answer, store) do
    case checked(answer, store) do
      :ok -> :ok
      {:error, error} -> {:error, error}
    end
  end
end
