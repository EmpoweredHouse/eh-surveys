defmodule EhSurveys.Tsa.TestRecord do
  @moduledoc """
  One sealed `:timestamped` record, built through the library's public API, for
  the committed fixtures to be stamped over.

  Built rather than invented, and built through `EhSurveys.Definition.publish/2`,
  `EhSurveys.Draft` and `EhSurveys.Submission.complete/2` rather than by
  constructing a struct, because the claim the re-stamp fixtures carry is about
  **a record's** immutable bytes. Two tokens over bytes a test wrote would
  prove that a token can be taken over a binary, which nobody doubted.

  It is `:timestamped` rather than `:sealed`, which is the one thing it does
  differently from `M29`'s equivalent: this is the level the fixtures are
  about, and publishing at it needs a client configured — which is itself the
  publication gate working.

  It is deterministic on purpose. `submitted_at` is passed rather than observed
  and the definition's content is fixed, so `digest/0` is the same string on
  every machine. That is what lets `test/fixtures/generate.sh` stamp it ahead
  of time and commit the tokens; if the core's encoder ever moved, `digest/0`
  would change and the re-stamp tests would fail loudly, which is the right
  failure.

  It uses nothing from the core's test support, which is not on this package's
  load path — a small piece of evidence in its own right that a host can build
  a sealed record from the documented API alone.
  """

  alias EhSurveys.Config
  alias EhSurveys.Definition
  alias EhSurveys.Draft
  alias EhSurveys.FieldType
  alias EhSurveys.Integrity
  alias EhSurveys.Question
  alias EhSurveys.Submission

  @submitted_at ~U[2026-09-11 09:14:07.502Z]

  defmodule Client do
    @moduledoc """
    A timestamp client the record's definition is published against.

    It is never called: what a record fixture needs is a definition that
    *publishes* at `:timestamped`, and `EhSurveys.Definition.publish/2` checks
    that the configured module implements the behaviour rather than calling it.
    """

    @behaviour EhSurveys.Timestamp.Client

    @doc "Refuses; the fixtures' tokens come from OpenSSL, not from a client."
    @impl EhSurveys.Timestamp.Client
    def request(_der, _opts), do: {:error, :not_requested}
  end

  @doc """
  The definition draft the record is made against.

  Public because a store needs it: `EhSurveys.Postgres.TimestampedTest` stores
  this record, and a record is pinned to a published version a store must
  actually hold. Two definitions that had to agree would be two places to get
  it wrong.
  """
  @spec definition() :: Definition.t()
  def definition do
    {:ok, definition} =
      Definition.new(
        slug: "intake",
        kind: :consent,
        assurance: :timestamped,
        signature_required: :handwritten,
        questions: [understood(), sign()],
        entry: "understood",
        edges: %{
          "understood" => [%{target: {:node, "sign"}}],
          "sign" => [%{target: {:terminal, "done"}}]
        }
      )

    definition
  end

  @doc """
  The configuration `publish/2` needs, which is a client and nothing else.

  Public for the same reason `definition/0` is: a store publishing this
  definition has to pass the same one.
  """
  @spec config() :: Config.t()
  def config, do: Config.resolve(timestamp_client: Client)

  @doc "A sealed record at `:timestamped` over a two-question consent form."
  @spec sealed() :: Submission.t()
  def sealed do
    # `publish/2` warns that a terminal may be reached with a required question
    # unanswered, which is true of this two-node graph and is not this
    # fixture's subject; the warnings are accepted rather than asserted on.
    {:ok, published, _warnings} = Definition.publish(definition(), config: config())

    {:ok, draft} =
      Draft.new(%{definition: published, questions: [understood(), sign()], ttl: {:hours, 2}})

    {:ok, draft} = Draft.put_answer(draft, "understood", true)

    {:ok, submission} =
      Submission.complete(draft,
        id: "tsa-fixture-record",
        definition: published,
        channel: "kiosk",
        identity_method: "operator_witnessed",
        signer_role: "subject",
        ink: %{"sign" => ink()},
        flow_version: "flow-v1",
        submitted_at: @submitted_at,
        received_at: ~U[2026-09-11 09:14:08.000000Z],
        path: [
          %{question: "understood", edge: 0, outcome: :answered},
          %{question: "sign", edge: 0, outcome: :answered}
        ]
      )

    submission
  end

  @doc """
  The record's tagged digest — what a token is taken over.

  `canon-v1` §7.1: the digest is over the encoded bytes, and §8.2 forbids
  reconstructing them. So this is `EhSurveys.Submission.digest/1` and never a
  re-hash of anything.
  """
  @spec digest() :: Integrity.tagged()
  def digest, do: sealed() |> Submission.digest() |> present!()

  @doc "The record's canonical bytes."
  @spec bytes() :: binary()
  def bytes, do: sealed() |> Submission.bytes() |> present!()

  # `EhSurveys.Submission.digest/1` and `bytes/1` answer `nil` at `:plain`, and
  # this record is not. Asserting it here rather than widening the two
  # specifications above keeps the `nil` out of every caller's types — and if
  # this fixture ever stopped being sealed, the failure would be here rather
  # than in whatever tried to stamp it.
  defp present!(value) when is_binary(value), do: value

  defp understood do
    {:ok, question} =
      Question.new(%{
        key: "understood",
        label: "Have you read the information sheet?",
        gate: :required,
        type: %FieldType.Boolean{}
      })

    question
  end

  defp sign do
    {:ok, question} =
      Question.new(%{
        key: "sign",
        label: "Sign here",
        gate: :blocking,
        type: %FieldType.Signature{}
      })

    question
  end

  defp ink do
    # `canon-v1` §6.7.1: coordinates are normalised to 0..1, so they are
    # fractions of the box rather than pixels in it.
    %{"strokes" => [[[0.1, 0.2], [0.4, 0.55], [0.7, 0.3]]], "w" => 400, "h" => 200}
  end
end
