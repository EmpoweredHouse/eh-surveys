defmodule Studio.Timestamps do
  @moduledoc """
  A real RFC 3161 round trip, when a reader asks for one, and a refusal when
  they do not.

  ## The example names no authority, and that is ADR 0030's rule

  ADR 0030 measured this and closed on it: the *protocol* is free, a token from
  a public authority verifies through the same eight checks as any other, and
  the spike fetched one. What money buys is a **trust anchor somebody else will
  accept** — a free authority runs its own root, which is in no operating-system
  trust store, is not a qualified trust service under eIDAS, and undertakes
  nothing about existing in thirty years. So that record ends *"`M30` names no
  provider and recommends none"*, and an example with a hostname in `lib/`
  would be recommending one in the directory a reader copies.

  Hence two environment variables and no defaults, the way `:access` has no
  permissive default:

    * `STUDIO_TSA_URL` — the authority's endpoint.
    * `STUDIO_TSA_ANCHORS` — a PEM file of trust anchors. Required separately
      because `EhSurveys.Tsa.stamp/2` will not take anchors from the response:
      *"a self-signed certificate that arrived with the thing it vouches for
      vouches for nothing."* This is the host undertaking to trust a root, and
      it is not a decision an example can make for anybody.

  `examples/studio/README.md` names one authority a reader may type, with that
  caveat in a sentence.

  ## The transport is the package's, and that is a criterion that moved

  `M37`'s eighth criterion said the studio would supply the transport. It does
  not: `EhSurveys.Tsa.Client.Httpc` already exists, handles a stopped `:inets`
  and checks the content type RFC 3161 §3.4 names, and a worse copy of it in an
  example would teach the wrong lesson. What was actually unexecuted is
  narrower and still true — the package's own suite drives that client against
  a loopback listener speaking canned bytes, so **nothing in this tree had ever
  posted a TSQ to a real authority and verified what came back**. That is what
  runs here.

  ## Neither branch is a skip

  With no authority configured the demo checks the **refusal**:
  `EhSurveys.Definition.publish/2` turns down a `:timestamped` definition until
  a client is configured, which is `docs/design.md` §1.2's rule that a level
  needing configuration is refused while somebody can still fix it. A skipped
  test and a passing one look identical in a summary, and CI runs this branch.
  """

  alias EhSurveys.Tsa

  @doc "Whether a reader has pointed this example at an authority."
  @spec configured?() :: boolean()
  def configured?, do: not is_nil(endpoint()) and not is_nil(anchors_path())

  @doc "The authority's endpoint, or `nil`. There is no default."
  @spec endpoint() :: String.t() | nil
  def endpoint, do: System.get_env("STUDIO_TSA_URL")

  @doc "Where the reader's trust anchors are, or `nil`. There is no default."
  @spec anchors_path() :: String.t() | nil
  def anchors_path, do: System.get_env("STUDIO_TSA_ANCHORS")

  @doc """
  Publishes a `:timestamped` definition with no client configured, and answers
  with the refusal.

  This is the branch CI runs, and it is a check rather than a skip.
  """
  @spec refusal() :: {:ok, term()} | {:error, term()} | {:not_created, pos_integer(), term()}
  def refusal do
    body =
      Studio.Catalogue.create()
      |> Map.put("slug", "timestamped_attempt")
      |> Map.put("assurance", "timestamped")

    # The create's own status is checked rather than discarded. Without it a
    # create that failed for any reason leaves the publish answering `404`,
    # which is still "not 200" — so the check would pass while proving nothing
    # about timestamping. This branch is the one CI runs, so it is the one that
    # must not be able to pass for the wrong reason.
    case Studio.Client.post("/definitions", body) do
      {201, _created} ->
        case Studio.Client.post("/definitions/timestamped_attempt/1/publish", %{}) do
          {200, published} -> {:ok, published}
          {422, refused} -> {:error, refused}
          {status, answered} -> {:not_created, status, answered}
        end

      {status, answered} ->
        {:not_created, status, answered}
    end
  end

  @doc """
  Stamps a sealed record against the configured authority and verifies the
  token twice: at its own `genTime`, and against a wall clock.

  The second is the half that makes the first mean anything. A verifier that
  checks nothing returns `:ok` for both.
  """
  @spec stamp_and_verify(String.t()) :: {:ok, term(), term()}
  def stamp_and_verify(id) do
    {:ok, record} =
      EhSurveys.Results.submission(id, Studio.Options.store(Studio.Access.verifier()))

    {:ok, timestamp} =
      Tsa.stamp(record,
        anchors: anchors(),
        client_opts: [endpoint: endpoint()],
        config: EhSurveys.Config.resolve(timestamp_client: EhSurveys.Tsa.Client.Httpc)
      )

    digest = EhSurveys.Submission.digest(record)

    at_gen_time = Tsa.verify(timestamp, digest)

    # A moment the token's own signer certificate did not cover. `:gen_time` is
    # the only one to use in production; this is the counterfactual.
    long_ago = Tsa.verify(timestamp, digest, validity_at: {:moment, ~U[1999-01-01 00:00:00Z]})

    {:ok, at_gen_time, long_ago}
  end

  defp anchors do
    anchors_path() |> File.read!() |> then(&:public_key.pem_decode/1) |> Enum.map(&der/1)
  end

  defp der({_type, der, _cipher}), do: der
end
