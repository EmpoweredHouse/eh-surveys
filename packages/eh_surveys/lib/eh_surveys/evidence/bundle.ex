defmodule EhSurveys.Evidence.Bundle do
  @moduledoc """
  Everything a reader needs to check one record without this library, as data.

  Three parts, and the layout is the deliverable:

    * **`bytes`** — the record's canonical bytes, exactly as they were stored.
      This *is* the record (`canon-v1` §10.3). `nil` at `:plain`.
    * **`digest`** — the tagged digest of those bytes. `nil` at `:plain`.
    * **`payload`** — the projection: `canon-v1` §6.1's fifteen members,
      reorganised for reading. See `EhSurveys.Evidence.Payload`.

  and beside them the four columns that are **not** in any digest — `id`,
  `received_at`, `state` and `supersedes` — plus `scope`, which is host
  metadata this library never interprets.

  ## How a reader checks this record

  `canon-v1` §8.1, and nothing else: hash `bytes` with the algorithm named in
  `digest`, and compare. `EhSurveys.Evidence.verify/1` is that, and a reader
  outside this library needs only the two specifications to do it themselves.

  §8.2 forbids doing it any other way, and this struct is arranged so that the
  wrong way is not offered: `payload` is not the encoded payload's shape, it
  cannot be encoded back into bytes from here, and re-deriving `bytes` from it
  is what `EhSurveys.Submission.load/1` already did when the record was read.

  ## What is deliberately not here

  **`dedup_key`.** Which of a host's slots a record occupies is a fact about
  storage rather than about what was answered — `EhSurveys.Submission.dedup_key/1`
  says so — and `canon-v1` §6.1 is exhaustive about the record.

  **Anything from the current definition.** §8.3 forbids consulting it: the
  question text here is the record's own pinned snapshot (§6.5.1), which is
  what that respondent saw, and no definition row is read to build a bundle.

  **A verdict about whether the record is good enough.** `docs/design.md` §1.1
  says what each level does not prove, and a bundle that graded a record would
  be making the legal claim this library refuses to make. It hands out what
  there is, including the honest `nil` where a `:plain` record has no proof.

  **An RFC 3161 timestamp, at `:timestamped`.** A token is not a fact the
  record carries: it is a row beside it, with its own archived certificate
  chain, and `EhSurveys.Submission` does not hold one. `of/1` is pure over a
  record the caller already has and asks nobody, which is what makes it
  reorganise rather than disclose — so a bundle carries the bytes, the digest
  and the projection, and a reader checking the *timestamp* needs
  `EhSurveys.Store.list_timestamps/2` and `EhSurveys.Tsa.verify/3` as well.
  Said here because a reader who concluded that a bundle is complete for the
  top rung would have been misled by an omission. ADR 0031 records why the
  bundle did not grow, and when that would be worth revisiting.

  ## Inspect redacts, and has to

  A bundle carries the answers, the geometry **and** the bytes, which makes it
  the most leakable value in this library. The leak that actually happens is an
  error tracker printing a struct, and a record cannot be un-leaked, so
  `Inspect` reports counts here and in
  `EhSurveys.Evidence.Payload` and `EhSurveys.Evidence.Step` — the same
  discipline `EhSurveys.Submission` and `EhSurveys.Verification.Seal` keep over
  values that carry less.
  """

  alias EhSurveys.Evidence.Payload
  alias EhSurveys.Integrity

  @enforce_keys [:state, :received_at, :payload]

  defstruct [:id, :state, :received_at, :supersedes, :scope, :bytes, :digest, :payload]

  @typedoc """
  What this record supersedes and why, or `nil` for one that corrects nothing.
  `EhSurveys.Submission.supersedes/1`'s answer, unchanged.
  """
  @type supersedes :: {String.t() | nil, String.t()} | nil

  @type t :: %__MODULE__{
          id: String.t() | nil,
          state: :complete | :withdrawn,
          received_at: DateTime.t(),
          supersedes: supersedes(),
          scope: map() | nil,
          bytes: binary() | nil,
          digest: Integrity.tagged() | nil,
          payload: Payload.t()
        }

  defimpl Inspect do
    import Inspect.Algebra

    # The payload is printed through its own `Inspect`, which redacts. Reaching
    # into it from here would repeat that redaction in a second place and would
    # make this implementation **raise** on a partially built struct — and an
    # `Inspect` that raises turns the log line this redaction exists for into a
    # crash.
    def inspect(bundle, opts) do
      fields = %{
        id: bundle.id,
        state: bundle.state,
        digest: bundle.digest,
        bytes: bytes(bundle),
        payload: bundle.payload
      }

      concat(["#EhSurveys.Evidence.Bundle<", to_doc(fields, opts), ">"])
    end

    defp bytes(%{bytes: bytes}) when is_binary(bytes), do: "#{byte_size(bytes)} bytes redacted"
    defp bytes(%{bytes: nil}), do: nil
    defp bytes(%{bytes: other}), do: inspect(other)
  end
end
