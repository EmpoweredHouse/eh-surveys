defmodule EhSurveys.Authoring.Params do
  @moduledoc """
  A definition described as plain data, turned into the structs the library
  works in.

  This exists so that `EhSurveys.Authoring` is **one** function whether the
  caller is Elixir holding structs or a router holding a decoded JSON body. Two
  decoders would be two sets of rules about what a valid definition is, and the
  cheapest way for an HTTP surface to acquire a capability the Elixir API lacks
  — or to lose one — is to have its own way in.

  It carries no JSON dependency and knows nothing about HTTP: it reads maps,
  which is what a decoded body is and what an Elixir caller may pass just as
  well.

  ## What it accepts

  String or atom keys, checked in that order and never mixed for one member, so
  a body with `"slug"` and one with `slug:` are the same request. Enumerations
  arrive as strings and are matched against the library's own lists rather than
  converted: **no atom is ever created from data**, which is the rule the whole
  library keeps and the reason `String.to_atom/1` appears nowhere in it.

  A member the library does not know is an **error**, not something ignored. A
  caller who misspells `signature_required` has said something, and silently
  publishing a definition with the default is how a legal gate ends up wrong.

  ## Field types come from the loader

  A question's type is `{"type" => name, "config" => map}` and goes through
  `EhSurveys.FieldType.Loader.load/2`, which is the same registry a stored row
  uses. So a host field type is authorable over this surface the moment its
  loader is passed in `:loaders`, with nothing else registered anywhere.

  ## Sections are a list, and a question names one by its ordinal

  `"sections"` is an ordered list of `{"title", "description"}`, and a
  question's `"section"` is the index of the one it shares a page with — which
  is the section's identity, because a section has no key (`EhSurveys.Section`).
  A definition posted and then read back carries the same two members, so a
  builder edits what it was given.

  ## Edges are the one shape JSON has no term for

  A guard is already a JSON array — `["eq", "consent", false]` — and needs no
  translation. A target is a tuple, so it arrives as `{"node" => key}` or
  `{"terminal" => name}`, exactly one of them. Nothing else in a definition is
  an Elixir term that JSON cannot carry.
  """

  alias EhSurveys.Assurance
  alias EhSurveys.Definition
  alias EhSurveys.FieldType.Loader
  alias EhSurveys.Gate
  alias EhSurveys.Question
  alias EhSurveys.Section
  alias EhSurveys.Store.Normalize

  @typedoc "An error in the shape the rest of the library uses."
  @type error :: {atom() | String.t(), {String.t(), keyword()}}

  @definition_members ~w(slug kind assurance signature_required subject_required version
    validity retention questions entry edges sections)

  @question_members ~w(key label hint gate type config section)

  @section_members ~w(title description)

  @edge_members ~w(guard target)

  @doc """
  Reads the attributes of a definition draft.

  Returns a keyword list `EhSurveys.Definition.new/1` accepts, with the
  questions already built and the edges in the shape the analyser reads. Every
  problem is reported at once, keyed the way a changeset keys them, because an
  author fixing a form wants all of one kind rather than the first.

  ## Options

    * `:loaders` — host field-type loader modules, consulted after the fifteen
      built-in names.

  ## Examples

      iex> EhSurveys.Authoring.Params.definition(%{
      ...>   "slug" => "intake",
      ...>   "kind" => "survey",
      ...>   "assurance" => "plain",
      ...>   "signature_required" => "none",
      ...>   "entry" => "agree",
      ...>   "questions" => [
      ...>     %{"key" => "agree", "label" => "Do you agree?", "gate" => "required",
      ...>       "type" => "boolean"}],
      ...>   "edges" => %{"agree" => [%{"target" => %{"terminal" => "done"}}]}
      ...> }) |> elem(0)
      :ok

      iex> EhSurveys.Authoring.Params.definition(%{"slug" => "intake", "kind" => "survey"})
      {:error,
       [
         assurance: {"is required", []},
         signature_required: {"is required", []}
       ]}

  """
  @spec definition(map() | keyword(), keyword()) :: {:ok, keyword()} | {:error, [error()]}
  def definition(attrs, opts \\ []), do: read(attrs, opts, :whole)

  @doc """
  Reads the attributes an **edit** carries.

  The same members, read the same way, with nothing required: an edit says what
  changes, and a builder renaming one label should not have to restate the
  assurance level to do it. A member that is present is validated exactly as
  `definition/2` validates it, so the two paths cannot disagree about what a
  valid value is — which is the whole reason they are one module.

  ## Examples

      iex> EhSurveys.Authoring.Params.changes(%{"assurance" => "sealed"})
      {:ok, [assurance: :sealed]}

      iex> EhSurveys.Authoring.Params.changes(%{"assurance" => "gilt_edged"})
      {:error,
       [
         assurance: {"must be one of %{options}",
          [options: [:plain, :sealed, :signed, :timestamped, :qualified]]}
       ]}

  """
  @spec changes(map() | keyword(), keyword()) :: {:ok, keyword()} | {:error, [error()]}
  def changes(attrs, opts \\ []), do: read(attrs, opts, :partial)

  defp read(attrs, opts, mode) when is_list(attrs) do
    if Keyword.keyword?(attrs), do: read(Map.new(attrs), opts, mode), else: not_a_map()
  end

  defp read(attrs, opts, mode) when is_map(attrs) and not is_struct(attrs) do
    with :ok <- members(attrs, @definition_members, :definition) do
      collect([
        {:slug, required_string(attrs, "slug", mode)},
        {:kind, kind(attrs, mode)},
        {:assurance, enumeration(attrs, "assurance", Assurance.levels(), mode)},
        {:signature_required,
         enumeration(attrs, "signature_required", Definition.signature_rules(), mode)},
        {:subject_required, subject_required(attrs)},
        {:version, version(attrs)},
        {:validity, validity(attrs)},
        {:retention, retention(attrs)},
        {:questions, questions(attrs, opts)},
        {:entry, entry(attrs)},
        {:edges, edges(attrs)},
        {:sections, sections(attrs)}
      ])
    end
  end

  defp read(_attrs, _opts, _mode), do: not_a_map()

  defp not_a_map do
    {:error, [definition: {"must be a map of attributes", []}]}
  end

  @doc """
  Reads one question.

  The same reader `definition/2` uses for each entry of `"questions"`, exposed
  because editing one question is a thing a builder does and rebuilding the
  whole definition to do it is not.

  ## Examples

      iex> EhSurveys.Authoring.Params.question(%{
      ...>   "key" => "age", "label" => "Your age", "gate" => "optional",
      ...>   "type" => "number", "config" => %{"max" => 120}})
      ...> |> elem(0)
      :ok

  """
  @spec question(map(), keyword()) :: {:ok, Question.t()} | {:error, [error()]}
  def question(attrs, opts \\ [])

  def question(attrs, opts) when is_map(attrs) and not is_struct(attrs) do
    with :ok <- members(attrs, @question_members, :questions),
         {:ok, built} <-
           collect([
             {:key, required_string(attrs, "key")},
             {:label, required_string(attrs, "label")},
             {:hint, optional_string(attrs, "hint")},
             {:gate, gate(attrs)},
             {:type, field_type(attrs, opts)},
             {:section, section(attrs)}
           ]) do
      Question.new(Map.new(built))
    end
  end

  def question(_attrs, _opts) do
    {:error, [questions: {"must each be a map of attributes", []}]}
  end

  # --- members ----------------------------------------------------------------

  # A member nobody knows is refused rather than dropped. `Definition.new/1`
  # already refuses an unknown struct attribute, but it never sees a misspelt
  # one — `struct!/2` would raise on it, and this reader answers first.
  defp members(attrs, known, field) do
    unknown =
      for key <- attrs |> Map.keys() |> Enum.sort(),
          name = member_name(key),
          name not in known do
        {field, {"does not have the member %{member}", [member: name]}}
      end

    if unknown == [], do: :ok, else: {:error, unknown}
  end

  defp member_name(key) when is_atom(key), do: Atom.to_string(key)
  defp member_name(key) when is_binary(key), do: key
  defp member_name(key), do: inspect(key)

  # String key first, then the atom of the same name — never both, because a
  # map carrying `"slug"` and `slug:` has said two things and picking one is a
  # guess. `String.to_existing_atom/1` is safe here: the name comes from the
  # module's own lists, so the atom exists by the time this runs.
  defp fetch(attrs, name) do
    case Map.fetch(attrs, name) do
      {:ok, value} -> {:ok, value}
      :error -> Map.fetch(attrs, String.to_existing_atom(name))
    end
  end

  defp collect(pairs) do
    errors = for {_field, {:error, errors}} <- pairs, error <- errors, do: error

    if errors == [] do
      {:ok, for({field, {:ok, value}} <- pairs, value != :absent, do: {field, value})}
    else
      {:error, errors}
    end
  end

  # --- scalars ----------------------------------------------------------------

  defp required_string(attrs, name, mode \\ :whole) do
    case fetch(attrs, name) do
      {:ok, value} when is_binary(value) and value != "" -> {:ok, value}
      {:ok, _other} -> {:error, [{key(name), {"must be a non-empty string", []}}]}
      :error -> absent(name, mode)
    end
  end

  # In a partial read an absent member is a member the caller did not mention,
  # which is the difference between creating a definition and editing one.
  defp absent(_name, :partial), do: {:ok, :absent}
  defp absent(name, :whole), do: {:error, [{key(name), {"is required", []}}]}

  defp optional_string(attrs, name) do
    case fetch(attrs, name) do
      {:ok, nil} -> {:ok, nil}
      {:ok, value} when is_binary(value) and value != "" -> {:ok, value}
      {:ok, _other} -> {:error, [{key(name), {"must be a string, or absent", []}}]}
      :error -> {:ok, :absent}
    end
  end

  defp key(name), do: String.to_existing_atom(name)

  defp version(attrs) do
    case fetch(attrs, "version") do
      {:ok, value} when is_integer(value) and value > 0 -> {:ok, value}
      {:ok, _other} -> {:error, [version: {"must be a positive integer", []}]}
      :error -> {:ok, :absent}
    end
  end

  # `kind` is the one enumeration the library does not own a list of — a host
  # classifies its own forms. `EhSurveys.Store.Normalize.kind/1` already owns
  # the rule for reading one out of a row and it is the same rule here:
  # `String.to_existing_atom/1`, never `String.to_atom/1`, because a
  # classification arriving from outside is data and an unbounded atom table is
  # a way to bring a node down. One rule, one message.
  #
  # The consequence is worth stating: a host authoring over JSON can only name
  # a classification its own code already mentions. That is a real limit, and
  # it is the safe direction of one.
  defp kind(attrs, mode) do
    case fetch(attrs, "kind") do
      {:ok, value} when is_atom(value) and not is_nil(value) -> {:ok, value}
      {:ok, value} when is_binary(value) -> Normalize.kind(value)
      {:ok, _other} -> {:error, [kind: {"must be a classification name", []}]}
      :error -> absent("kind", mode)
    end
  end

  defp gate(attrs), do: enumeration(attrs, "gate", Gate.gates(), :whole)

  defp enumeration(attrs, name, permitted, mode) do
    case fetch(attrs, name) do
      {:ok, value} when is_atom(value) and not is_nil(value) -> member(value, permitted, name)
      {:ok, value} when is_binary(value) -> named(value, permitted, name)
      {:ok, _other} -> {:error, [{key(name), one_of(permitted)}]}
      :error -> absent(name, mode)
    end
  end

  defp member(value, permitted, name) do
    if value in permitted, do: {:ok, value}, else: {:error, [{key(name), one_of(permitted)}]}
  end

  defp named(value, permitted, name) do
    case Enum.find(permitted, &(Atom.to_string(&1) == value)) do
      nil -> {:error, [{key(name), one_of(permitted)}]}
      found -> {:ok, found}
    end
  end

  defp one_of(permitted), do: {"must be one of %{options}", [options: permitted]}

  # Optional in **both** modes, unlike `signature_required`, which is a
  # decision with no defensible default. `:either` is one, so an absent member
  # is an answer — the author did not constrain the respondent's identity —
  # rather than an omission a creating caller has to be told about. `null`
  # says the same thing explicitly, the way it does for the nullable column
  # this member is stored in.
  defp subject_required(attrs) do
    rules = Definition.subject_rules()

    case fetch(attrs, "subject_required") do
      :error -> {:ok, :absent}
      {:ok, nil} -> {:ok, :either}
      {:ok, value} when is_atom(value) -> member(value, rules, "subject_required")
      {:ok, value} when is_binary(value) -> named(value, rules, "subject_required")
      {:ok, _other} -> {:error, [subject_required: one_of(rules)]}
    end
  end

  # `{:days, n}` and `{:statutory, n}` are tuples, which JSON has no term for,
  # so they arrive as the number and the unit is the member's own. `null` is
  # "indefinitely", which is a real answer and not an omission.
  defp validity(attrs), do: tagged(attrs, "validity", :days)
  defp retention(attrs), do: tagged(attrs, "retention", :statutory)

  defp tagged(attrs, name, tag) do
    case fetch(attrs, name) do
      {:ok, nil} -> {:ok, nil}
      {:ok, {^tag, amount}} when is_integer(amount) and amount > 0 -> {:ok, {tag, amount}}
      {:ok, amount} when is_integer(amount) and amount > 0 -> {:ok, {tag, amount}}
      {:ok, _other} -> {:error, [{key(name), {"must be a positive integer, or null", []}}]}
      :error -> {:ok, :absent}
    end
  end

  # An ordinal, and `null` is a question in no section — which is the default
  # and is a real answer rather than an omission, the same way `validity` is.
  defp section(attrs) do
    case fetch(attrs, "section") do
      {:ok, nil} -> {:ok, nil}
      {:ok, value} when is_integer(value) and value >= 0 -> {:ok, value}
      {:ok, _other} -> {:error, [section: {"must be a section's ordinal, or null", []}]}
      :error -> {:ok, :absent}
    end
  end

  defp sections(attrs) do
    case fetch(attrs, "sections") do
      {:ok, list} when is_list(list) -> section_list(list)
      {:ok, _other} -> {:error, [sections: {"must be an ordered list of sections", []}]}
      :error -> {:ok, :absent}
    end
  end

  defp section_list(list) do
    results = Enum.map(list, &built_section/1)
    errors = for {:error, errors} <- results, error <- errors, do: error

    if errors == [],
      do: {:ok, for({:ok, section} <- results, do: section)},
      else: {:error, errors}
  end

  defp built_section(%Section{} = section), do: {:ok, section}

  defp built_section(attrs) when is_map(attrs) and not is_struct(attrs) do
    with :ok <- members(attrs, @section_members, :sections),
         {:ok, built} <-
           collect([
             {:title, required_string(attrs, "title")},
             {:description, optional_string(attrs, "description")}
           ]) do
      Section.new(Map.new(built))
    end
  end

  defp built_section(_attrs) do
    {:error, [sections: {"must each be a map of attributes", []}]}
  end

  defp entry(attrs) do
    case fetch(attrs, "entry") do
      {:ok, value} when is_binary(value) and value != "" -> {:ok, value}
      {:ok, _other} -> {:error, [entry: {"must be the key of a question", []}]}
      :error -> {:ok, :absent}
    end
  end

  # --- questions ---------------------------------------------------------------

  defp questions(attrs, opts) do
    case fetch(attrs, "questions") do
      {:ok, list} when is_list(list) -> question_list(list, opts)
      {:ok, _other} -> {:error, [questions: {"must be a list", []}]}
      :error -> {:ok, :absent}
    end
  end

  defp question_list(list, opts) do
    results = Enum.map(list, &built_question(&1, opts))
    errors = for {:error, errors} <- results, error <- errors, do: error

    if errors == [],
      do: {:ok, for({:ok, question} <- results, do: question)},
      else: {:error, errors}
  end

  defp built_question(%Question{} = question, _opts), do: {:ok, question}
  defp built_question(attrs, opts), do: question(attrs, opts)

  defp field_type(attrs, opts) do
    case fetch(attrs, "type") do
      {:ok, name} when is_binary(name) -> named_type(attrs, name, opts)
      {:ok, %_struct{} = type} -> {:ok, type}
      {:ok, _other} -> {:error, [type: {"must be a field type name", []}]}
      :error -> {:error, [type: {"is required", []}]}
    end
  end

  defp named_type(attrs, name, opts) do
    with {:ok, config} <- config(attrs), do: load(name, config, opts)
  end

  # Absent is a type with no configuration, which eleven of the fifteen are.
  # Present and not a map is a **refusal**, for the reason a misspelt member is
  # one: reading `"config": "min 0"` as no configuration would publish a
  # `number` with its bounds silently dropped, and a definition that quietly
  # validates less than its author wrote is the worst shape this reader could
  # produce.
  defp config(attrs) do
    case fetch(attrs, "config") do
      :error -> {:ok, %{}}
      {:ok, config} when is_map(config) and not is_struct(config) -> {:ok, config}
      {:ok, _other} -> {:error, [config: {"must be a map of the type's own settings", []}]}
    end
  end

  defp load(name, config, opts) do
    case Loader.load(%{"type" => name, "config" => config}, Keyword.get(opts, :loaders, [])) do
      {:ok, type} -> {:ok, type}
      {:error, error} -> {:error, [type: error]}
    end
  end

  # --- edges --------------------------------------------------------------------

  defp edges(attrs) do
    case fetch(attrs, "edges") do
      {:ok, map} when is_map(map) and not is_struct(map) -> edge_map(map)
      {:ok, _other} -> {:error, [edges: {"must map question keys to ordered edge lists", []}]}
      :error -> {:ok, :absent}
    end
  end

  defp edge_map(map) do
    results =
      for {from, list} <- Enum.sort_by(map, &to_string(elem(&1, 0))), do: node_edges(from, list)

    errors = for {:error, errors} <- results, error <- errors, do: error

    if errors == [],
      do: {:ok, Map.new(for({:ok, pair} <- results, do: pair))},
      else: {:error, errors}
  end

  defp node_edges(from, list) when is_binary(from) and is_list(list) do
    results = Enum.with_index(list) |> Enum.map(fn {attrs, at} -> edge(from, attrs, at) end)
    errors = for {:error, errors} <- results, error <- errors, do: error

    if errors == [],
      do: {:ok, {from, for({:ok, edge} <- results, do: edge)}},
      else: {:error, errors}
  end

  defp node_edges(from, _list) when is_binary(from) do
    {:error, [{from, {"must carry an ordered list of edges", []}}]}
  end

  defp node_edges(from, _list) do
    {:error, [edges: {"is keyed by %{given}, and a key is a question key", [given: inspect(from)]}]}
  end

  defp edge(from, attrs, at) when is_map(attrs) and not is_struct(attrs) do
    with :ok <- edge_members(from, attrs, at),
         {:ok, target} <- target(from, attrs, at) do
      {:ok, edge_attrs(target, attrs)}
    end
  end

  defp edge(from, _attrs, at) do
    {:error, [{from, {"edge %{edge} is not a map of edge attributes", [edge: at]}}]}
  end

  defp edge_members(from, attrs, at) do
    unknown =
      for key <- attrs |> Map.keys() |> Enum.sort(),
          name = member_name(key),
          name not in @edge_members do
        {from,
         {"edge %{edge} carries the unsupported attribute %{attribute}",
          [edge: at, attribute: name]}}
      end

    if unknown == [], do: :ok, else: {:error, unknown}
  end

  defp edge_attrs(target, attrs) do
    case fetch(attrs, "guard") do
      {:ok, nil} -> %{target: target}
      {:ok, guard} -> %{target: target, guard: guard}
      :error -> %{target: target}
    end
  end

  defp target(from, attrs, at) do
    case fetch(attrs, "target") do
      {:ok, {kind, name}} when kind in [:node, :terminal] and is_binary(name) ->
        {:ok, {kind, name}}

      {:ok, %{} = map} ->
        target_map(from, map, at)

      _absent_or_wrong ->
        {:error, [{from, target_error(at)}]}
    end
  end

  defp target_map(from, map, at) do
    case {Map.get(map, "node"), Map.get(map, "terminal")} do
      {node, nil} when is_binary(node) and node != "" -> {:ok, {:node, node}}
      {nil, terminal} when is_binary(terminal) and terminal != "" -> {:ok, {:terminal, terminal}}
      _neither_or_both -> {:error, [{from, target_error(at)}]}
    end
  end

  defp target_error(at) do
    {"edge %{edge} needs a target of %{shape}",
     [edge: at, shape: ~s(exactly one of {"node": key} or {"terminal": name})]}
  end
end
