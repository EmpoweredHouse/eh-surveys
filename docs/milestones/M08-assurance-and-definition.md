# M08 — Assurance ladder, Definition, publish

Phase: 1 · Estimate: 3d · Status: done · Depends on: M00–M03

## Goal

The first real code. A published definition exists as an immutable, checksummed
struct with a declared assurance level, and `publish/1` refuses anything that
cannot honour what it declares. No flow evaluation yet (`M13`), no persistence
yet (`M16`) — structs and pure functions only.

## Read first

`docs/design.md` §1 (the ladder) and §5 (Elixir idioms). `spec/canon-v1.md` §6.2
and §6.9 for what a definition contributes to a payload. Nothing else.

## Scope

In: `EhSurveys.Assurance`, `EhSurveys.Definition`, `EhSurveys.Gate`, the
draft/publish/restore/duplicate lifecycle, the definition checksum, and the
publish checks that do not need the flow graph.

Out: field types (`M09`), drafts (`M10`), canonicalisation (`M11`), the flow
graph and its analyser (`M13`), any database (`M16`).

## Deliverables

- `lib/eh_surveys/assurance.ex` — levels, ordering, `satisfies?/2`,
  `below_current/2`, `cost_profile/1`
- `lib/eh_surveys/definition.ex` — the struct, `draft_from/1`, `publish/1`,
  `restore/2`, `duplicate/2`
- `lib/eh_surveys/gate.ex` — `optional` / `required` / `blocking`
- tests for each, at the coverage bar the gates enforce: `minimum_coverage` in
  `packages/eh_surveys/coveralls.json`, which is 95

## Definition of done

- [x] The five levels are ordered, and `satisfies?/2` is total over every pair
- [x] `assurance` is a field on the **definition**, not global configuration —
      a test constructs a `:plain` and a `:signed` definition side by side
- [x] `publish/1` freezes: a published struct cannot be mutated through any
      public function, and this is asserted rather than assumed
- [x] `publish/1` computes a checksum over a canonical serialisation of the
      definition, and the docs state it is **not load-bearing** for verifying a
      submission (a submission carries its own question text)
- [x] `publish/1` refuses `:timestamped` with no timestamp client configured,
      with an error naming the config key to set **or** the level to drop to
- [x] `publish/1` warns, without refusing, when the level is lower than the
      previous version's
- [x] `draft_from/1` on a published version yields an editable draft; the
      original is unchanged
- [x] `restore/2` and `duplicate/2` each have a test showing what they do to
      `slug` and `version`
- [x] `@enforce_keys` covers every field that must be a decision rather than a
      default; a test asserts construction fails without them
- [x] `Assurance.below_current/2` finds a record sealed at a lower level than its
      definition's current one
- [x] Errors are `{field, {message, opts}}`, and one test shows `opts` carrying
      an interpolation value rather than a pre-formatted string
- [x] No runtime dependency added — `./scripts/core-only.sh` still passes

## Verify

    cd packages/eh_surveys && MIX_ENV=test mix gates
    ./scripts/core-only.sh

The conformance corpus stays red: nothing in this milestone touches
canonicalisation. `./scripts/conformance-expected-red.sh` must still pass.

## Decisions taken

- **The design reference disagreed with itself about the legal gate, and `M08`
  had to build one of the two.** §1.4 named `signature_mode` plus
  `tablet_signature_allowed`; the table set in §2.2 has one column,
  `signature_required`. Settled as one enum — `:none`, `:electronic`,
  `:handwritten`, `:wet_ink` — in `docs/adr/0007`, and §1.4 corrected. The
  mode-plus-flag shape can express states that mean nothing (wet ink with
  tablets allowed), each of which would have needed either a validation or an
  invented meaning. The tablet flag's real question — may a signature be
  captured on a screen? — is the difference between `:handwritten` and
  `:wet_ink`.

- **Publishing checks the legal gate too, which the checklist did not ask for.**
  `:electronic` and `:handwritten` are refused below `:signed`, because nothing
  below `:signed` captures a signature; `:wet_ink` is refused at every level,
  naming the reason. Same rule as the `:timestamped` configuration check and for
  the same reason (§1.2): a declaration that cannot be honoured should fail
  while somebody is authoring the form.

- **`publish/1` is `publish/2` with a default**, because configuration is
  resolved once into a `%Config{}` and passed explicitly (§5) rather than read
  through `Application.get_env/2` across the call graph. The default argument is
  the single resolution point; a test — or a host running two configurations in
  one VM — passes `config:` instead. `:previous` is an option for the same
  reason: this module reads no database, so the caller supplies the previous
  version until `M17` can.

