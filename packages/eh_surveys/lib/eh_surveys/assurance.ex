defmodule EhSurveys.Assurance do
  @moduledoc """
  The five assurance levels, and what each one requires.

  A level is declared **per definition**, never as global configuration: one
  application legitimately runs a `:plain` satisfaction survey beside a
  `:signed` consent. The level lives on `EhSurveys.Definition` and is copied
  into every record made against it, so a record states its own level rather
  than depending on a column that may have moved on.

  | Level | Adds | External service | Cost per document |
  |---|---|---|---|
  | `:plain` | nothing | none | zero |
  | `:sealed` | canonical bytes, a tagged digest, immutability | none | zero |
  | `:signed` | a captured signature, a signer role, an identity method | none | zero |
  | `:timestamped` | an RFC 3161 token over the digest, and the chain to verify it with | a timestamp authority | non-zero |
  | `:qualified` | a qualified electronic signature | a trust provider | non-zero |

  `:plain` through `:signed` are free and need nothing installed and nothing
  configured. Only the top two cost money, and each names the configuration it
  needs through `cost_profile/1` so that `EhSurveys.Definition.publish/2` can
  refuse a level it cannot honour *at publication*, rather than at completion
  with somebody waiting at a desk.

  ## What a level does not prove

  A level says what this library provides. It does not say who was present:
  no level answers "did this specific person draw this signature", because
  nothing collected here can. That is the host's identity process, which is
  why `identity_method` is recorded with no default at **every** level:
  `:signed` is where the argument bites hardest, not where the requirement
  stops.

  And `:timestamped` proves the content existed no later than a stated moment,
  within the tolerance the token states or with no stated tolerance at all —
  **not** that the timestamp authority was in good standing at that moment. A
  token binds a digest to a moment and a signer; whether that signer's
  certificate had been revoked before it expired is not in the token, and a
  revocation list consulted later does not settle it: a CRL speaks for the
  moment it was issued, and RFC 5280 §5 permits a certificate authority to drop
  an entry once the certificate has expired. A later CRL that lists the
  certificate proves it *was* revoked; one that does not proves nothing.
  Nothing archived beside the token records it, deliberately: capturing it at
  the moment of stamping is an HTTP fetch and this library owns no transport.
  ADR 0031 records the decision and what a host that needs the stronger claim
  does instead. `docs/design.md` §1.1 is the table.

  ## `:timestamped` arrives after the record is sealed

  The one level whose evidence cannot be present at completion.
  `EhSurveys.Submission.complete/2` never contacts an authority and cannot: the
  token is taken over the digest completion produces, so the digest has to
  exist first. Every `:timestamped` record is therefore unstamped for an
  interval — a short one when the authority answers and a long one when it does
  not — and `EhSurveys.Timestamp.Candidate` names that state rather than
  implying it cannot happen. The configuration is checked at publication for
  the related reason: the wrong time to discover a problem is while somebody
  waits at a desk.

  ## Raising and lowering

  Raising a level is allowed on a new definition version; records already made
  keep the level they were sealed at, and `below_current/2` lists which ones
  are behind. Lowering is allowed and warns at publish. Retroactive sealing is
  impossible — bytes never canonicalised cannot be digested later.
  """

  @levels [:plain, :sealed, :signed, :timestamped, :qualified]

  @ranks @levels |> Enum.with_index() |> Map.new()

  # An allow-list, and the direction is the point. `produced?/1` written as
  # "not `:qualified`" would grant every rung added later without anybody
  # deciding to, which is the shape `M45` exists to remove: `:qualified`
  # published because nothing had to opt it in. `EhSurveys.Access` refuses by
  # allow-list for the same reason. A sixth level is therefore refused at
  # publication until it is named here, which is a line in a diff rather than
  # a silence.
  @produced [:plain, :sealed, :signed, :timestamped]

  @profiles %{
    plain: %{external_service: :none, cost_per_document: :zero, config_keys: []},
    sealed: %{external_service: :none, cost_per_document: :zero, config_keys: []},
    signed: %{external_service: :none, cost_per_document: :zero, config_keys: []},
    timestamped: %{
      external_service: :timestamp_authority,
      cost_per_document: :non_zero,
      config_keys: [:timestamp_client]
    },
    qualified: %{
      external_service: :trust_provider,
      cost_per_document: :non_zero,
      config_keys: [:qualified_signer]
    }
  }

  @type level :: :plain | :sealed | :signed | :timestamped | :qualified

  @type cost_profile :: %{
          external_service: :none | :timestamp_authority | :trust_provider,
          cost_per_document: :zero | :non_zero,
          config_keys: [atom()]
        }

  @doc """
  Every level, weakest first.

  ## Examples

      iex> EhSurveys.Assurance.levels()
      [:plain, :sealed, :signed, :timestamped, :qualified]

  """
  @spec levels() :: [level()]
  def levels, do: @levels

  @doc """
  Whether `term` is one of the five levels.

  ## Examples

      iex> EhSurveys.Assurance.level?(:sealed)
      true

      iex> EhSurveys.Assurance.level?(:notarised)
      false

  """
  @spec level?(term()) :: boolean()
  def level?(term), do: term in @levels

  @doc """
  The level of a term: a level itself, or anything carrying an `:assurance`
  field — a definition, a submission, a plain map read from a row.

  Raises `ArgumentError` on anything else, because a silent default here would
  be a permissive one.

  ## Examples

      iex> EhSurveys.Assurance.level!(:signed)
      :signed

      iex> EhSurveys.Assurance.level!(%{assurance: :sealed})
      :sealed

  """
  @spec level!(term()) :: level()
  def level!(term) when is_atom(term) do
    if level?(term) do
      term
    else
      raise ArgumentError, "not an assurance level: #{inspect(term)}"
    end
  end

  def level!(term) when is_map(term) do
    case Map.fetch(term, :assurance) do
      {:ok, level} -> level!(level)
      :error -> raise ArgumentError, "no :assurance field on #{inspect(term)}"
    end
  end

  def level!(term), do: raise(ArgumentError, "not an assurance level: #{inspect(term)}")

  @doc """
  The position of a level in the ladder, weakest at zero.

  The number is an ordering device only. It is never stored, never encoded,
  and never compared across versions of this library.

  ## Examples

      iex> EhSurveys.Assurance.rank(:plain) < EhSurveys.Assurance.rank(:qualified)
      true

  """
  @spec rank(level()) :: non_neg_integer()
  def rank(level), do: Map.fetch!(@ranks, level!(level))

  @doc """
  Compares two levels.

  ## Examples

      iex> EhSurveys.Assurance.compare(:sealed, :signed)
      :lt

      iex> EhSurveys.Assurance.compare(:signed, :signed)
      :eq

  """
  @spec compare(level(), level()) :: :lt | :eq | :gt
  def compare(left, right) do
    left_rank = rank(left)
    right_rank = rank(right)

    cond do
      left_rank < right_rank -> :lt
      left_rank > right_rank -> :gt
      true -> :eq
    end
  end

  @doc """
  Whether `provided` is enough for `required`.

  Total over every pair of levels: a stronger level satisfies a weaker
  requirement, and no level satisfies one stronger than itself.

  This is the assurance half of a two-part question. The other half — what a
  document's governing rule *demands* — is
  `EhSurveys.Definition`'s `signature_required`, and a requirement that is
  physical is satisfied by no level at all. Conflating the two is a real bug,
  so they are separate fields with separate checks.

  ## Examples

      iex> EhSurveys.Assurance.satisfies?(:signed, :sealed)
      true

      iex> EhSurveys.Assurance.satisfies?(:sealed, :signed)
      false

  """
  @spec satisfies?(level(), level()) :: boolean()
  def satisfies?(provided, required), do: rank(provided) >= rank(required)

  @doc """
  What a level costs to operate: the external service it needs, whether it
  costs money per document, and the configuration keys without which it cannot
  be honoured.

  `config_keys` is what makes the publish-time refusal specific enough to act
  on. See `EhSurveys.Config`.

  ## Examples

      iex> EhSurveys.Assurance.cost_profile(:sealed)
      %{external_service: :none, cost_per_document: :zero, config_keys: []}

      iex> EhSurveys.Assurance.cost_profile(:timestamped).config_keys
      [:timestamp_client]

  """
  @spec cost_profile(level()) :: cost_profile()
  def cost_profile(level), do: Map.fetch!(@profiles, level!(level))

  @doc """
  Whether this library produces what the level promises.

  True at every rung but the top. `:qualified` promises a qualified electronic
  signature and nothing here makes one — `docs/design.md` §6's "No qualified
  seals in v1 — seam only" — so `EhSurveys.Definition.publish/2` refuses it,
  and no configuration reaches it.

  It is a separate question from `free?/1`. A level can cost money and still be
  produced (`:timestamped`, once a client is configured); this one asks whether
  the seal exists to be had at all. `docs/adr/0039` records why the answer is a
  refusal rather than a warning, and `docs/milestones/M45` what the other three
  shapes would have cost.

  The rung stays in the ladder. `spec/canon-v1.md` describes five levels and a
  record sealed at `:qualified` before this refusal existed keeps verifying as
  one — a rung that is declared and cannot be reached is a different thing from
  a rung that does not exist.

  ## Examples

      iex> EhSurveys.Assurance.produced?(:timestamped)
      true

      iex> EhSurveys.Assurance.produced?(:qualified)
      false

  """
  @spec produced?(level()) :: boolean()
  def produced?(level), do: level!(level) in @produced

  @doc """
  Whether a level needs no external service and no configuration.

  ## Examples

      iex> EhSurveys.Assurance.free?(:signed)
      true

      iex> EhSurveys.Assurance.free?(:timestamped)
      false

  """
  @spec free?(level()) :: boolean()
  def free?(level) do
    profile = cost_profile(level)
    profile.external_service == :none and profile.config_keys == []
  end

  @doc """
  The strongest level that costs nothing and needs nothing configured.

  It is the level a publish-time refusal points at, so the error says what to
  drop to rather than only what is missing.

  ## Examples

      iex> EhSurveys.Assurance.highest_free()
      :signed

  """
  @spec highest_free() :: level()
  def highest_free, do: Enum.max_by(Enum.filter(@levels, &free?/1), &rank/1)

  @doc """
  Records sealed below the level their definition now declares, in the order
  given.

  `current` is a level or anything carrying an `:assurance` field, so a
  definition can be passed directly. Each record is anything carrying one too.
  Raising a definition's level does not touch records already made — this is
  how you find out which ones are behind.

  ## Examples

      iex> definition = %{assurance: :signed}
      iex> records = [%{id: 1, assurance: :sealed}, %{id: 2, assurance: :signed}]
      iex> EhSurveys.Assurance.below_current(definition, records)
      [%{id: 1, assurance: :sealed}]

  """
  @spec below_current(level() | map(), Enumerable.t()) :: [term()]
  def below_current(current, records) do
    current_level = level!(current)
    Enum.filter(records, &(compare(level!(&1), current_level) == :lt))
  end
end
