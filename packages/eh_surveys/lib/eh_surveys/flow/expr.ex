defmodule EhSurveys.Flow.Expr do
  @moduledoc """
  The guard language of `spec/flow-v1.md` §4, and the three-valued evaluation
  of §5.

  A guard is a tagged list, serialisable without loss as JSON, and §4.1.1 is
  the complete grammar — there is no user-defined operator and no reference to
  host code, because a definition is data and must stay evaluable by a second
  implementation and by a future reader holding only the document. `parse/1`
  refuses anything outside it, which is why a graph carries a parsed guard
  rather than the list it arrived as.

  ## Three values, and why the third one matters

  A guard evaluates to `true`, `false` or `:unknown`, and `:unknown` means
  **not yet determinable** — the guard depends on an answer that was not given.
  §5.1.3 calls collapsing it to `false` the single most common way an
  implementation of that document would be wrong, and the reason is that the
  defect does not look like one: the form advances past a question whose
  condition had merely not been reached, and it surfaces months later as
  missing data rather than as an error.

  `:unknown` does not select an edge (§5.5.2). It falls through to the next,
  and the mandatory unguarded last edge (§3.2.4) makes that total.

  ## No arithmetic

  §4.4: no addition, no comparison of one answer against another, no computed
  threshold. That is an exclusion with a reason — arithmetic over answers pulls
  number formatting into the decision path, and two implementations that format
  numbers differently would produce two different paths, and therefore two
  different records, from the same answers.

  ## Type compatibility is decided before evaluation

  §4.3.1's table is checked by `check/2` when the graph is compiled, against
  the type each referenced question declares. A question whose type is not
  declared is **untyped**, and an untyped node's guards are checked for grammar
  and references but not for type compatibility: the table cannot be consulted
  for a type nobody stated. A published definition always states one, and
  `M14`'s analyser makes an unstated type an error at publish.

  A type this table has no row for — one a host registered — is refused rather
  than waved through, which is the fail-closed direction. `M15` moves the
  question from this table onto the field type itself, and a host type becomes
  usable in a guard then.
  """

  alias EhSurveys.Flow.Error
  alias EhSurveys.Key

  @comparisons %{
    "eq" => :eq,
    "ne" => :ne,
    "lt" => :lt,
    "lte" => :lte,
    "gt" => :gt,
    "gte" => :gte
  }

  @memberships %{"in" => :in, "not_in" => :not_in}

  @presence %{"answered" => :answered, "blank" => :blank}

  @orderings [:lt, :lte, :gt, :gte]

  # §4.3.1, one row per question type. A cell the table marks `—` is simply
  # absent here, so an operator a type does not support has no entry and is
  # refused by the same lookup that finds the permitted literal kinds.
  @booleans %{eq: [:boolean], ne: [:boolean]}

  @strings %{eq: [:string], ne: [:string], in: [:string], not_in: [:string]}

  @ordered_strings Map.merge(@strings, %{
                     lt: [:string],
                     lte: [:string],
                     gt: [:string],
                     gte: [:string]
                   })

  @numbers %{
    eq: [:integer, :decimal],
    ne: [:integer, :decimal],
    lt: [:integer, :decimal],
    lte: [:integer, :decimal],
    gt: [:integer, :decimal],
    gte: [:integer, :decimal],
    in: [:integer, :decimal],
    not_in: [:integer, :decimal]
  }

  @integers Map.new(@numbers, fn {op, _kinds} -> {op, [:integer]} end)

  @multi_valued %{contains: [:string]}

  @table %{
    "boolean" => @booleans,
    "consent" => @booleans,
    "text" => @strings,
    "long_text" => @strings,
    "number" => @numbers,
    "scale" => @integers,
    "date" => @ordered_strings,
    "time" => @ordered_strings,
    "select_one" => @strings,
    "select_many" => @multi_valued,
    "ranking" => @multi_valued,
    "grid" => @multi_valued,
    "attachment" => %{},
    "signature" => %{},
    "statement" => %{}
  }

  @typedoc "A literal, per §4.1.1: `null`, a boolean, a number or a string."
  @type literal :: nil | boolean() | number() | String.t()

  @typedoc "A parsed guard. Produced by `parse/1` and by nothing else."
  @type t ::
          {:cmp, atom(), String.t(), literal()}
          | {:member, atom(), String.t(), [literal()]}
          | {:contains, String.t(), literal()}
          | {:presence, atom(), String.t()}
          | {:all, [t()]}
          | {:any, [t()]}
          | {:not, t()}

  @typedoc "The three values of §5.1.1."
  @type value :: boolean() | :unknown

  @typedoc "A message and the values it interpolates, as a changeset uses."
  @type error :: {String.t(), keyword()}

  @typedoc """
  What a referenced question declares: its stable type name, and its option
  values in presentation order. `nil` in either position means undeclared,
  and an undeclared type is not checked against §4.3.1.
  """
  @type metadata :: %{type: String.t() | nil, options: [String.t()] | nil}

  @doc """
  The question types §4.3.1 defines guard operators for, sorted.

  A type outside this list has no row in the table, so `check/2` refuses a
  comparison, membership or containment guard against it.

  ## Examples

      iex> "select_many" in EhSurveys.Flow.Expr.typed()
      true

  """
  @spec typed() :: [String.t()]
  def typed, do: @table |> Map.keys() |> Enum.sort()

  @doc """
  Parses a guard, or says why it is not one.

  ## Examples

      iex> EhSurveys.Flow.Expr.parse(["eq", "is_adult", false])
      {:ok, {:cmp, :eq, "is_adult", false}}

      iex> EhSurveys.Flow.Expr.parse(["gt", ["add", "age", 1], 5])
      {:error, {"a reference is a question key, not %{ref}", [ref: ["add", "age", 1]]}}

      iex> EhSurveys.Flow.Expr.parse(["in", "colour", []])
      {:error, {"a membership list must be non-empty", []}}

  """
  @spec parse(term()) :: {:ok, t()} | {:error, error()}
  def parse(["not", operand]) do
    with {:ok, parsed} <- parse(operand), do: {:ok, {:not, parsed}}
  end

  def parse(["all", operands]) when is_list(operands), do: connective(:all, operands)

  def parse(["any", operands]) when is_list(operands), do: connective(:any, operands)

  def parse([op, ref]) when is_map_key(@presence, op) do
    with {:ok, ref} <- reference(ref), do: {:ok, {:presence, Map.fetch!(@presence, op), ref}}
  end

  def parse([op, ref, list]) when is_map_key(@memberships, op) and is_list(list) do
    with {:ok, ref} <- reference(ref),
         {:ok, list} <- membership_list(list) do
      {:ok, {:member, Map.fetch!(@memberships, op), ref, list}}
    end
  end

  def parse(["contains", ref, literal]) do
    with {:ok, ref} <- reference(ref),
         {:ok, literal} <- literal(literal) do
      {:ok, {:contains, ref, literal}}
    end
  end

  def parse([op, ref, literal]) when is_map_key(@comparisons, op) do
    with {:ok, ref} <- reference(ref),
         {:ok, literal} <- literal(literal) do
      {:ok, {:cmp, Map.fetch!(@comparisons, op), ref, literal}}
    end
  end

  def parse(guard), do: {:error, {"%{guard} is not a guard in the grammar", [guard: guard]}}

  @doc """
  The keys a guard depends on, sorted and without repeats.

  This is what `flow_edge_deps` is built from in `M16`: `docs/design.md` §2.4
  keeps the guard itself as `jsonb` precisely because there is nothing to query
  across expression trees, and extracts the one queryable part — which
  questions an edge consults — as rows, so integrity is a foreign key.

  ## Examples

      iex> {:ok, guard} = EhSurveys.Flow.Expr.parse(
      ...>   ["any", [["eq", "b", 1], ["blank", "a"], ["eq", "b", 2]]])
      iex> EhSurveys.Flow.Expr.references(guard)
      ["a", "b"]

  """
  @spec references(t()) :: [String.t()]
  def references(expr), do: expr |> refs([]) |> Enum.uniq() |> Enum.sort()

  @doc """
  Checks a guard against §4.3.1 and §4.3.2, given what each referenced question
  declares.

  A reference absent from `metadata`, or one whose `:type` is `nil`, is
  untyped and is not checked: the table cannot be consulted for a type nobody
  stated. Where options are declared, a string literal must be one of them
  (§4.3.2) — a condition comparing against a value the question does not offer
  can never hold.
  """
  @spec check(t(), %{optional(String.t()) => metadata()}) :: :ok | {:error, error()}
  def check({:presence, _op, _ref}, _metadata), do: :ok

  def check({:not, operand}, metadata), do: check(operand, metadata)

  def check({connective, operands}, metadata) when connective in [:all, :any] do
    Enum.reduce_while(operands, :ok, fn operand, :ok ->
      case check(operand, metadata) do
        :ok -> {:cont, :ok}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
  end

  def check({:cmp, op, ref, literal}, metadata), do: leaf(op, ref, [literal], metadata)

  def check({:contains, ref, literal}, metadata), do: leaf(:contains, ref, [literal], metadata)

  def check({:member, op, ref, list}, metadata), do: leaf(op, ref, list, metadata)

  @doc """
  Evaluates a guard against the answers **as recorded**, returning one of the
  three values of §5.1.1.

  `nil` is the absent guard of an unguarded edge and evaluates to `true`
  (§5.5.1).

  A key missing from `answers` is unanswered, and §2.2 is what makes that the
  right map to pass: a question presented and then skipped or refused is
  unanswered, whatever a draft may still be holding for it. `answered/1` and
  `blank/1` are total and never answer `:unknown` (§5.4.1); every other leaf
  answers `:unknown` for a key that is not there (§5.3.1).

  `all` stops at the first `false` and `any` at the first `true`, which §5.2.5
  permits because neither can change the result. Neither stops at an
  `:unknown`, because a later `false` would turn an `all` from `:unknown` into
  `false`.

  Raises `EhSurveys.Flow.Error` for the comparison §5.3.4 says cannot arise —
  see that module for why this one condition is raised rather than returned.

  ## Examples

      iex> {:ok, guard} = EhSurveys.Flow.Expr.parse(["eq", "is_adult", true])
      iex> EhSurveys.Flow.Expr.evaluate(guard, %{"is_adult" => true})
      true

      iex> {:ok, guard} = EhSurveys.Flow.Expr.parse(["not", ["eq", "is_adult", true]])
      iex> EhSurveys.Flow.Expr.evaluate(guard, %{})
      :unknown

      iex> {:ok, guard} = EhSurveys.Flow.Expr.parse(["blank", "is_adult"])
      iex> EhSurveys.Flow.Expr.evaluate(guard, %{})
      true

  """
  @spec evaluate(t() | nil, %{optional(String.t()) => term()}) :: value()
  def evaluate(nil, _answers), do: true

  def evaluate({:presence, :answered, ref}, answers), do: Map.has_key?(answers, ref)

  def evaluate({:presence, :blank, ref}, answers), do: not Map.has_key?(answers, ref)

  def evaluate({:not, operand}, answers) do
    case evaluate(operand, answers) do
      :unknown -> :unknown
      value -> not value
    end
  end

  def evaluate({:all, operands}, answers), do: conjoin(operands, answers, false)

  def evaluate({:any, operands}, answers), do: disjoin(operands, answers, false)

  def evaluate({:cmp, op, ref, literal}, answers) do
    with {:ok, answer} <- fetch(answers, ref), do: compare(op, answer, literal, ref)
  end

  def evaluate({:member, op, ref, list}, answers) do
    with {:ok, answer} <- fetch(answers, ref) do
      Enum.each(list, &compatible!(answer, &1, ref))
      member? = Enum.any?(list, &equal?(answer, &1))
      if op == :in, do: member?, else: not member?
    end
  end

  def evaluate({:contains, ref, literal}, answers) do
    with {:ok, answer} <- fetch(answers, ref), do: contains?(answer, literal, ref)
  end

  defp connective(tag, operands) do
    Enum.reduce_while(operands, {:ok, []}, fn operand, {:ok, acc} ->
      case parse(operand) do
        {:ok, parsed} -> {:cont, {:ok, [parsed | acc]}}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
    |> case do
      {:ok, reversed} -> {:ok, {tag, Enum.reverse(reversed)}}
      {:error, error} -> {:error, error}
    end
  end

  defp reference(ref) do
    if Key.valid?(ref) do
      {:ok, ref}
    else
      {:error, {"a reference is a question key, not %{ref}", [ref: ref]}}
    end
  end

  defp membership_list([]), do: {:error, {"a membership list must be non-empty", []}}

  defp membership_list(list) do
    Enum.reduce_while(list, {:ok, []}, fn item, {:ok, acc} ->
      case literal(item) do
        {:ok, literal} -> {:cont, {:ok, [literal | acc]}}
        {:error, error} -> {:halt, {:error, error}}
      end
    end)
    |> case do
      {:ok, reversed} -> {:ok, Enum.reverse(reversed)}
      {:error, error} -> {:error, error}
    end
  end

  defp literal(value) when is_nil(value) or is_boolean(value), do: {:ok, value}

  defp literal(value) when is_number(value) or is_binary(value), do: {:ok, value}

  defp literal(value), do: {:error, {"%{value} is not a literal", [value: value]}}

  defp refs({tag, _op, ref}, acc) when tag == :presence, do: [ref | acc]
  defp refs({:cmp, _op, ref, _literal}, acc), do: [ref | acc]
  defp refs({:member, _op, ref, _list}, acc), do: [ref | acc]
  defp refs({:contains, ref, _literal}, acc), do: [ref | acc]
  defp refs({:not, operand}, acc), do: refs(operand, acc)

  defp refs({connective, operands}, acc) when connective in [:all, :any],
    do: Enum.reduce(operands, acc, &refs/2)

  # A reference nothing declares anything about is untyped, and so is one whose
  # declaration states no type. A declaration that is not a map is neither:
  # answering `:ok` for it would be checking nothing while reporting that the
  # check passed.
  defp leaf(op, ref, literals, metadata) do
    case Map.get(metadata, ref) do
      nil ->
        :ok

      declared when is_map(declared) ->
        declared_leaf(op, ref, literals, Map.get(declared, :type), Map.get(declared, :options))

      declared ->
        {:error,
         {"%{ref} declares %{declared}, which is not what a question declares",
          [ref: ref, declared: declared]}}
    end
  end

  defp declared_leaf(_op, _ref, _literals, nil, _options), do: :ok

  defp declared_leaf(op, ref, literals, type, options),
    do: typed_leaf(op, ref, literals, type, options)

  defp typed_leaf(op, ref, literals, type, options) do
    with {:ok, operators} <- row(type, op, ref),
         {:ok, kinds} <- operator(operators, op, type, ref),
         :ok <- kinds(literals, kinds, op, ref) do
      declared_options(literals, options, ref)
    end
  end

  defp row(type, op, ref) do
    case Map.fetch(@table, type) do
      {:ok, operators} ->
        {:ok, operators}

      :error ->
        {:error,
         {"no guard operators are defined for the type %{type} of %{ref}",
          [type: type, ref: ref, op: op]}}
    end
  end

  defp operator(operators, op, type, ref) do
    case Map.fetch(operators, op) do
      {:ok, kinds} ->
        {:ok, kinds}

      :error ->
        {:error,
         {"%{op} is not defined for %{ref}, which is a %{type}", [op: op, ref: ref, type: type]}}
    end
  end

  # `Enum.find/2` would answer `nil` both for "no literal is wrong" and for
  # "the wrong literal is `null`", and §4.1.1 makes `null` a literal. Filtering
  # keeps the two apart.
  defp kinds(literals, kinds, op, ref) do
    case Enum.filter(literals, &(kind(&1) not in kinds)) do
      [] ->
        :ok

      [literal | _rest] ->
        {:error,
         {"%{literal} is not comparable with %{ref} under %{op}",
          [literal: literal, ref: ref, op: op]}}
    end
  end

  defp declared_options(_literals, nil, _ref), do: :ok

  defp declared_options(literals, options, ref) when is_list(options) do
    case Enum.filter(literals, &(is_binary(&1) and &1 not in options)) do
      [] ->
        :ok

      [literal | _rest] ->
        {:error,
         {"%{literal} is not one of the options %{ref} declares",
          [literal: literal, ref: ref, options: options]}}
    end
  end

  defp declared_options(_literals, options, ref),
    do: {:error, {"the options of %{ref} must be a list", [ref: ref, options: options]}}

  defp kind(value) when is_boolean(value), do: :boolean
  defp kind(value) when is_integer(value), do: :integer
  defp kind(value) when is_float(value), do: :decimal
  defp kind(value) when is_binary(value), do: :string
  defp kind(nil), do: :null

  defp conjoin([], _answers, unknown?), do: if(unknown?, do: :unknown, else: true)

  defp conjoin([operand | rest], answers, unknown?) do
    case evaluate(operand, answers) do
      false -> false
      :unknown -> conjoin(rest, answers, true)
      true -> conjoin(rest, answers, unknown?)
    end
  end

  defp disjoin([], _answers, unknown?), do: if(unknown?, do: :unknown, else: false)

  defp disjoin([operand | rest], answers, unknown?) do
    case evaluate(operand, answers) do
      true -> true
      :unknown -> disjoin(rest, answers, true)
      false -> disjoin(rest, answers, unknown?)
    end
  end

  defp fetch(answers, ref) do
    case Map.fetch(answers, ref) do
      {:ok, answer} -> {:ok, answer}
      :error -> :unknown
    end
  end

  defp compare(:eq, answer, literal, ref) do
    compatible!(answer, literal, ref)
    equal?(answer, literal)
  end

  defp compare(:ne, answer, literal, ref) do
    compatible!(answer, literal, ref)
    not equal?(answer, literal)
  end

  defp compare(op, answer, literal, _ref)
       when op in @orderings and is_number(answer) and is_number(literal),
       do: ordered(op, answer, literal)

  defp compare(op, answer, literal, _ref)
       when op in @orderings and is_binary(answer) and is_binary(literal),
       do: ordered(op, answer, literal)

  defp compare(op, answer, literal, ref) do
    Error.raise!(
      "5.3.4",
      "#{op} between #{category(answer)} and #{category(literal)} is undefined, " <>
        "and #{ref} should have been rejected when the graph was compiled"
    )
  end

  defp ordered(:lt, answer, literal), do: answer < literal
  defp ordered(:lte, answer, literal), do: answer <= literal
  defp ordered(:gt, answer, literal), do: answer > literal
  defp ordered(:gte, answer, literal), do: answer >= literal

  defp compatible!(answer, literal, _ref)
       when (is_number(answer) and is_number(literal)) or
              (is_boolean(answer) and is_boolean(literal)) or
              (is_binary(answer) and is_binary(literal)),
       do: :ok

  defp compatible!(answer, literal, ref) do
    Error.raise!(
      "5.3.4",
      "#{category(answer)} and #{category(literal)} for #{ref} have incompatible types; " <>
        "the input should have been checked before the compiled guard was evaluated"
    )
  end

  defp category(value) when is_binary(value), do: "string"
  defp category(value) when is_number(value), do: "number"
  defp category(value) when is_boolean(value), do: "boolean"
  defp category(value) when is_list(value), do: "list"
  defp category(value) when is_map(value), do: "map"
  defp category(nil), do: "null"
  defp category(_value), do: "unsupported value"

  # Numbers compare by value, per §4.3.4: an integer answer and a decimal
  # literal of the same magnitude are the same number. Everything else compares
  # structurally, which keeps `true` and `1` distinct.
  defp equal?(answer, literal) when is_number(answer) and is_number(literal),
    do: answer == literal

  defp equal?(answer, literal), do: answer === literal

  # §5.3.3. A grid answer is an object of row key to value, so what it
  # "includes" is what was chosen in its rows, not the row keys.
  defp contains?(answer, literal, ref) when is_list(answer) do
    Enum.each(answer, &compatible!(&1, literal, ref))
    Enum.any?(answer, &equal?(&1, literal))
  end

  defp contains?(answer, literal, ref) when is_map(answer) do
    answer |> Map.values() |> List.flatten() |> contains?(literal, ref)
  end

  defp contains?(answer, literal, ref) do
    Error.raise!(
      "5.3.4",
      "contains #{category(literal)} against the single-valued answer " <>
        "#{category(answer)} for #{ref} is undefined, and should have been " <>
        "rejected when the graph was compiled"
    )
  end
end
