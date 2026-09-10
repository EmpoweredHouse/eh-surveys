defmodule EhSurveys.Timestamp.Candidate do
  @moduledoc """
  A record at `:timestamped` that carries no token yet: which record, and the
  digest a token would be taken over.

  A store answers `EhSurveys.Store.list_unstamped/3` with these.

  ## Why this state exists at all

  Not because something failed. `EhSurveys.Submission.complete/2` **cannot**
  obtain a token: the token is taken over the digest completion produces, so
  the digest has to exist first. Every `:timestamped` record is therefore
  unstamped for some interval — a short one when the authority answers, a long
  one when it does not, and the same interval either way as far as the record
  is concerned. `docs/design.md` §1.2 puts the configuration check at
  publication for the related reason: the wrong time to discover a problem is
  while somebody waits at a desk.

  So the honest thing is to name the state rather than to imply it cannot
  happen, and to let a host enumerate it rather than keep a second copy of
  which records it has stamped. That copy is the cost this callback exists to
  avoid: a host tracking stamped-ness in its own table would be maintaining a
  duplicate of library state, and ADR 0014's finding is that the first thing
  to drift between two records of one fact is the one nobody notices.

  ## What it deliberately does not say

  **Whether this record ought to be stamped now.** That needs a schedule, and
  ADR 0016 retired the obligations model precisely because a schedule needs the
  host's calendar, its priorities and its budget. This says which records are
  in the state; which of them to stamp, in what order, and what to do when an
  authority is down is the host's worker, exactly as `EhSurveys.Policy` answers
  *is this record stale* for a record the host selected.

  **Anything a respondent wrote.** Three columns and no answer, no path, no ink
  and no canonical bytes — which is what lets a host page this without an
  authorised read, the reading `EhSurveys.Verification` and
  `EhSurveys.Orphans` already established (ADR 0023). It is also why this is
  not `EhSurveys.Verification.Seal`: a seal carries the record's bytes because
  a digest cannot be checked without them, and a stamp needs the digest alone.

  **Anything about `:qualified`.** That level is a documented seam, and what it
  would require is not this library's to say. `list_unstamped/3` names records
  at `:timestamped`.
  """

  alias EhSurveys.Integrity

  @enforce_keys [:id, :digest]

  defstruct [:id, :digest, :submitted_at]

  @type t :: %__MODULE__{
          id: String.t(),
          digest: Integrity.tagged(),
          submitted_at: DateTime.t() | nil
        }
end
