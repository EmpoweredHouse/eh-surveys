defmodule EhSurveys.Tsa.Fixtures do
  @moduledoc """
  The committed fixture set, loaded.

  Committed rather than generated at test time, so that the suite runs on a
  machine without OpenSSL and so that the token whose signer has expired stays
  expired. `test/fixtures/generate.sh` produced every file here except the
  interoperability three and says how.
  """

  alias EhSurveys.Integrity
  alias EhSurveys.Timestamp
  alias EhSurveys.Tsa.Archive
  alias EhSurveys.Tsa.Certificate
  alias EhSurveys.Tsa.TestRecord
  alias EhSurveys.Tsa.Token

  @dir Path.join(__DIR__, "../fixtures") |> Path.expand()

  @doc "The raw bytes of a fixture file."
  @spec read(String.t()) :: binary()
  def read(name), do: File.read!(Path.join(@dir, name))

  @doc "A PEM certificate's DER."
  @spec certificate(String.t()) :: binary()
  def certificate(name) do
    name
    |> read()
    |> :public_key.pem_decode()
    |> Enum.find_value(fn
      {:Certificate, der, :not_encrypted} -> der
      _other -> nil
    end)
  end

  @doc "A parsed token, by fixture name without the extension."
  @spec token(String.t()) :: Token.t()
  def token(name) do
    {:ok, token} = name |> Kernel.<>(".tst") |> read() |> Token.parse()
    token
  end

  @doc "The whole archive: the root as the only anchor, everything else believed."
  @spec archive() :: Archive.t()
  def archive do
    Archive.new(
      anchors: [certificate("root.crt")],
      certificates: [certificate("sub.crt"), certificate("live.crt"), certificate("stale.crt")]
    )
  end

  @doc """
  A stored timestamp over the record fixture, from one of the `stamp` tokens.

  This is the shape a verification meets in ten years: a row read back, holding
  the token and the archive and nothing else. `:certificates` defaults to the
  minimal chain for that signer, so a test that withholds one is withholding it
  from the row rather than from a pool.
  """
  @spec timestamp(String.t(), keyword()) :: Timestamp.t()
  def timestamp(name, opts \\ []) do
    {:ok, timestamp} =
      Timestamp.new(
        submission_id: "tsa-fixture-record",
        digest: Keyword.get_lazy(opts, :digest, &stamped_digest/0),
        token: read(name <> ".tst"),
        anchors: Keyword.get(opts, :anchors, [certificate("root.crt")]),
        certificates:
          Keyword.get(opts, :certificates, [
            certificate("sub.crt"),
            certificate(signer(name) <> ".crt")
          ]),
        gen_time: Keyword.get(opts, :gen_time, gen_time(name)),
        stamped_at: Keyword.get(opts, :stamped_at, gen_time(name))
      )

    timestamp
  end

  @doc "The moment a fixture token asserts, read out of the token itself."
  @spec gen_time(String.t()) :: DateTime.t()
  def gen_time(name), do: token(name).tst_info.gen_time

  @doc "Which signer took a given stamp: `stamp1` expired, `stamp2` has not."
  @spec signer(String.t()) :: String.t()
  def signer("stamp1"), do: "stale"
  def signer("stamp2"), do: "live"
  def signer("stale"), do: "stale"
  def signer(_name), do: "live"

  @doc "The digest the `payload.bin` fixture stands behind."
  @spec payload_digest() :: Integrity.tagged()
  def payload_digest, do: Integrity.digest(read("payload.bin"))

  @doc """
  The digest the record fixtures were stamped over, as the generator recorded
  it.

  Read from the file rather than recomputed, so that a test can compare the
  library's answer today against the answer the tokens were taken over — which
  is the assertion, not a convenience. `EhSurveys.Tsa.TestRecord.digest/0` is
  the other half of it.
  """
  @spec stamped_digest() :: Integrity.tagged()
  def stamped_digest do
    tagged = read("record-digest.txt") |> String.trim()
    {:ok, "sha256", _hex} = Integrity.split(tagged)
    tagged
  end

  @doc "The record the `stamp` fixtures were taken over."
  @spec record() :: EhSurveys.Submission.t()
  def record, do: TestRecord.sealed()

  @doc "The common names the archive holds, in chain order."
  @spec names() :: [String.t()]
  def names,
    do: [
      "eh_surveys Fixture Root CA",
      "eh_surveys Fixture Issuing CA",
      "eh_surveys Fixture TSA (live)",
      "eh_surveys Fixture TSA (stale)"
    ]

  @doc """
  The key a verdict's `certificates` map uses for a fixture certificate: the
  tagged digest of its own bytes.

  Not its common name, because two certificates can carry one — `twin.crt` and
  `root.crt` do, on purpose — and an origin map keyed by name would report one
  answer for two certificates.
  """
  @spec identity(String.t()) :: Integrity.tagged()
  def identity(fixture), do: fixture |> certificate() |> Integrity.digest()

  @doc """
  The common name of a fixture certificate, so a test names it once.

  `EhSurveys.Tsa.Certificate.common_name/1` answers `nil` for a certificate
  with no common name; every fixture here has one, and asserting that is
  cheaper than a `nil` in the types of every test that compares a chain.
  """
  @spec name(String.t()) :: String.t()
  def name(fixture) do
    common_name = Certificate.common_name(certificate(fixture <> ".crt"))
    true = is_binary(common_name)
    common_name
  end
end
