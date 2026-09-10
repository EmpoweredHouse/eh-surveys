defmodule Mix.Tasks.Spike.Interop do
  @shortdoc "Fetches one token from a public authority, for interoperability"
  @moduledoc """
  The one thing in this spike that touches the network, and the only thing that
  needs to.

  A locally generated fixture proves the reader handles OpenSSL's output. It
  does not prove the reader handles a real authority's chain, its policy
  identifier, its accuracy, or the ESS attribute as its own software emits it —
  and interoperability against exactly one implementation is not
  interoperability.

  What is sent is the SHA-256 digest of 32 random bytes: no record, no answer,
  no bytes from this repository. What comes back is written into `fixtures/`
  together with the trust anchor it chained to, so that
  `Spike.InteropTest` re-checks the finding **offline** from then on. The
  network is used once; the evidence is permanent.

      mix spike.interop
      mix spike.interop https://some.other/authority

  It is not part of the test suite and nothing depends on it, because a verdict
  that stopped being reproducible when somebody's web server went down would
  not be a verdict.
  """
  use Mix.Task

  alias Spike.Archive
  alias Spike.Certificate
  alias Spike.Rfc3161.Request
  alias Spike.Rfc3161.Token
  alias Spike.Rfc3161.Verify

  @default "https://freetsa.org/tsr"

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("compile")
    {:ok, _} = Application.ensure_all_started(:inets)
    {:ok, _} = Application.ensure_all_started(:ssl)

    url = List.first(args) || @default
    digest = EhSurveys.Integrity.digest(:crypto.strong_rand_bytes(32))
    {:ok, request, nonce} = Request.build(digest, cert_req: true)

    IO.puts("\nposting #{byte_size(request)} bytes to #{url}")
    IO.puts("digest  #{digest}")

    case post(url, request) do
      {:ok, body} ->
        IO.puts("received #{byte_size(body)} bytes")
        examine(body, digest, nonce)

      {:error, reason} ->
        Mix.raise("the authority did not answer: #{inspect(reason)}")
    end
  end

  defp post(url, request) do
    headers = [{~c"accept", to_charlist(Request.response_content_type())}]

    options = [
      ssl: [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        customize_hostname_check: [
          match_fun: :public_key.pkix_verify_hostname_match_fun(:https)
        ]
      ]
    ]

    case :httpc.request(
           :post,
           {to_charlist(url), headers, to_charlist(Request.content_type()), request},
           options,
           body_format: :binary
         ) do
      {:ok, {{_version, 200, _reason}, _headers, body}} -> {:ok, body}
      {:ok, {{_version, status, reason}, _headers, _body}} -> {:error, {status, reason}}
      {:error, reason} -> {:error, reason}
    end
  end

  defp examine(body, digest, nonce) do
    token =
      case Token.parse_response(body) do
        {:ok, token} ->
          token

        {:error, _} ->
          case Token.parse(body) do
            {:ok, token} -> token
            {:error, reason} -> Mix.raise("could not parse the answer: #{inspect(reason)}")
          end
      end

    info = token.tst_info

    IO.puts("""

    policy    #{info.policy}
    genTime   #{info.gen_time_text}
    accuracy  #{inspect(Token.Accuracy.microseconds(info.accuracy))} us
    serial    #{info.serial}
    nonce     #{if info.nonce == nonce, do: "echoed", else: "NOT echoed — #{inspect(info.nonce)}"}
    signer    #{inspect(elem(token.signer_info.identifier, 0))}
    sig alg   #{token.signer_info.signature_algorithm}
    certs     #{length(token.certificates)} in the token
    """)

    # Archiving, done here rather than assumed: the anchor is copied out of the
    # operating system's store *now*, at stamping time, because that is the
    # only moment it is certain to be there. Verification below consumes the
    # copy and never the store.
    anchors =
      Enum.map(:public_key.cacerts_get(), fn
        {:cert, der, _decoded} -> der
        der when is_binary(der) -> der
      end)

    case Verify.verify(token, digest, Archive.new(anchors: anchors)) do
      {:ok, verdict} ->
        IO.puts("verified against #{verdict.anchor}, from the operating system's store")
        IO.puts("chain #{inspect(verdict.chain)}")
        save(token, digest, find(anchors, verdict.anchor))

      {:error, {:chain, {:no_path_to_anchor, _}}} = refusal ->
        # The finding, not a failure. A public authority may run its own root,
        # in which case no operating-system store has it and the refusal above
        # is correct: nothing the host already trusts leads to this token.
        #
        # What a host does then is decide to trust that root — out of band,
        # against a fingerprint the authority publishes — and archive it. The
        # spike takes the root out of the token, which is the cheapest way to
        # get the bytes and **not** a way of establishing trust in them: a
        # self-signed certificate that arrived with the thing it vouches for
        # vouches for nothing. Saying so is the point; it is the sentence
        # `docs/design.md` §1.1 already makes about identity, in a different
        # place.
        IO.puts("not chained to any store: #{inspect(refusal)}")

        case Enum.find(token.certificates, &Certificate.self_issued?/1) do
          nil ->
            save(token, digest, nil)
            Mix.raise("no anchor anywhere; interoperability is unproved and the ADR says so")

          root ->
            IO.puts("the authority runs its own root: #{inspect(Certificate.common_name(root))}")
            IO.puts("trusting it is an out-of-band decision this spike did not make")
            report(Verify.verify(token, digest, Archive.new(anchors: [root])))
            save(token, digest, root)
        end

      {:error, reason} ->
        IO.puts("NOT verified: #{inspect(reason)}")
        save(token, digest, nil)
        Mix.raise("interoperability failed, which is criterion 1's answer and belongs in the ADR")
    end
  end

  defp report({:ok, verdict}) do
    IO.puts("verified against #{verdict.anchor}; chain #{inspect(verdict.chain)}")
  end

  defp report({:error, reason}) do
    Mix.raise("even with the authority's own root, verification failed: #{inspect(reason)}")
  end

  defp find(anchors, name), do: Enum.find(anchors, &(Certificate.common_name(&1) == name))

  defp save(token, digest, anchor) do
    File.write!("fixtures/interop.tst", token.der)
    File.write!("fixtures/interop-digest.txt", digest <> "\n")

    if anchor do
      File.write!(
        "fixtures/interop-anchor.crt",
        :public_key.pem_encode([{:Certificate, anchor, :not_encrypted}])
      )
    end

    IO.puts("\nwritten to fixtures/interop.tst — the network is not needed again")
  end
end