- **`EhSurveys.Config` was built here rather than deferred.** The checklist's
  refusal of `:timestamped` has to name a configuration key, and inventing the
  key name in an error message without the module that reads it would be a
  fiction. It is 8 relevant lines. `Assurance.cost_profile/1` names the keys a
  level needs, so the publish check is a loop over data rather than a `case` per
  level, and a test asserts every key a level names is a key `Config` reads.

- **No `identity_method` on the definition.** §5 says
  `@enforce_keys [:identity_method]` without naming a module, and §2.2 puts the
  column on `submissions`, not `definitions`. It is a property of a *fill* — how
  this respondent was identified — so it is enforced on the submission struct
  when that exists (`M11`), not here. `@enforce_keys` on the definition covers
  `:slug`, `:kind`, `:assurance` and `:signature_required`.

- **No `title` on the definition either.** §2.2's column list has none, and a
  definition is identified by `slug`; human-readable text lives on sections and
  questions. Adding one would have been an extra column that `M16`'s migration
  then had to match, in exchange for nothing this milestone needs.

- **`kind` is a host-chosen atom the library never interprets** — the same
  decision `canon-v1` §6.2.3 makes for `channel`, and for the same reason.
  It is constrained to the §5.1 identifier pattern for two reasons that are not
  semantics: it is a queryable column, and it is inside the checksum
  serialisation, where an unconstrained value would raise an escaping question.

- **The checksum names its own serialisation: `d1-sha256:<hex>`.** Tagging it
  mirrors `canon-v1` §7, and it earns its keep immediately: content — sections,
  questions, edges — is not in the struct until `M09`, so the serialisation will
  gain members, and a checksum written under `d1` stays readable as what it was
  rather than becoming a mismatch nobody can explain. What it covers is the
  seven declared members; what it deliberately excludes is `status`,
  `published_at`, `published_by` and itself, because the circumstances of
  publication are not the definition. Asserted both ways: a test changes each
  covered member and requires a different digest, and publishes the same draft
  twice at different times under different publishers and requires the same one.

- **§5.1 is matched without a regular expression.** Three function clauses over
  the binary instead. The pattern is frozen, the check is on the hot path of
  every publish, and it keeps the library independent of Elixir's compiled-regex
  lifecycle — a `~r//` in a module attribute is exactly the kind of thing that
  becomes a deprecation warning in a language release, and this package's gates
  treat warnings as errors.

- **Freezing is asserted by enumerating the public surface.** "A published
  struct cannot be mutated through any public function" is a claim about
  functions that do not exist yet as much as about the ones that do, so the test
  compares `Definition.__info__(:functions)` against a list it maintains, and
  applies every one of them to a published version. Adding a function without
  considering the freezing rule fails the suite with a message saying so. The
  claim is otherwise unfalsifiable by testing, which is how it would rot.

- **Errors carry interpolation values, never formatted strings.** The
  `:timestamped` refusal is
  `{:assurance, {"level %{level} needs %{key} configured; configure it or drop
  to %{drop_to}", [level: :timestamped, key: :timestamp_client, drop_to:
  :signed]}}`, and `drop_to` is computed as the strongest level that costs
  nothing rather than written into the message. One test formats it the way a
  host would, to show the message is genuinely a template.

- **`packages/eh_surveys/README.md` still said `TODO: Add description`** — the
  `mix new` default, shipped in the package's Hex `files` list since `M00`, and
  a literal `TODO` in a milestone whose definition of done forbids them. Fixed
  here rather than left for `M33`. The root README's "nothing is implemented
  yet" is now false too, and says what is true instead.

- **The `core-only` gate was invented-failing, and could also have false-passed.**
  It captured `mix run`'s stdout to read the dependency list, and Mix writes
  `Compiling N files (.ex)` there — so on any cold checkout, which is every CI
  run, the gate reported a dependency named "Compiling 1 file (.ex)". The same
  capture silenced stderr, so a snippet that failed to run returned an empty
  string, which the gate read as *no dependencies*: a green light for the one
  thing it exists to catch. Fixed by warming the build first and prefixing the
  answer, so the check can only fail closed. Verified both ways — cold, and with
  a genuine runtime dependency temporarily declared. An `M00` deliverable, but a
  gate this milestone's definition of done depends on.

- **Coverage is 100% on the four new modules**, against a bar of 95. Not a
  target worth chasing in general, but at this size the uncovered line would
  have been a branch nobody had thought about.
