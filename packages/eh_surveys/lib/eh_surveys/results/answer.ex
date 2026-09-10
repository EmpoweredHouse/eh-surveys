defmodule EhSurveys.Results.Answer do
  @moduledoc """
  One stored answer: which record it belongs to, which key it answers, which
  version of the definition asked, and what was given.

  The long shape — one row per answer rather than one per record — because it
  is what an export and a per-question read both want, and because a wide row
  per record cannot exist across versions: two versions of a definition need
  not declare the same keys.

  ## The version is on every row, and the label is on none

  §2.7 requires cross-version reads to key on `questions.key` and to carry the
  version, "because a question whose label changed is the same key and not the
  same question to a reader". This module takes that literally in both
  directions:

    * `definition_version` is on every row, never inferred from the slug;
    * **no label is on any row.** A label belongs to a version, so a page
      spanning three versions has three of them and printing one would be a
      claim nobody checked. A reader that wants the text reads the definition
      version it is reporting on — or reads one record whole with
      `EhSurveys.Results.submission/2`, whose pinned snapshot is the text that
      respondent actually saw and is therefore a fact rather than a guess.

  ## The value is the stored value, and its type is the stored type

  `value` comes out of `answers.value` as the field type wrote it: a number is
  a number, a `select_many` is its list in the order the record holds, a grid
  is its map. `question_type` is the type name that version declared, which is
  what a reader needs in order to know what the value is — and which may
  differ between two rows carrying the same key, because a version may change
  a question's type.

  Nothing is read from `signed_payload` (design §2.7, `canon-v1` §8.2).
  """

  @typedoc """
  One answer row. `superseded_by` is the record's, not the answer's: an answer
  is not corrected, a record is.
  """
  @type t :: %__MODULE__{
          submission_id: String.t(),
          definition_slug: String.t(),
          definition_version: pos_integer(),
          state: :complete | :withdrawn,
          question_key: String.t(),
          question_type: String.t(),
          value: term(),
          submitted_at: DateTime.t(),
          superseded_by: String.t() | nil
        }

  @enforce_keys [
    :submission_id,
    :definition_slug,
    :definition_version,
    :question_key,
    :question_type,
    :submitted_at
  ]

  defstruct [
    :submission_id,
    :definition_slug,
    :definition_version,
    :question_key,
    :question_type,
    :value,
    :submitted_at,
    :superseded_by,
    state: :complete
  ]
end
