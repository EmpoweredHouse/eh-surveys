defmodule Studio.Attachments do
  @moduledoc """
  Where the files go, which is not the library's business.

  `EhSurveys.FieldType.Attachment` records an **opaque reference the host
  supplies** and nothing else: nothing in `eh_surveys` opens, reads, moves or
  deletes a file. ADR 0035 decided that this is a *seam the host fills* and
  **not** a behaviour the library declares, because the library would never
  call one — and it corrected two documents that had said otherwise for long
  enough that `EhSurveys.AttachmentStore` was cited twice while existing
  nowhere.

  This module is that seam filled, once, by the smallest thing that is honest.

  ## What a host replaces, and where S3 goes

  `put/2` and `fetch/1` are the whole surface. A host backed by object storage
  keeps the two function heads and changes their bodies: `put/2` becomes a
  `PutObject` returning `s3://bucket/<digest>`, `fetch/1` becomes a `GetObject`
  or a signed URL. Nothing above this module knows the difference, because what
  travels upward is the reference string and `EhSurveys` treats it as opaque.

  It is deliberately **not** a `@behaviour` with a second implementation in the
  same example. One implementation is what a reader copies; two would be this
  example inventing an abstraction the library declined to publish.

  ## Content-addressed, because the alternative teaches a race

  The reference is the SHA-256 of the bytes, so writing the same file twice is
  writing it once and no counter or UUID has to be coordinated. That is not a
  requirement the library imposes — it has no opinion — it is what keeps this
  example from demonstrating a naming scheme somebody would copy.

  ## What is deliberately missing

  No size limit and no accepted-media list, matching the type: *"a bound this
  library could not check would be a claim it could not keep"*. A host enforces
  both here, where the file is, and this example says so rather than pretending
  the question does not arise.
  """

  @doc """
  Stores the bytes and answers with the reference an answer will carry.

  The reference is what the record keeps. The file is not in the record, is not
  in the payload, and is not in PostgreSQL.
  """
  @spec put(binary(), String.t()) :: {:ok, String.t()} | {:error, term()}
  def put(bytes, filename) when is_binary(bytes) and is_binary(filename) do
    digest = bytes |> then(&:crypto.hash(:sha256, &1)) |> Base.encode16(case: :lower)
    path = Path.join(root(), digest)

    with :ok <- File.mkdir_p(root()),
         :ok <- File.write(path, bytes) do
      {:ok, "file://" <> digest <> "#" <> URI.encode(filename)}
    end
  end

  @doc """
  Reads bytes back by the reference an answer carries.

  A verifier needs this and the library cannot provide it: the reference is
  opaque above this line, so only the host that minted it can resolve it.

  **The reference is data from a respondent**, not something this host can
  trust. An `attachment` answer is any non-empty string — `cast/2` says so and
  is right to, because the library has no idea what a host's references look
  like — so a fill can store `file://../../etc/passwd` as easily as a digest.
  Joining that onto a directory reads whatever the node can open. So the digest
  is matched against the shape this host mints, and anything else is refused
  before a path is built. A host swapping this for S3 inherits the same
  obligation with a different name: a key from an answer is a key an attacker
  chose.
  """
  @spec fetch(String.t()) :: {:ok, binary()} | {:error, term()}
  def fetch("file://" <> rest) do
    case rest |> String.split("#", parts: 2) |> hd() do
      digest when byte_size(digest) == 64 ->
        if Regex.match?(~r/\A[0-9a-f]{64}\z/, digest) do
          root() |> Path.join(digest) |> File.read()
        else
          {:error, :not_a_reference_this_host_minted}
        end

      _other ->
        {:error, :not_a_reference_this_host_minted}
    end
  end

  def fetch(_reference), do: {:error, :not_a_reference_this_host_minted}

  @doc "The filename a reference was stored under, for a screen to show."
  @spec filename(String.t()) :: String.t() | nil
  def filename("file://" <> rest) do
    case String.split(rest, "#", parts: 2) do
      [_digest, name] -> URI.decode(name)
      [_digest] -> nil
    end
  end

  def filename(_reference), do: nil

  @doc "Where this example keeps files, which a host would not put in /tmp."
  @spec root() :: String.t()
  def root do
    System.get_env("STUDIO_UPLOAD_ROOT") ||
      Path.join(System.tmp_dir!(), "eh_surveys_studio_uploads")
  end
end
