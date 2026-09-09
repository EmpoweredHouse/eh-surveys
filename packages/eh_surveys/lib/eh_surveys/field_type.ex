defprotocol EhSurveys.FieldType do
  @moduledoc """
  What every field type can do, dispatched on the struct that is the type.

  A field type is a **struct with an implementation of this protocol**, not an
  atom in a registry. A host adds a type by defining a struct and a `defimpl`;
  there is no configuration to edit, no supervision tree to touch and no list
  in this library to append to. That is the whole extensibility story for
  types, and it is why this is a protocol rather than a behaviour with a
  dispatch table.

  The struct holds the type's own tail — a `select_one`'s options, a `number`'s
  bounds — which is exactly what `questions.config` stores. Everything a
  question has regardless of its type — key, label, hint, gate — belongs to
  `EhSurveys.Question` and is a column.

  ## The seven functions

    * `name/1` — the stable string stored in `questions.type` and written into
      the payload (`spec/canon-v1.md` §6.5). It is part of the record forever,
      so it is the type's own decision rather than a derivation from the module
      name.
    * `config/1` — the type's own tail, in the shape its `from_config/1` reads
      it back from. `name/1` says what a stored row is called and this says
      what it holds, so a type that can be loaded can also be written.
    * `solicits_answer?/1` — false for `statement` and `signature`, which
      produce no entry in `answers` at all (§6.4.2).
    * `guard_operators/1` — declarative operator-to-literal-kind compatibility
      for the single flow evaluator; an empty map supports presence only.
    * `cast/2` — a value from a respondent to a value this type accepts.
    * `canonical_value/2` — a cast value to the shape §6.4 requires. Still an
      Elixir term; turning it into bytes is `canon-v1`'s job and arrives with
      `M11`.
    * `options/1` — the options in presentation order, or `nil` for a type that
      has none (§6.5.4).

  ## Casting is not normalisation

  `cast/2` accepts the values a type genuinely means, not every spelling a
  medium might deliver. Turning a voice line's "yeah" into `true` is
  `EhSurveys.Channel.normalize/2`, once per medium — so *N* types and *M* media
  cost *N + M* implementations rather than *N × M*.
  """

  @typedoc "A cast value, or the reason a raw value was refused."
  @type cast_result :: {:ok, term()} | {:error, {String.t(), keyword()}}

  @doc "The stable type name, as stored and as written into the payload."
  @spec name(t()) :: String.t()
  def name(field)

  @doc """
  The type's own tail, as `questions.config` stores it.

  The exact inverse of the type module's `from_config/1`: loading the map this
  returns must produce this type again, with nothing lost. `EhSurveys.Store`
  checks that per write rather than trusting it, because a type it cannot read
  back is a definition it must not store.

  Values must be the ones JSON and `jsonb` carry — booleans, numbers, strings,
  lists and maps with string keys — because that is the column. A `Date`, a
  `Regex` or an atom is written in the textual form `from_config/1` accepts.
  Option lists belong here too: `EhSurveys.Store` normalises the option groups
  a stored type declares into `question_options` rows and puts them back on the
  way in, so a type states its configuration once and in one shape.
  """
  @spec config(t()) :: map()
  def config(field)

  @doc "Whether this type contributes a value to `answers` at all."
  @spec solicits_answer?(t()) :: boolean()
  def solicits_answer?(field)

  @doc "Casts a raw value from a respondent, or says why it cannot be."
  @spec cast(t(), term()) :: cast_result()
  def cast(field, raw)

  @doc """
  A cast value in the shape `spec/canon-v1.md` §6.4 requires.

  Raises for a type that solicits no answer: reaching it means the caller
  ignored `solicits_answer?/1`, and a silent `nil` would put a member into
  `answers` that §6.4.2 forbids.
  """
  @spec canonical_value(t(), term()) :: term()
  def canonical_value(field, value)

  @doc """
  Guard compatibility as a map from operator atoms to non-empty lists of literal
  kinds (`:boolean`, `:integer`, `:decimal`, `:string`). An omitted operator is
  forbidden. Presence operators are always supported and are not declared.
  Values must already have the canonical scalar, list or grid shape understood
  by the flow evaluator; this callback never supplies executable guard code.
  `EhSurveys.Flow.GuardSupport.validate/1` checks declarations before use.
  """
  @spec guard_operators(t()) :: map()
  def guard_operators(field)

  @doc "The options in presentation order, or `nil` for a type without any."
  @spec options(t()) :: [EhSurveys.FieldType.Option.t()] | nil
  def options(field)
end
