defmodule EhSurveys.Grant do
  @moduledoc """
  What a host says when it authorises an action: who is acting, how they were
  identified, what they are scoped to, and whether they get more than one go.

  A grant is the **whole** of what this library learns from an authorisation.
  It carries no user, no session, no role and no permission set, because
  `docs/design.md` §3 separates three concerns and the library owns exactly one
  of them: it asks, and the host answers. What comes back is attribution — the
  things that end up on the record — and two constraints the library can
  enforce without knowing what they mean.

  ## Anonymous is legal, and it is not free

  `subject_ref: nil` is a valid grant: a public satisfaction survey has no
  subject and inventing one would be worse than admitting it. What anonymity is
  not compatible with is the signed tiers. A signature whose signatory cannot
  be identified is not a documentary-form signature, so permitting the
  combination would let a host believe it holds evidence it does not.
  `check/2` is where that is refused, because it needs the definition and a
  grant on its own does not know one.

  ## `identity_method` is a string, and it is required

  It is required at every level for the reason `EhSurveys.Submission` gives:
  a library cannot supply an identity process, but it can refuse to let the
  field be forgotten. It is a **string** because the record's is
  (`spec/canon-v1.md` §6.1), and a grant that carried an atom would have to be
  stringified on the way into the payload — after which two grants that were
  different values would produce one record, and reading the record back would
  have to turn a column into an atom. `docs/design.md` showed an atom in an
  example; ADR 0015 records the correction.

  ## One response per person, without knowing what a person is

    * `:none` — as many responses as the host authorises. The default.
    * `:subject` — one per `subject_ref`, which therefore requires one.
    * `{:key, digest}` — one per an opaque key the host computed. The library
      enforces it and never learns what it means; a host that wants one per
      household, per device or per case number supplies the digest and keeps
      the meaning.

  Enforcing it is `EhSurveys.Store`'s: a constraint in the same transaction as
  the record is the only version of this that holds under concurrency.

  ## Examples

      iex> EhSurveys.Grant.new(subject_ref: "u_8f3a", identity_method: "oauth_google")
      {:ok,
       %EhSurveys.Grant{
         subject_ref: "u_8f3a",
         operator_ref: nil,
         identity_method: "oauth_google",
         scope: nil,
         one_per: :none
       }}

      iex> EhSurveys.Grant.new(identity_method: "public", one_per: :subject)
      {:error, [one_per: {"is %{setting}, and this grant has no subject to be one per",
       [setting: :subject]}]}

  """

  alias EhSurveys.Assurance
  alias EhSurveys.Definition
  alias EhSurveys.Store.Scope

  @enforce_keys [:identity_method]

  defstruct [:subject_ref, :operator_ref, :identity_method, scope: nil, one_per: :none]

  @typedoc """
  How many responses this grant is good for. See the module documentation.
  """
  @type one_per :: :none | :subject | {:key, String.t()}

  @typedoc "An error in the shape a changeset uses, as the rest of the library returns."
  @type error :: {atom(), {String.t(), keyword()}}

  @type t :: %__MODULE__{
          subject_ref: String.t() | nil,
          operator_ref: String.t() | nil,
          identity_method: String.t(),
          scope: map() | nil,
          one_per: one_per()
        }

  @doc """
  Builds a grant, refusing anything a record could not carry.

  Raises `ArgumentError` when `identity_method` is missing altogether: a grant
  that does not say how the host identified anybody is not an authorisation,
  and defaulting it would put a value nobody chose onto every record made under
  it.
  """
  @spec new(keyword() | map()) :: {:ok, t()} | {:error, [error()]}
  def new(attrs) do
    grant = struct!(__MODULE__, attrs)

    case validate(grant) do
      [] -> {:ok, grant}
      errors -> {:error, errors}
    end
  end

  @doc """
  Whether a term is a grant that this library would have built.

  A struct can be assembled by hand, so anything that accepts one from outside
  — `EhSurveys.Access` accepting what a host adapter returned — asks this
  rather than pattern-matching `%Grant{}`. A grant nobody validated is how an
  invalid `one_per` reaches a unique index.

  ## Examples

      iex> {:ok, grant} = EhSurveys.Grant.new(identity_method: "public")
      iex> EhSurveys.Grant.valid?(grant)
      true

      iex> EhSurveys.Grant.valid?(%EhSurveys.Grant{identity_method: ""})
      false

  """
  @spec valid?(term()) :: boolean()
  def valid?(%__MODULE__{} = grant), do: validate(grant) == []
  def valid?(_term), do: false

  @doc """
  Every reason a term is not a grant this library would have built.

  `[]` for a valid one. Separate from `valid?/1` because a caller reporting a
  host adapter's mistake needs to say which field was wrong.
  """
  @spec errors(term()) :: [error()]
  def errors(%__MODULE__{} = grant), do: validate(grant)

  def errors(_term), do: [grant: {"must be an %{struct}", [struct: __MODULE__]}]

  @doc """
  Whether this grant may fill this definition.

  Three rules, and they are the ones a grant cannot check alone because each
  needs the definition.

  The first is the ladder's: an **anonymous** grant against a definition at
  `:signed` or above. `EhSurveys.Assurance` decides what "or above" means, so
  the rule follows the ladder rather than a second list of levels that could
  drift from it.

  The other two are the form's own demand, `subject_required`
  (`EhSurveys.Definition`): `:required` refuses a grant with no `subject_ref`,
  and `:forbidden` refuses one that carries a `subject_ref`, because the form
  promised anonymity and the record would identify somebody it promised not
  to. They are here rather than anywhere else because this is already the
  place both `EhSurveys.Draft.new/1` and `EhSurveys.Submission.complete/2`
  ask, so a declaration is checked when a fill opens and again when it
  completes without a third rule existing.

  `:forbidden` at `:signed` or above never reaches here: it contradicts the
  level and `EhSurveys.Definition.publish/2` refuses it while the author can
  still fix it.

  A presence check is all this is. `subject_ref: "anonymous"` passes
  `:required`, and `EhSurveys.Definition` says at length why the member is
  worth having anyway.

  Everything else about whether a fill is permitted was already answered by the
  host when it produced the grant. This is not a second authorisation.

  ## Examples

      iex> {:ok, grant} = EhSurveys.Grant.new(identity_method: "public")
      iex> {:ok, definition} = EhSurveys.Definition.new(
      ...>   slug: "intake", kind: :survey, assurance: :plain, signature_required: :none)
      iex> EhSurveys.Grant.check(grant, definition)
      :ok

  """
  @spec check(t(), Definition.t() | Assurance.level()) :: :ok | {:error, [error()]}
  def check(%__MODULE__{} = grant, definition) do
    level = Assurance.level!(definition)

    cond do
      is_nil(grant.subject_ref) and Assurance.satisfies?(level, :signed) ->
        {:error,
         [
           subject_ref:
             {"is absent, and a %{level} record needs a signatory this library can name; " <>
                "anonymous is legal below %{signed}", [level: level, signed: :signed]}
         ]}

      is_nil(grant.subject_ref) and subject_required(definition) == :required ->
        {:error,
         [
           subject_ref:
             {"is absent, and this definition declares %{member} %{rule}",
              [member: :subject_required, rule: :required]}
         ]}

      not is_nil(grant.subject_ref) and subject_required(definition) == :forbidden ->
        {:error,
         [
           subject_ref:
             {"is present, and this definition declares %{member} %{rule}: the form " <>
                "promised anonymity and the record would name somebody",
              [member: :subject_required, rule: :forbidden]}
         ]}

      true ->
        :ok
    end
  end

  # `check/2` takes a level as well as a definition, because the ladder rule
  # needs no more than one. A bare level declares nothing about a subject.
  defp subject_required(%Definition{subject_required: rule}), do: rule
  defp subject_required(_level), do: :either

  @doc """
  The attribution a draft opens with: the references and the scope, and nothing
  else.

  `EhSurveys.Draft.new/1` takes it, which is what "the host supplies it once,
  at draft open" means. `identity_method` is not here because a draft has no
  column for one and no use for it; it reaches the record through
  `EhSurveys.Submission.complete/2`, and `M19` is where one grant covers a
  whole fill.

  ## Examples

      iex> {:ok, grant} = EhSurveys.Grant.new(
      ...>   subject_ref: "u_1", operator_ref: "staff_7", identity_method: "badge")
      iex> EhSurveys.Grant.attribution(grant)
      %{subject_ref: "u_1", operator_ref: "staff_7", scope: nil}

  """
  @spec attribution(t()) :: %{
          subject_ref: String.t() | nil,
          operator_ref: String.t() | nil,
          scope: map() | nil
        }
  def attribution(%__MODULE__{} = grant) do
    Map.take(grant, [:subject_ref, :operator_ref, :scope])
  end

  @doc """
  The key that occupies this grant's one slot, or `nil` when it takes no slot.

  `EhSurveys.Store` writes it beside the record and constrains it. It is
  returned rather than computed there so that the two settings that produce a
  key — a subject and an opaque digest — cannot be told apart afterwards by
  anything except this function.

  ## Examples

      iex> {:ok, grant} = EhSurveys.Grant.new(
      ...>   subject_ref: "u_1", identity_method: "badge", one_per: :subject)
      iex> EhSurveys.Grant.dedup_key(grant)
      "u_1"

      iex> {:ok, grant} = EhSurveys.Grant.new(identity_method: "public")
      iex> EhSurveys.Grant.dedup_key(grant)
      nil

  """
  @spec dedup_key(t()) :: String.t() | nil
  def dedup_key(%__MODULE__{one_per: :none}), do: nil
  def dedup_key(%__MODULE__{one_per: :subject} = grant), do: grant.subject_ref
  def dedup_key(%__MODULE__{one_per: {:key, digest}}), do: digest

  # --- validation ------------------------------------------------------------

  defp validate(%__MODULE__{} = grant) do
    Enum.concat([
      reference(grant.subject_ref, :subject_ref),
      reference(grant.operator_ref, :operator_ref),
      identity_method(grant.identity_method),
      scope(grant.scope),
      one_per(grant)
    ])
  end

  defp reference(nil, _field), do: []
  defp reference(value, _field) when is_binary(value) and value != "", do: []

  defp reference(_value, field) do
    [{field, {"must be an opaque reference, or absent", []}}]
  end

  defp identity_method(value) when is_binary(value) and value != "", do: []

  defp identity_method(_value) do
    [
      identity_method:
        {"is required, and is the host's own name for how it identified whoever is acting", []}
    ]
  end

  defp scope(nil), do: []

  defp scope(value) do
    if Scope.data?(value) do
      []
    else
      [scope: {"must be a map of data a record can carry, or absent", []}]
    end
  end

  # `:subject` without a subject is the setting that would silently do nothing:
  # there would be no key, so the constraint would not apply and the host would
  # believe one response per person was being enforced.
  defp one_per(%__MODULE__{one_per: :none}), do: []

  defp one_per(%__MODULE__{one_per: :subject, subject_ref: subject}) when is_binary(subject),
    do: []

  defp one_per(%__MODULE__{one_per: :subject}) do
    [one_per: {"is %{setting}, and this grant has no subject to be one per", [setting: :subject]}]
  end

  defp one_per(%__MODULE__{one_per: {:key, digest}}) when is_binary(digest) and digest != "",
    do: []

  defp one_per(%__MODULE__{one_per: setting}) do
    [
      one_per:
        {"is %{given}, and must be %{shapes}",
         [given: inspect(setting), shapes: ":none, :subject or {:key, digest}"]}
    ]
  end

  defimpl Inspect do
    import Inspect.Algebra

    # A grant is attribution, and attribution is personal data: a subject
    # reference and an opaque dedup key both identify somebody to whoever holds
    # the host's other tables. An error tracker printing one is the likeliest
    # way either leaves the system.
    def inspect(grant, opts) do
      fields = %{
        subject_ref: redact(grant.subject_ref),
        operator_ref: redact(grant.operator_ref),
        identity_method: grant.identity_method,
        scope: redact(grant.scope),
        one_per: one_per(grant.one_per)
      }

      concat(["#EhSurveys.Grant<", to_doc(fields, opts), ">"])
    end

    defp redact(nil), do: nil
    defp redact(_value), do: "redacted"

    defp one_per({:key, _digest}), do: {:key, "redacted"}
    defp one_per(setting), do: setting
  end
end
