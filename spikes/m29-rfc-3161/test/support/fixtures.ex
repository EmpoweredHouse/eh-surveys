defmodule Spike.Fixtures do
  @moduledoc """
  The committed fixture set, loaded.

  Committed rather than generated at test time, so that the finding survives a
  machine without OpenSSL and so that the token whose signer has expired stays
  expired. `fixtures/generate.sh` produced every file here and says how.
  """

  @dir Path.join(__DIR__, "../../fixtures") |> Path.expand()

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
      _ -> nil
    end)
  end

  @doc "A parsed token, by fixture name without the extension."
  @spec token(String.t()) :: Spike.Rfc3161.Token.t()
  def token(name) do
    {:ok, token} = name |> Kernel.<>(".tst") |> read() |> Spike.Rfc3161.Token.parse()
    token
  end

  @doc "The whole archive: the root as the only anchor, everything else believed."
  @spec archive() :: Spike.Archive.t()
  def archive do
    Spike.Archive.new(
      anchors: [certificate("root.crt")],
      certificates: [certificate("sub.crt"), certificate("live.crt"), certificate("stale.crt")]
    )
  end

  @doc "The digest the `payload.bin` fixture stands behind."
  @spec payload_digest() :: String.t()
  def payload_digest, do: EhSurveys.Integrity.digest(read("payload.bin"))

  @doc """
  The digest the record fixtures were stamped over, as the generator recorded
  it.

  Read from the file rather than recomputed, so that the criterion-6 test can
  compare the library's answer today against the answer the tokens were taken
  over — which is the assertion, not a convenience.
  """
  @spec stamped_digest() :: String.t()
  def stamped_digest, do: read("record-digest.txt") |> String.trim()

  @doc "The common names the archive holds, in chain order."
  @spec names() :: [String.t()]
  def names,
    do: [
      "M29 Spike Root CA",
      "M29 Spike Issuing CA",
      "M29 Spike TSA (live)",
      "M29 Spike TSA (stale)"
    ]
end
