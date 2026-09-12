defmodule EhSurveys.Store.Definition do
  @moduledoc """
  A definition as normalised rows, and back again.

  This is the shape `docs/design.md` §2.2 decided on, expressed as data rather
  than as SQL: a definition, its questions, each question's ordered option
  groups, its ordered edges, and the questions each guard consults. An
  `EhSurveys.Store` maps these to whatever it stores in, so the two adapters
  this library ships and any a host writes normalise a definition **the same
  way**. A second mapping is a second set of round-trip bugs.

  ## What a write refuses

  Everything a table would refuse, refused here so that a store built on
  something other than PostgreSQL refuses it too:

    * an edge pointing at a question the definition does not declare, or out of
      one, or a guard consulting one. Design §2.2 makes referential integrity
      the reason this schema is normalised at all
    * a guard outside `EhSurveys.Flow.Expr`'s grammar. `flow_edge_deps` is
      built from a guard's references, so a guard nothing can parse has no
      dependencies to record and would be stored unqueryable
    * an edge attribute this library does not know. A store that silently
      dropped one would lose part of a definition on the way in
    * a question whose `section` names a section the definition does not
      declare. `questions.section_position` is a foreign key into `sections`
      in the PostgreSQL schema, and design §2.2 makes that integrity the reason
      the schema is normalised — a store that is not PostgreSQL has to refuse
      it too, or the two adapters disagree about what a definition is
    * **a field type it cannot read back.** `to_rows/2` loads every question's
      type from the rows it just built and compares it to the type it started
      from. A type whose `EhSurveys.FieldType.config/1` is not the inverse of
      its `from_config/1` is a definition that would come back subtly
      different, and the moment to find that out is before it is written

  ## Normalisation, and why a write hands the definition back

  Two definitions can differ in ways rows cannot: an edge carrying `guard: nil`
  and one carrying no `:guard` key are the same edge, and a moment at second
  precision and the same moment at microsecond precision are the same moment.
  `to_rows/2` collapses both, so `from_rows/2` returns the *normalised*
  definition, which is what a store returns from a write. Comparing what you
  handed in to what you got back is how you see what was collapsed.

  Timestamps come back at microsecond precision, because `timestamptz(6)` is
  what design §2.2 chose — enough to preserve the instant the core produced,
  before `canon-v1` §6.8 truncates it to milliseconds inside the payload.
  """

  alias EhSurveys.Assurance
  alias EhSurveys.Definition
  alias EhSurveys.FieldType
  alias EhSurveys.FieldType.Loader
  alias EhSurveys.Flow.Expr
  alias EhSurveys.Gate
  alias EhSurveys.Question
  alias EhSurveys.Section
  alias EhSurveys.Store.Normalize

  @typedoc "One `question_options` row: which group it is in, and where in it."
  @type option_row :: %{
          kind: :choice | :row,
          position: non_neg_integer(),
          value: String.t(),
          label: String.t()
        }

  @typedoc """
  One `questions` row, carrying its own ordered option groups. `config` holds
  the type's tail with the option groups taken out of it, and `options_present`
  keeps a type with no options distinct from one whose list is empty.

  `section_position` is the ordinal of the `EhSurveys.Section` the question
  shares a page with, or `nil`. It is the section's identity rather than a
  second ordering: which question is asked when stays the graph's answer.
  """
  @type question_row :: %{
          key: String.t(),
          position: non_neg_integer(),
          section_position: non_neg_integer() | nil,
          type: String.t(),
          label: String.t(),
          hint: String.t() | nil,
          gate: EhSurveys.Gate.t(),
          config: map(),
          options_present: boolean(),
          options: [option_row()]
        }

  @typedoc """
  One `sections` row. `position` is the identity a question's
  `section_position` names, so the rows of one definition carry `0..n-1` with
  no gaps and `from_rows/2` refuses a set that does not.
  """
  @type section_row :: %{
          position: non_neg_integer(),
          title: String.t(),
          description: String.t() | nil
        }

  @typedoc """
  One `flow_edges` row and the `flow_edge_deps` rows built from its guard.
  `to_key` and `terminal` are exclusive: an edge goes to a question of the same
  definition, or it ends the traversal.
  """
  @type edge_row :: %{
          from_key: String.t(),
          position: non_neg_integer(),
          to_key: String.t() | nil,
          terminal: String.t() | nil,
          guard: list() | nil,
          dependencies: [String.t()]
        }

  @typedoc """
  A whole definition as rows.
  """
  @type t :: %{
          slug: String.t(),
          version: pos_integer(),
          status: Definition.status(),
          kind: atom(),
          assurance: EhSurveys.Assurance.level(),
          signature_required: Definition.signature_rule(),
          subject_required: Definition.subject_rule() | nil,
          validity_days: pos_integer() | nil,
          retention_years: pos_integer() | nil,
          entry_key: String.t() | nil,
          published_at: DateTime.t() | nil,
          published_by: String.t() | nil,
          checksum: String.t() | nil,
          sections: [section_row()],
          questions: [question_row()],
          edges: [edge_row()]
        }

  @doc """
  Turns a definition into rows, or says why it is not storable.

  ## Options

    * `:loaders` — host `EhSurveys.FieldType.Loader` modules, in order. Needed
      on the way out as well as in, because the round-trip check reads every
      type back through them.
  """
  @spec to_rows(Definition.t(), keyword()) :: {:ok, t()} | {:error, [Definition.error()]}
  def to_rows(definition, opts \\ [])

  def to_rows(%Definition{} = definition, opts) do
    loaders = Keyword.get(opts, :loaders, [])

    with {:ok, sections} <- section_rows(definition),
         {:ok, questions} <- question_rows(definition, loaders),
         :ok <-
           section_references(
             for(row <- questions, do: {row.key, row.section_position}),
             length(sections)
           ),
         {:ok, edges} <- edge_rows(definition, MapSet.new(questions, & &1.key)),
         {:ok, validity_days} <- unit(definition.validity, :days, :validity),
         {:ok, retention_years} <- unit(definition.retention, :statutory, :retention),
         {:ok, published_at} <- Normalize.moment(definition.published_at, :published_at) do
      {:ok,
       %{
         slug: definition.slug,
         version: definition.version,
         status: definition.status,
         kind: definition.kind,
         assurance: definition.assurance,
         signature_required: definition.signature_required,
         subject_required: definition.subject_required,
         validity_days: validity_days,
         retention_years: retention_years,
         entry_key: definition.entry,
         published_at: published_at,
         published_by: definition.published_by,
         checksum: definition.checksum,
         sections: sections,
         questions: questions,
         edges: edges
       }}
    end
  end

  def to_rows(_definition, _opts) do
    {:error, [definition: {"must be an %{struct}", [struct: Definition]}]}
  end

  @doc """
  Rebuilds a definition from rows, or says why they do not describe one.

  Row order does not matter: questions, options and sections come back in their
  recorded positions, and edges in theirs, because presentation order and edge
  ordinals are part of the record (`canon-v1` §6.5.3, §6.6.1).

  ## Options

    * `:loaders` — host `EhSurveys.FieldType.Loader` modules, in order.
  """
  @spec from_rows(t(), keyword()) :: {:ok, Definition.t()} | {:error, [Definition.error()]}
  def from_rows(rows, opts \\ [])

  def from_rows(rows, opts) when is_map(rows) do
    loaders = Keyword.get(opts, :loaders, [])

    with {:ok, kind} <- Normalize.kind(rows.kind),
         {:ok, assurance} <- Normalize.member(rows.assurance, Assurance.levels(), :assurance),
         {:ok, rule} <-
           Normalize.member(
             rows.signature_required,
             Definition.signature_rules(),
             :signature_required
           ),
         {:ok, subject_rule} <- subject_required_from_rows(rows),
         {:ok, status} <- Normalize.member(rows.status, [:draft, :published], :status),
         {:ok, sections} <- sections_from_rows(rows.sections),
         {:ok, questions} <- questions_from_rows(rows.questions, loaders),
         :ok <-
           section_references(
             for(question <- questions, do: {question.key, question.section}),
             length(sections)
           ),
         {:ok, edges} <- edges_from_rows(rows.edges) do
      Definition.new(
        slug: rows.slug,
        version: rows.version,
        kind: kind,
        assurance: assurance,
        signature_required: rule,
        subject_required: subject_rule,
        validity: pack(:days, rows.validity_days),
        retention: pack(:statutory, rows.retention_years),
        questions: questions,
        entry: rows.entry_key,
        edges: edges,
        sections: sections
      )
      |> republish(%{rows | status: status})
    end
  end

  def from_rows(_rows, _opts) do
    {:error, [definition: {"must be the stored rows of a definition", []}]}
  end

  # `subject_required` arrives from a **nullable** column added after the first
  # release, so absent and `nil` mean the same thing and both mean `:either` —
  # the declaration a definition written before the member existed carries. A
  # store that has not migrated reads the same as one whose author said
  # nothing, which is the honest answer in both cases. Anything else present is
  # normalised like every other member, so a bad string is still refused.
  defp subject_required_from_rows(rows) do
    case Map.get(rows, :subject_required) do
      nil -> {:ok, :either}
      value -> Normalize.member(value, Definition.subject_rules(), :subject_required)
    end
  end

  # `Definition.new/1` refuses publication fields, because a definition becomes
  # published by being published. A stored one already is, so the fields are
  # restored after construction rather than smuggled through it — and a row
  # claiming to be published while carrying neither a moment nor a checksum is
  # refused, since that pair is what publication *is*.
  defp republish({:error, errors}, _rows), do: {:error, errors}

  defp republish({:ok, definition}, %{status: :draft} = rows) do
    if is_nil(rows.published_at) and is_nil(rows.published_by) and is_nil(rows.checksum) do
      {:ok, definition}
    else
      {:error, [status: {"is a draft and carries publication fields", []}]}
    end
  end

  defp republish({:ok, definition}, %{status: :published} = rows) do
    with {:ok, published_at} <- Normalize.moment(rows.published_at, :published_at) do
      cond do
        is_nil(published_at) ->
          {:error, [published_at: {"is absent from a published version", []}]}

        not (is_binary(rows.checksum) and rows.checksum != "") ->
          {:error, [checksum: {"is absent from a published version", []}]}

        true ->
          {:ok,
           %{
             definition
             | status: :published,
               published_at: published_at,
               published_by: rows.published_by,
               checksum: rows.checksum
           }}
      end
    end
  end

  @doc """
  Reads one question's type back from its row, injecting the option groups the
  type declares.

  `EhSurveys.Store` uses this to reconstruct a question; it is public because a
  store reading a single question — the pinned type of one stored answer — has
  no reason to rebuild a whole definition to do it.

  ## Examples

      iex> row = %{type: "select_one", config: %{}, options: [
      ...>   %{kind: :choice, position: 0, value: "yes", label: "Yes"}]}
      iex> {:ok, type} = EhSurveys.Store.Definition.load_type(row)
      iex> EhSurveys.FieldType.options(type) |> Enum.map(& &1.value)
      ["yes"]

  """
  @spec load_type(
          %{
            :type => String.t(),
            :config => map(),
            :options => [option_row()],
            optional(atom()) => term()
          },
          [module()]
        ) :: {:ok, struct()} | {:error, {String.t(), keyword()}}
  def load_type(row, loaders \\ [])

  def load_type(%{type: name, config: config, options: options}, loaders) do
    config =
      case Loader.option_keys(name, loaders) do
        {:ok, keys} -> Enum.reduce(keys, config, &inject(&1, &2, options))
        :unknown -> config
      end

    Loader.load(%{"type" => name, "config" => config}, loaders)
  end

  defp inject({kind, key}, config, options) do
    case group(options, kind) do
      [] -> config
      group -> Map.put(config, key, group)
    end
  end

  defp group(options, kind) do
    for option <- Enum.sort_by(options, & &1.position), option.kind == kind do
      %{"value" => option.value, "label" => option.label}
    end
  end

  # --- sections --------------------------------------------------------------

  defp section_rows(%Definition{sections: sections}) when is_list(sections) do
    sections
    |> Enum.with_index()
    |> Normalize.collect(fn {section, position} -> section_row(section, position) end)
  end

  defp section_rows(%Definition{}) do
    {:error, [sections: {"must be an ordered list of %{struct}", [struct: Section]}]}
  end

  defp section_row(%Section{} = section, position) do
    case Section.validate(section) do
      [] ->
        {:ok, [%{position: position, title: section.title, description: section.description}]}

      errors ->
        {:error,
         Enum.map(errors, fn {field, {message, opts}} ->
           {field, {message, opts ++ [section: position]}}
         end)}
    end
  end

  defp section_row(other, position) do
    {:error,
     [
       sections:
         {"holds %{given} at %{section}, which is not a section",
          [given: inspect(other), section: position]}
     ]}
  end

  # The other half of the foreign key `questions.section_position` is in the
  # PostgreSQL schema: a membership naming a section that is not there. It is
  # checked in **both** directions, because a store handing back rows that
  # `to_rows/2` would have refused has handed back something that is not a
  # definition — and a published version is never analysed again, so nothing
  # downstream would say so until a respondent could not open a fill.
  #
  # Anything that is not `nil` or an ordinal the definition declares is
  # refused, negative and non-integer included. Those cannot come from
  # `EhSurveys.Question.new/1`, and they can come from a hand-built struct or a
  # store's own rows — where PostgreSQL would answer with a foreign-key
  # violation or a type error rather than with one of this contract's four
  # outcomes.
  defp section_references(memberships, declared) do
    errors =
      for {key, position} <- memberships, not member_of?(position, declared) do
        {key,
         {"is in section %{section}, and this definition declares %{declared}",
          [section: position, declared: declared]}}
      end

    if errors == [], do: :ok, else: {:error, errors}
  end

  defp member_of?(nil, _declared), do: true

  defp member_of?(position, declared) when is_integer(position),
    do: position >= 0 and position < declared

  defp member_of?(_position, _declared), do: false

  # Rebuilt as a list, so the ordinal a question names is the index it comes
  # back at. A gap would silently renumber every section after it and move
  # every question that named one, so it is refused rather than closed up.
  defp sections_from_rows(rows) when is_list(rows) do
    sorted = Enum.sort_by(rows, & &1.position)
    positions = Enum.map(sorted, & &1.position)

    if positions == Enum.to_list(0..(length(sorted) - 1)//1) do
      Normalize.collect(sorted, fn row ->
        case Section.new(%{title: row.title, description: row.description}) do
          {:ok, section} -> {:ok, [section]}
          {:error, errors} -> {:error, errors}
        end
      end)
    else
      {:error,
       [
         sections:
           {"are stored at %{positions}, and a definition's sections are numbered from zero " <>
              "with no gaps", [positions: positions]}
       ]}
    end
  end

  defp sections_from_rows(_rows), do: {:error, [sections: {"must be a list of stored rows", []}]}

  # --- questions, out --------------------------------------------------------

  defp question_rows(%Definition{questions: questions}, loaders) when is_list(questions) do
    questions
    |> Enum.with_index()
    |> Normalize.collect(fn {question, position} ->
      question_row(question, position, loaders)
    end)
  end

  defp question_rows(%Definition{}, _loaders) do
    {:error, [questions: {"must be a list of %{struct}", [struct: Question]}]}
  end

  defp question_row(%Question{type: type} = question, position, loaders)
       when is_struct(type) do
    if is_nil(FieldType.impl_for(type)) do
      {:error,
       [
         {question.key, {"has a type that does not implement %{protocol}", [protocol: FieldType]}}
       ]}
    else
      built = build_question_row(question, position, loaders)

      with {:ok, row} <- built, do: readable(row, type, loaders)
    end
  end

  defp question_row(%Question{} = question, _position, _loaders) do
    {:error, [{question.key, {"has no field type", []}}]}
  end

  defp question_row(other, _position, _loaders) do
    {:error, [questions: {"holds %{given}, which is not a question", [given: inspect(other)]}]}
  end

  defp build_question_row(%Question{type: type} = question, position, loaders) do
    name = FieldType.name(type)

    with {:ok, config} <- type_config(type, question.key),
         {:ok, {config, options}} <- split_options(name, config, question.key, loaders) do
      {:ok,
       %{
         key: question.key,
         position: position,
         section_position: question.section,
         type: name,
         label: question.label,
         hint: question.hint,
         gate: question.gate,
         config: config,
         options_present: not is_nil(FieldType.options(type)),
         options: options
       }}
    end
  end

  defp type_config(type, key) do
    case FieldType.config(type) do
      config when is_map(config) and not is_struct(config) ->
        {:ok, config}

      other ->
        {:error,
         [{key, {"stores %{given} as its configuration, not an object", [given: inspect(other)]}}]}
    end
  end

  # The one check that cannot be skipped: a type is written only if reading the
  # rows back produces the same type. It costs one load per question at write
  # time and it is the difference between a store that preserves configuration
  # and one that claims to.
  defp readable(row, type, loaders) do
    case load_type(row, loaders) do
      {:ok, ^type} ->
        {:ok, [row]}

      {:ok, _other} ->
        {:error,
         [
           {row.key,
            {"is a %{type} whose stored configuration does not read back as itself; " <>
               "its config/1 and from_config/1 are not inverses", [type: row.type]}}
         ]}

      {:error, error} ->
        {:error, [{row.key, error}]}
    end
  end

  defp split_options(name, config, key, loaders) do
    case Loader.option_keys(name, loaders) do
      {:ok, keys} ->
        with {:ok, options} <- extract(keys, config, key) do
          {:ok, {Map.drop(config, Map.values(keys)), options}}
        end

      :unknown ->
        {:ok, {config, []}}
    end
  end

  defp extract(keys, config, key) do
    [:choice, :row]
    |> Enum.filter(&is_map_key(keys, &1))
    |> Normalize.collect(fn kind ->
      option_rows(kind, Map.get(config, Map.fetch!(keys, kind)), key)
    end)
  end

  defp option_rows(_kind, nil, _key), do: {:ok, []}

  defp option_rows(kind, list, key) when is_list(list) do
    list
    |> Enum.with_index()
    |> Normalize.collect(fn {option, position} -> option_row(kind, option, position, key) end)
  end

  defp option_rows(_kind, _other, key) do
    {:error, [{key, {"declares an option group that is not a list", []}}]}
  end

  defp option_row(kind, %{"value" => value, "label" => label}, position, _key)
       when is_binary(value) and value != "" and is_binary(label) and label != "" do
    {:ok, [%{kind: kind, position: position, value: value, label: label}]}
  end

  defp option_row(_kind, _option, _position, key) do
    {:error, [{key, {"has an option that is not %{shape}", [shape: ~s({"value", "label"})]}}]}
  end

  # --- questions, in ---------------------------------------------------------

  defp questions_from_rows(rows, loaders) when is_list(rows) do
    rows
    |> Enum.sort_by(& &1.position)
    |> Normalize.collect(fn row ->
      with {:ok, type} <- load_row_type(row, loaders),
           {:ok, gate} <- question_gate(row) do
        case Question.new(%{
               key: row.key,
               label: row.label,
               hint: row.hint,
               gate: gate,
               type: type,
               section: row.section_position
             }) do
          {:ok, question} -> {:ok, [question]}
          {:error, errors} -> {:error, errors}
        end
      end
    end)
  end

  defp questions_from_rows(_rows, _loaders) do
    {:error, [questions: {"must be a list of stored rows", []}]}
  end

  defp question_gate(row), do: Normalize.member(row.gate, Gate.gates(), row.key)

  defp load_row_type(row, loaders) do
    case load_type(row, loaders) do
      {:ok, type} -> {:ok, type}
      {:error, error} -> {:error, [{row.key, error}]}
    end
  end

  # --- edges, out ------------------------------------------------------------

  defp edge_rows(%Definition{edges: edges}, keys)
       when is_map(edges) and not is_struct(edges) do
    edges
    |> Enum.sort_by(&elem(&1, 0))
    |> Normalize.collect(fn {from_key, list} -> node_edge_rows(from_key, list, keys) end)
  end

  defp edge_rows(%Definition{}, _keys) do
    {:error, [edges: {"must map question keys to ordered edge lists", []}]}
  end

  defp node_edge_rows(from_key, list, keys) when is_list(list) do
    if MapSet.member?(keys, from_key) do
      list
      |> Enum.with_index()
      |> Normalize.collect(fn {attrs, position} -> edge_row(from_key, attrs, position, keys) end)
    else
      {:error, [{from_key, {"has edges and is not a question of this definition", []}}]}
    end
  end

  defp node_edge_rows(from_key, _list, _keys) do
    {:error, [{from_key, {"must carry an ordered list of edges", []}}]}
  end

  defp edge_row(from_key, attrs, position, keys) when is_map(attrs) and not is_struct(attrs) do
    with :ok <- edge_attributes(from_key, attrs, position),
         {:ok, target} <- edge_target(from_key, attrs, position, keys),
         {:ok, guard, dependencies} <- edge_guard(from_key, attrs, position, keys) do
      {:ok,
       [
         Map.merge(target, %{
           from_key: from_key,
           position: position,
           guard: guard,
           dependencies: dependencies
         })
       ]}
    end
  end

  defp edge_row(from_key, _attrs, position, _keys) do
    {:error, [{from_key, edge_error(position, "is not a map of edge attributes", [])}]}
  end

  # Rejected rather than dropped. An attribute this library cannot store is
  # part of a definition somebody wrote, and a store that quietly loses it
  # returns a different form from the one that went in.
  defp edge_attributes(from_key, attrs, position) do
    case Enum.sort(Map.keys(attrs)) -- [:guard, :target] do
      [] ->
        :ok

      [key | _rest] ->
        {:error,
         [
           {from_key,
            edge_error(position, "carries the unsupported attribute %{attribute}", attribute: key)}
         ]}
    end
  end

  defp edge_target(from_key, attrs, position, keys) do
    case Map.get(attrs, :target) do
      {:node, to_key} ->
        if MapSet.member?(keys, to_key) do
          {:ok, %{to_key: to_key, terminal: nil}}
        else
          {:error,
           [
             {from_key,
              edge_error(position, "targets %{target}, which is not a question of this definition",
                target: to_key
              )}
           ]}
        end

      {:terminal, terminal} when is_binary(terminal) and terminal != "" ->
        {:ok, %{to_key: nil, terminal: terminal}}

      other ->
        {:error,
         [
           {from_key,
            edge_error(position, "targets %{target}, and a target is a node or a named terminal",
              target: inspect(other)
            )}
         ]}
    end
  end

  defp edge_guard(_from_key, attrs, _position, _keys) when not is_map_key(attrs, :guard),
    do: {:ok, nil, []}

  defp edge_guard(_from_key, %{guard: nil}, _position, _keys), do: {:ok, nil, []}

  defp edge_guard(from_key, %{guard: guard}, position, keys) when is_list(guard) do
    case Expr.parse(guard) do
      {:ok, parsed} ->
        references = Expr.references(parsed)

        case Enum.reject(references, &MapSet.member?(keys, &1)) do
          [] ->
            {:ok, guard, references}

          [reference | _rest] ->
            {:error,
             [
               {from_key,
                edge_error(
                  position,
                  "consults %{reference}, which is not a question of this definition",
                  reference: reference
                )}
             ]}
        end

      {:error, {message, options}} ->
        {:error, [{from_key, edge_error(position, message, options)}]}
    end
  end

  defp edge_guard(from_key, %{guard: _other}, position, _keys) do
    {:error,
     [{from_key, edge_error(position, "carries a guard that is not an expression array", [])}]}
  end

  defp edge_error(position, message, options) do
    {"edge %{edge} " <> message, [{:edge, position} | options]}
  end

  # --- edges, in -------------------------------------------------------------

  defp edges_from_rows(rows) when is_list(rows) do
    edges =
      rows
      |> Enum.group_by(& &1.from_key)
      |> Map.new(fn {from_key, node_rows} ->
        {from_key, node_rows |> Enum.sort_by(& &1.position) |> Enum.map(&edge_attrs/1)}
      end)

    {:ok, edges}
  end

  defp edges_from_rows(_rows), do: {:error, [edges: {"must be a list of stored rows", []}]}

  defp edge_attrs(row) do
    target =
      case {row.to_key, row.terminal} do
        {nil, terminal} -> {:terminal, terminal}
        {to_key, _terminal} -> {:node, to_key}
      end

    if is_nil(row.guard), do: %{target: target}, else: %{target: target, guard: row.guard}
  end

  # --- small conversions -----------------------------------------------------

  # Validated rather than pattern-matched loosely: a value the constructor
  # would have refused reaches this only on a struct somebody edited, and
  # writing `nil` for it would silently drop a retention obligation.
  defp unit(nil, _tag, _field), do: {:ok, nil}

  defp unit({tag, amount}, tag, _field) when is_integer(amount) and amount > 0,
    do: {:ok, amount}

  defp unit(value, tag, field) do
    {:error,
     [
       {field,
        {"is %{given}, and must be nil or %{shape}",
         [given: inspect(value), shape: "{#{inspect(tag)}, positive integer}"]}}
     ]}
  end

  defp pack(_tag, nil), do: nil
  defp pack(tag, amount), do: {tag, amount}
end
