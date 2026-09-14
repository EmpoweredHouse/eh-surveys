# Traps

Things that have already cost somebody a day in this repository. This file
has 115 traps. Not rules — `CLAUDE.md` has those — and not decisions — `docs/adr/`
has those. Each entry is a place where the obvious thing is wrong and the
wrongness is quiet: a function that returns something other than its name
suggests, a gate that passes because it stopped looking, a library that raises
where its documentation says `false`.

Read the group that covers what you are about to touch. Front to back is not the
intended use.

**Every entry carries one of three tags**, because the three ask different
things of a reader. A tag is not how expensive the trap was. It is what stands
between you and it today.

`[theirs]` — 48 of them are facts about software this repository does not own:
OTP, Dialyzer, Hex, PostgreSQL, ExUnit, Plug, LiveView, OpenSSL. Nothing written
here removes one. A wrapper can reduce it to a single place, and the entry then
names that place, but the knowing stays yours.

`[closed]` — 26 are defects this tree no longer has. The fix is in, and the entry
is why the current shape is the shape it is. Read one before tidying something
that looks odd; otherwise you are not carrying it.

`[live]` — 41 are live: true of this tree today, with nothing but a reader
between them and the next mistake. Each is either a shape this library chose and
keeps, or a shape nobody has designed away yet — and this file does not say
which, because that is an argument for a decision record rather than a tag.

## How this file works

**Numbers are stable.** They are cited from inside this file and from commit
messages, so a retired entry keeps its number and says what retired it, the way
`IMPLEMENTATION.md` keeps a retired milestone's row. Renumbering to close a gap
breaks every citation at once.

**A new trap goes in the group it belongs to, with the next free number**, and a
lead sentence somebody can scan. One trap is one mistake that has actually been
made, plus what to do instead. A rule nobody has broken yet belongs in
`CLAUDE.md`; a decision belongs in `docs/adr/`. `docs/adr/0033` records why this
file exists here rather than in either of those.

## Before you trust a gate

**1. [live] Green locally is not green in CI.** Before closing anything:
`./scripts/ci.sh` — the last run on a branch, job by job, non-zero on any job
that is not `success`. Still live, because nothing makes you run it. `M29` was
closed reporting every gate green on the strength of local runs while `main`
was red on four jobs, and neither review caught it because both read the diff
rather than the repository. It has since earned its place twice running: the
gates in 4 and 93 each passed on a warm checkout and failed on a fresh one.
Read the **jobs**, which is what that script does: a run's own conclusion is
`success` while a job inside it is red, and a skipped job is a gate that did
not run.

**2. [theirs] `git ls-files` sees only tracked files.** A gate meant to catch
something while it is being written has to use
`--cached --others --exclude-standard`, because at that moment the file is
untracked. `scripts/examples.sh` reported "all green" over a package file
calling `Kiosk.Form`.

**3. [theirs] `path: *"` matches `plt_local_path: "priv/plts"`.** The key is a
suffix of the other key, so the layering gate spent its whole life checking
Dialyzer's PLT directory. Anchor on the key, not on its tail.

**4. [theirs] Resolving a path with `cd` cannot tell "does not exist" from
"outside the tree".** `priv/plts` exists after the first Dialyzer run and does
not exist in a fresh clone, so the same script passed locally and failed in CI.

**5. [theirs] `grep` in a command substitution under `set -e` ends the script
silently** when it matches nothing — and nothing is sometimes the right answer,
since the core has no dependencies. A gate that exited early looks exactly like
a gate that passed.

**6. [closed] `:only` in a dependency is not an exemption.**
`scripts/core-only.sh` and `scripts/tsa.sh` read every `:only` as "not a runtime
dependency", so `only: [:prod, :test]` — which ships — passed both. What exempts
is absence from `:prod`, or `runtime: false`.

**7. [closed] A script that gates on a tool's version has to check that version
explicitly.** `packages/eh_surveys_tsa/test/fixtures/generate.sh` needs OpenSSL
3.5 or newer, and asserts it rather than mentioning it in a comment.

**8. [live] A tool that produces a proof must not filter out what would
undermine the proof.**

**9. [theirs] With `LANG` unset, `IO.puts` escapes everything outside latin1.**
A marker a gate greps for has to be ASCII, or the gate depends on the locale of
whoever runs it.

**10. [theirs] `mix run` writes "Compiling N files (.ex)" to stdout.** A shell
capturing its output has to take `tail -n 1` and check the shape of what it got.
See 93.

**11. [closed] `restore-keys` on a cache holding a PLT defeats the hash.** Fixed
in `04c6c30` for the three packages that reach the core through `path:`: the PLT
has its own cache with no `restore-keys`, while `deps` and `_build` keep the
prefix. The core's own `dialyzer` job keeps the prefix on its PLT as well, and
that is the difference rather than an oversight — it has no `path:` dependency,
so the `mix.lock` its key hashes describes everything the PLT holds.

**12. [closed] Retired by `docs/adr/0034`.** It said the `neutrality` job needs
a secret rather than a patch, and that the gate must not be made to pass by
weakening it. The denylist still lives outside this repository and is still the
only way the name half can run — what changed is that nobody is going to write
one, so the script now runs the scheme half alone and says so instead of
failing. The warning it carried survives the retirement: weakening a gate to
clear a red build is still the defect. This was cleared by a decision, recorded
before the change, with the history searched first.

**13. [theirs] A pull request from a branch cut before fresh commits on `main`
shows their content as additions.** Check `git merge-base`, and read the SHA
rather than the branch name.

**14. [live] Read a review as proposals rather than verdicts** — and then act on
them. Between `M17` and `M34` the local review and CodeRabbit found more than
eighty distinct defects between them, and not one repeated. CodeRabbit's best
findings, four milestones running, were about **claims rather than code**.

## Editing this repository with a script

**15. [theirs] Run `mix format` after every scripted edit.**

**16. [theirs] A substitution run just after `mix format` can miss silently**,
because the formatter broke the line. Assert the needle is present before every
replace.

**17. [theirs] A `python3` block making several substitutions writes nothing at
all if one of them raises.** After such a block, check with `grep` rather than
trusting the exit code.

**18. [theirs] A `python3` block editing two files must assign and write each
one explicitly.** Reusing `p` after `p.write_text(s)` quietly writes one file's
content into the other; that is how a whole `channel.ex` was lost.

**19. [theirs] Appending `++ if …` to a keyword-form `if` without parentheses
does not parse.**

## Elixir and OTP

**20. [theirs] `put_in(map.a["b"]["c"], v)` returns the whole outer map**, not
the branch.

**21. [theirs] `%__MODULE__{}` in a function head does not carry the field types
from `@type t`.**

**22. [theirs] `for` over `query!` produces `unmatched_return`.** Use
`Enum.each` with an explicit `_ignored =`.

**23. [theirs] `Task.async_stream/3` links.** An `exit` inside the task kills
the caller.

**24. [theirs] `function_exported?/3` needs the module loaded** —
`Code.ensure_loaded!/1` first.

**25. [theirs] `Inspect` has to be total.** Reaching through `struct.a.b.c`
inside `defimpl Inspect` raises on a partially built struct, which is exactly
when somebody is inspecting one.

**26. [theirs] A name ending in `?` has to return a boolean.**

**27. [theirs] Use `Application.get_application/1`, not path matching against
`:code.lib_dir/1`.** `mix compile` consolidates protocols into the *project's*
directory.

**28. [theirs] An excluded test is still a compiled test.** `@tag` and
`ExUnit.start(exclude:)` do not stop the compiler resolving the call, so a
function absent from one OTP release is a warning — and these packages make
warnings errors. Reach through `apply/3`.

**29. [theirs] `String.to_existing_atom/1` for a `kind`, never `to_atom/1`** —
and see 90, because on data from a client the existing-atom version is a trap of
its own.

## Dialyzer and its PLTs

**30. [theirs] A PLT in an optional package goes stale after a core change.**
`rm -f packages/<package>/priv/plts/*deps-test.plt*` before trusting Dialyzer.

**31. [theirs] 30 is about *dependencies*, not about the package's own
modules.** A PLT does list those, but Dialyzer re-analyses everything in
`files:` and that shadows the PLT copy. The core is a dependency of the three
optional packages, so their cache keys hash its sources — including `mix.exs`,
which is why the version change in `M34` invalidated all three PLTs at once.

**32. [theirs] Dialyzer reports `missing_range` when a module named at runtime
is called.** Put a private helper with an explicit `@spec` at the boundary — and
one helper serving two `:ok` shapes corrupts the type of every caller, so split
them.

**33. [theirs] `elixirc_paths` pointing outside the project needs an absolute
path.**

**34. [theirs] A package that compiles test support into the application needs
`plt_add_apps: [:ex_unit]`.**

**115. [theirs] `mix gates` runs Dialyzer in `MIX_ENV=test` and `mix dialyzer`
by hand runs it in `dev`, so they consult two different PLTs.** Every package
sets `preferred_cli_env: [gates: :test]`, and `priv/plts/` holds both
`…_deps-dev.plt` and `…_deps-test.plt`, each with its own `.hash`. Green in one
says nothing about the other.

What that costs is 30 arriving in disguise. After a core change, `mix gates`
reported `call_to_missing` — `Call to missing or private function
EhSurveys.Fill.page_at/3` — for functions that plainly exist, while printing
**`PLT is up to date!`** in the same run. Checking it the obvious way,
`mix dialyzer`, came back with `Total errors: 0` because that is the *dev* PLT,
which makes the failure look like a defect in the gate rather than a stale
cache. The remedy is 30's, in the environment that is actually failing:

    MIX_ENV=test mix dialyzer --force-check

Read the environment before reading the warnings. 30 and 31 are the staleness
itself; this entry is why the first thing you try does not clear it.

## ExUnit and the shape of a test

**35. [theirs] `assert pattern = expression, message` does not do what it looks
like.** `assert/2` evaluates its first argument and checks it for truth, so a
failed match raises `MatchError` and the message never appears. Split them.

**36. [theirs] `:code.which/1` returns `:cover_compiled` under
`mix test --cover`,** so every assertion that reads a beam passes vacuously.
`:cover.is_compiled/1` gives the file, but `:cover` lives in `tools` — ask it
only when `:code.which` returned `:cover_compiled`. And assert that the number
of modules examined equals the number of modules, before asserting anything
about the result.

**37. [theirs] A module defined inside `describe` is aliased only lexically,
from its definition downwards.** Define mocks and `defp` at the top of the file.

**38. [theirs] A module attribute does not reach a nested `defmodule` in a test
file.** Write the value out.

**39. [theirs] `setup` cannot return `{:skip, reason}`** — it raises.
Conditional skipping is `@describetag` plus
`ExUnit.start(exclude: [tag: false])`, and the condition gets an assertion of
its own.

**40. [closed] Extending `EhSurveys.Store` used to break the mocks.**
`EhSurveys.Store` has nineteen callbacks, and four mocks implement it:
`packages/eh_surveys/test/support/memory_store.ex` in full, and
`AuthoringTest.Faulty`, `ResultsTest.Halting` and `Web.RouterTest.Confused`,
which bend one answer each and take the rest from
`EhSurveys.MemoryStore.Delegating`. That macro reads the callback list from the
behaviour itself, so a twentieth callback reaches all three without a file
being edited — before it, each of them wrote out the other eighteen by hand and
a new callback broke all three at once.

**41. [live] Warnings at publish multiply.** A `:required` question before a
terminal, a section holding one question (`:sections`), and a `:plain`
definition carrying a `consent` or `signature` question (`:assurance`).
Assertions shaped `{:ok, published, []}` fall over — **filter by key**:
`for {:sections, w} <- warnings, do: w` — and accept `_warnings` where the
warning is not what the test is about, with a comment saying why.

## The core library's own shape

**42. [live] `EhSurveys.Question` has `:section` and no `:position`.** Question
order is list order.

**43. [live] `Position` has
`@enforce_keys [:steps, :next, :answers, :page, :section]`.**

**44. [live] `Descriptor.for/3` raises `Enum.OutOfBoundsError`** when a page
names a section outside the list.

**45. [live] `Descriptor`'s status is `:asking | :complete`, and its field is
`questions`, not `fields`.**

**46. [live] `Runner.outcome(state, key, :presented)` is accepted only for a
`statement`.**

**47. [live] A fill driven through `Runner` without `now:` expires.** The
fixture's `started_at` is 2026-09-07, so every transition needs `now:`.

**48. [live] A record has to carry the questions of the published definition.**
Build the draft from `published.questions`.

**49. [live] A definition at `:signed` or above must declare a `signature`
question with a `:blocking` gate**, or `publish/2` refuses. Ready-made:
`EhSurveys.TestDefinition.signed_content/0` and `new_signed/1`.
`TestDefinition.content/0` publishes to `:sealed` at most.

**50. [live] A fill at `:signed` needs two things at once**: `subject_ref` on
the grant *and* `signer_role` at `complete/2`.

**51. [live] `Definition.warnings/2` has two producers** — `lowered/2` and
`unproven/1` — both keyed `:assurance`, so `errors[:assurance]` returns the
first. Assert against the list.

**52. [live] The `:plain` warning has two message variants** depending on
`retention`, and appears only when the definition has a `consent` or `signature`
question. A satisfaction survey at `:plain` publishes clean.

**53. [live] `identity_method` is required at every level**, not from `:signed`
upwards. `docs/adr/0021` and `docs/adr/0027` carry sentences that are no longer
true about this, deliberately: a closed record keeps its text and
`docs/design.md` §1.1 carries the correction. Do not "fix" them — and see 98,
because the path and count checker skips those directories for the same reason.

**54. [live] A refusal is wrapped.** `Authoring.authorize/2` returns
`{:error, {:unauthorized, {:denied, reason}}}`.
`EhSurveys.Access` has ten actions and the set is closed, so an action it does
not know is refused rather than passed to the host.

**55. [live] Publishing the same slug and version twice** is
`{:error, {:conflict, :published_definition}}`.

**56. [live] A fixture pretending to be a version change has to bump
`version`.**

**57. [live] The `canon-v1` §6.5 projection is one function:
`EhSurveys.Question.snapshot/1`.** There were three copies; `M26` merged them.
Do not introduce a fourth. Adding a member breaks the 56 canon vectors,
deliberately.

**58. [live] An error message is not a place for a respondent's content.**
Interpolate the *configuration*, never the answer.

**59. [live] A `Regex` inside a struct makes the checksum non-deterministic**
(`docs/adr/0013`).

**60. [live] `Submission.load/1` re-encodes a sealed record and compares it
against the stored bytes.** To test a degenerate snapshot, use a `:plain`
record.

**61. [live] `Tombstone.of/3` is positional**: `of(record, ground, erased_at)`.

**62. [live] `Assurance.satisfies?/2` admits `:qualified` where `:timestamped`
is meant.** For stamping, the level has to *equal* `:timestamped`.

**63. [live] Ink coordinates are normalised to 0..1** (`spec/canon-v1.md`
§6.7.1), not pixels. `[[0, 0], [10, 10]]` is rejected.

**64. [live] `retention: {:statutory, n}` counts YEARS; `validity: {:days, n}`
counts DAYS.** Side by side, `{:statutory, 2920}` reads as eight years and is a
retention expiring in the year 4946 — and it is the number `erase/2` refuses on.

**65. [live] A stored moment comes back with six fractional digits.** Compare
with `DateTime.compare/2`, or normalise: `EhSurveys.Timestamp.stored/1` exists
because a store doing neither called an idempotent retry a conflict. The column
normalises precision because it must; a verdict keeps the token's own precision
because it cannot claim more than the token does.

## The conformance suite and its fixtures

**66. [live] In `Store.Conformance`, the default grant from `filters!/3` carries
the fixture's scope** (`%{"tenant" => "acme", "site" => 3}`). Without it every
read comes back empty (`docs/adr/0024`).

**67. [live] `Store.Conformance.Fixtures.definition/1` promotes the `sign`
question's gate to `:blocking` exactly when the level is `:signed` or above.**
The level is read once, into a variable, and is meant to stay that way.

**68. [live] `Fixtures.record/2` sets `flow_version: "flow-v1"` explicitly,
including at `:plain`.**

**69. [live] `Store.Conformance` publishes `:timestamped` only with
configuration**:
`config: Config.resolve(timestamp_client: EhSurveys.Store.Conformance.Client)`.
The stub ships in `lib/` because a host running the suite needs it too.

**70. [live] `Store.Definition.from_rows/2` requires the `sections` and
`section_position` members** — deliberately.

## PostgreSQL

**71. [theirs] `$n::jsonb` is not `$n::text::jsonb`.** Always the second. The
same goes for `$n::text::numeric`, `$n::text::boolean` and `$n::text::date`.

**72. [theirs] Numbers in `jsonb`**: `1.0e10` comes back as an integer.
`Postgres.Json` formats floats itself and reads columns as `::text`.

**73. [theirs] An interrupted run leaves debris in `public`.** If "default
public prefix" or "migration collision" suddenly fails, clean the schema and
`DELETE FROM public.schema_migrations WHERE version = 9010001`. Debris also
slows every later run: if the suite takes a quarter of an hour instead of two
minutes, look at `pg_stat_activity`.

**74. [live] Adding a schema version moves
`packages/eh_surveys_postgres/test/migration_test.exs`.**
The schema is at version 6, and every version's SQL is frozen byte for byte
once it ships.

**75. [closed] In `migration_test.exs`, assert `Schema.latest/0` rather than a
literal.**

**76. [theirs] `LEFT JOIN … WHERE r.id IS NULL` is an anti-join only until
`r.id` appears in the `SELECT`.** Write `NOT EXISTS`.

**77. [theirs] A keyset spanning two tables is not sargable.**

**78. [live] The trigger refuses an `UPDATE` even to the schema's owner.** Build
a bad row for a test with `INSERT`, not `UPDATE`.

**79. [live] Three of the four packages gate coverage and the fourth does not.**
`eh_surveys`, `eh_surveys_postgres` and `eh_surveys_tsa` each run `coveralls`
rather than `test` in their `gates` alias and each carry a `coveralls.json`
holding the floor — read the file rather than trusting a number written
anywhere else, including here. **`eh_surveys_web` measures nothing**, which is
the half of this entry that can still bite: a reader who has seen three
packages fail on a floor will assume the fourth would too.

The floors are not the same number and that is deliberate. The core's was set
when it measured far above it, so it carries slack; `M51` set the other two at
the point they actually measure, because a floor with slack in it notices
nothing. Lowering one is a visible diff in a gate.

The examples and the guides gate no coverage at all, and that is a decision with
a reason rather than a gap (`docs/adr/0032`).

## The timestamp package and RFC 3161

**80. [theirs] `:public_key.verify/4` with an EC key needs
`{{:ECPoint, _}, params}`.** The point on its own raises `ArgumentError` rather
than returning `false`.

**81. [theirs] `:public_key.pkix_path_validation/3` has no "as of" option** and
judges against `calendar:universal_time()`. It also rejects every TSA
certificate as `:unknown_critical_extension`.

**82. [theirs] OTP has no documented CMS decoder.** As an oracle in a test, yes.
On the critical path, no. See 83.

**83. [theirs] `CryptographicMessageSyntax-2009` is in `public_key/ebin` on OTP
28 and is absent on OTP 27.**

**84. [theirs] The first subidentifier of an OID is a base-128 varint, not one
octet.** And more generally: a fix that stops at the first failing case leaves
the second one where it was.

**85. [closed] `EhSurveys.Tsa.Der.assert_tag!/3` asserts, and answers `:ok`
rather than the value.** Which is right — eighteen call sites are asserting and
none of them wants it back — and the name is what was wrong: it was `expect!`,
which reads like a reader, so `value = expect!(tlv, tag, what)` bound `:ok` and
nothing complained.

**86. [closed] Do not compute a digest inside the six-second window in
`generate.sh`.** The digest is computed *before* the window, and the elapsed
time is asserted.

## The HTTP package, and a host that mounts it

**87. [closed] `Plug.Router.forward/2` calls `init/1` at compile time** and
stores the result in a module attribute — and an anonymous function cannot be
escaped into one. `EhSurveys.Web.Options.validate!/1` defaulted `:context` to
`& &1`, so the mount shown in the package's own documentation did not compile,
and ninety-five tests missed it because every one of them mounts through
`Router.call(conn, Router.init(opts))`. Fixed with `&Function.identity/1`;
`packages/eh_surveys_web/test/mount_test.exs` is a compile-time assertion before
it is a test.

**88. [theirs] `Plug.Router` wraps exceptions in `Plug.Conn.WrapperError`** —
read `error.reason`.

**89. [live] A Plug route added after `get "/submissions/:id"` does not
collide** — but add it next to that one, not at the end of the file.

**107. [live] `EhSurveys.Web.Router` reads the raw body, so a Phoenix host must
keep `Plug.Parsers` off its path.** Every route with a body calls
`Plug.Conn.read_body/2`, and a body can be read once — so a generated Phoenix
endpoint, which runs parsers above its router, forwards a conn whose body is
gone. The router now says so — a body that reads empty while `conn.body_params`
holds something is a body somebody else has read, and the answer is `400`
`body_already_read` rather than the old `422` listing every required member of
a request that carried all of them. It cannot repair the request: the bytes are
gone, and a router that helped itself to another plug's parsed params would be
accepting whatever parser a host happened to mount. So the constraint is still
live and only the symptom got cheap. `examples/headless` never meets it: a bare
`Plug.Router` has no parsers. ADR 0019's "writes the same `forward` and nothing
else changes" is true of the forward and not of the endpoint around it.

## The examples

**90. [closed] `String.to_existing_atom/1` on data from a client raises**, and
in LiveView that kills the process halfway through a fill. Map the three
permitted strings explicitly.

**91. [theirs] `render(%{done: digest} = assigns)` in LiveView also matches when
`digest` is `nil`,** because `assigns` always carries the key. It needs
`when not is_nil(...)`, or the screen never draws a question.

**92. [theirs] `Registry` unregisters on the monitor message, which arrives
*after* the process dies.** `whereis/1` briefly returns a dead pid, and a loop
that reconnects immediately hears "device busy". `Kiosk.Registry.await_gone/2`
is that gap.

**108. [closed] A LiveView host needs `:protect_from_forgery`, and nothing says
so until the page flickers.** The root layout's `get_csrf_token/0` hands the
page a token; `Plug.CSRFProtection` is what puts the matching one in the
**session**. Without that plug no session is written at all — no `Set-Cookie` on
the response — so the socket's join cannot be verified, LiveView answers the
client `stale`, and the client falls back to a full page request. Which renders,
connects, is told `stale` again, and reloads: several hundred times a second,
responding to no click, with **no error in the server log**. `examples/kiosk`
shipped without it and its README has told readers to click through it since the
day it was written. The way to find it is `curl -D - <url>` and noticing the
absent cookie; the console shows
`unauthorized live_redirect ... {reason: stale}` only once `live_session` exists
to make that message accurate.

**109. [closed] `render_errors:` names a module that has to exist.** Every
generated Phoenix `config.exs` names one, and an example that copies the config
without the module turns every `404` into a stack trace — including the one
request a browser makes without being asked, `/favicon.ico`.
`no "404" html template defined` is the log line, and it arrives once per page
load, which on top of 108 is thousands of them.
`Phoenix.Controller.status_message_from_template/1` is the whole implementation.

**110. [closed] `phx-value-value` on a `<button>` is silently overwritten with
`""`.** LiveView's `extractMeta` collects every `phx-value-*` attribute into the
payload and then does `meta.value = el.value` for any element whose `value`
property is defined and is not a form — and a `<button>` with no `value`
attribute has `value === ""`. So the browser sends an empty string where the
markup plainly says `true`, and the channel answers "needs to be yes or no, and
this screen sent \"\"". Put the value in the button's **own** `value` attribute.

What makes it expensive is that **`Phoenix.LiveViewTest` does not reproduce
it**: `element(...) |> render_click()` reads the `phx-value-*` attributes and
sends them, so the test clicking that exact button passes while the screen is
unusable. `examples/kiosk` shipped this from `M31` until `M43` — every
`boolean`, `consent` and `select_one` question unanswerable in a browser, with
28 green tests over it. Only opening the page finds it, which is what
`docs/adr/0016` costs and accepts. The guard that is possible is a test
asserting the **markup**, and `test/fill_live_test.exs` has one.

`M46` added the other half, because that test covers one example and one
rendered screen while the hazard covers every screen either example grows:
**`scripts/examples.sh` refuses the attribute across the whole tree.** It is a
prohibition rather than a count — there is no permitted number — and it greps
for `phx-value-value=` with the `=`, so the paragraphs documenting the trap do
not trip it. A caller who believes they need it on an element the browser
leaves alone argues that in an ADR.

Trap 113 is the sibling defect in the same file: a button that submits the form
it sits in, which `render_click/1` also does not reproduce.

**111. [live] A LiveView served on `127.0.0.1` refuses a socket opened from
`localhost`.** Same host, different origin: `check_origin` compares the string,
so a page that renders perfectly never becomes live, clicks do nothing, and the
only sign is `Could not check origin for Phoenix.Socket transport` in the server
log — nothing in the browser but a bare WebSocket error.

Both READMEs still say to open `127.0.0.1`, and typing `localhost` is the
natural thing to do anyway — which is why `M48` stopped punishing it. Both
examples now set `check_origin: ["//127.0.0.1", "//localhost"]` beside the
`url:` it is derived from, so either spelling works.

**The trap stays**, because `url:` is the part a host copies and `check_origin`
is the part it does not: an endpoint configured from these examples' `url:`
line alone still has the defect. Check the address before debugging the page,
and check `check_origin` before checking anything else.

This entry is why `M48` is a line of configuration rather than a fourth
paragraph. It was in the tree, it was read aloud while the first occurrence was
being diagnosed, and the second happened an hour later to the same person — a
hazard walked into by somebody holding its documentation is not documented.

**113. [theirs] A `<button>` inside a LiveView form is a submit button unless it
says otherwise, and `render_click/1` does not reproduce the submit.** HTML's
default for a button with no `type` is `submit`, so a `phx-click` button
rendered inside a `phx-submit` form does **two** things per click: sends its
event and submits the form. `examples/studio`'s decline button did exactly that
— the submit moved nothing, because the page's other questions were blank, so
the screen reported the first unrecorded question and a respondent declining the
fourth question watched the error appear on the first.

`Phoenix.LiveViewTest` sends the `phx-click` event and does **not** submit the
enclosing form, so `mix test` said 19 tests, 0 failures on both sides of the
fix. Trap 110's sibling, and found the same way: by opening the page. Give
every button an explicit `type`, including the ones that are correct — a file
where three state it and one does not is what produced this.

Unlike trap 110 this is **not** gated. That attribute is a literal string a
grep can refuse; "a button inside a form with no type" is a structural property
of rendered HEEx, and a grep for it would either miss the nested components
these screens are built from or refuse the buttons that are already right.

**112. [theirs] `lsof -ti :4041 :4042` clears 4041 and silently leaves 4042.**
Only the first argument is read as a port; the second is read as a **filename**, so lsof
prints `status error on :4042: No such file or directory` on stderr, exits
successfully, and the `xargs kill` that follows kills nothing on it. The next
`examples.sh` run then dies in the studio endpoint with `:eaddrinuse` and looks
like a port nothing is holding, because checking it with the same command
reports it free. Use one invocation per port: `lsof -ti tcp:4041` and
`lsof -ti tcp:4042`.

**114. [closed] `--on-accent` is the page's dark ground in the dark theme, and
that is not a mistake.** The dark palette's accent is a **light** blue, so the
white that reads at 5.87:1 on the light theme's accent reads at 2.52:1 on this
one — below the 4.5:1 of WCAG 2.2 SC 1.4.3, on the primary control of a screen
held at arm's length. Flipping the token to the page ground gives 7.19:1.
Somebody tidying a dark value out of a dark theme puts the defect back.

Found by CodeRabbit in `M49`, on a `button[type="submit"]` that had shipped that
way since it was written, under a green suite and ten green gates. `M50` stopped
it being a comment: `scripts/contrast-check.py` computes every text pair in all
three `<style>` blocks, in both themes, and `scripts/examples.sh` runs it.
Restoring `#ffffff` turns four rules red with the ratio printed.

## The guides

**93. [closed] `mix run` compiles the project *and its dependencies*** before
running the script, and one of the core's dev dependencies emits a compiler
warning of its own. A gate reading `warning:` out of captured output takes it
for the guide's. Warm the build *before* capturing, and run with `--no-compile`.

**94. [closed] `MIX_ENV=test` in the core compiles `test/support`,** so a guide
written under `:test` can reach `EhSurveys.MemoryStore` or
`EhSurveys.TestDefinition` — `@moduledoc false` modules that are not in the
released package. Run in `dev`: that is the environment a reader has.

**95. [closed] A ceiling on unexecuted blocks is satisfied by deleting code, and
a floor on executed ones by moving it.** Count both.

## The documents, and the checkers over them

**96. [closed] `./scripts/docs.sh` does not start with `scripts/`.** A path
checker that does not strip `./` was checking no script path at all in
`README.md`, `CLAUDE.md` or `CONTRIBUTING.md` — the most frequently named paths
in the tree.

**97. [closed] A pattern for a counted claim has to be narrow, and the number
needs a word boundary.** `{} vector corpus` with a space matches "one vector
corpus" — the English word rather than a count — and a milestone id written
before a phrase donated its own digits to the count.

**98. [live] `docs/adr/` and `docs/milestones/` are exempt from the path and
count checks, and that is not a convenience.** A closed record keeps its text
and **names what was rejected** — `docs/adr/0032` names a package this
repository deliberately does not contain, and a path checker reading it would
demand that the package exist. A plan names what has not been built yet.

**99. [closed] An ADR header parser has to be tolerant, rather than the records
tidy.** `docs/adr/0030` writes its status in bold and runs its header over four
lines. Widen the parser; editing a closed record to suit a tool is the tool
deciding what the decision said.

**105. [closed] A trap number cited from code is checked.** `scripts/docs.sh`
resolves every `trap N` and every `` `docs/traps.md` N `` in the tree, code as
well as prose, and fails on one with no entry behind it. Four comments in
`scripts/examples.sh` and `scripts/guides.sh` once cited the list a handoff
prompt carried before `docs/adr/0033`, a numbering with no successor, and two
of them landed on unrelated entries here rather than on nothing — the worse
half, because a citation that resolves is not read twice. `docs/milestones/` is
exempt and keeps its `M29`'s trap 57: a closed record keeps its text (98). A
bare cross-reference inside this file — "see 90" — is not checked, because a
pattern loose enough to catch one matches every number in the prose.

**106. [live] An ADR may name what does not exist yet; the document it corrects
may not.** The inverse of trap 98, and the temptation is at its strongest
exactly where the two meet: `CLAUDE.md` requires a contradiction of
`docs/design.md` to carry **both** an ADR and a correction to that document, so
they get written in one sitting — and `docs/adr/` is exempt from the path check
while `docs/design.md` is not. A correction citing the directory the decision
has just authorised goes red until the directory exists, and if the checker let
it through it would be a sentence false from the day it was written, which is
the defect `docs/adr/0032` recorded about the LiveView sentences. Point the
correction at the ADR, and let the milestone that builds the thing add the
pointer.

## Publishing

**100. [closed] A path dependency is not a hex dependency.** `mix hex.build`
**drops** it, and says so in a note rather than an error, so each optional
package would publish declaring no dependency on the core at all. Adding a
version requirement *beside* the path does not save it: it takes a branch
(`EH_SURVEYS_PUBLISH`) and a gate that reads the dependency back out of the
**built tarball's metadata**.

**101. [closed] `~>` does not match a pre-release.**
`Version.match?("0.1.0-dev", "~> 0.1")` is `false`. Four packages at `0.1.0-dev`
with a `~> 0.1` requirement are three packages a consumer cannot resolve.

**102. [closed] `files: ~w(... priv ...)` packs `priv/plts`** — seven megabytes
of Dialyzer PLTs. `mix hex.build` packs what is on disk and does not care about
`.gitignore`. List `priv/sql`, not `priv`.

**103. [closed] A consumer never builds the package — they build *their* project
against it**, and Mix does not fetch a dependency's dev dependencies. Compiling
the unpacked core on its own asks for `credo` and `ex_doc`, which no consumer
has.

**104. [closed] "Four packages versioned together" is a decision, so assert
it.** Reading the core's version and naming every package's tarball with it
fails on a divergence with `mv: rename ...: No such file or directory`, which
says nothing about versions.

## What keeps this document honest

`scripts/docs.sh` resolves every repository path named above, and compares eight
counted claims with what it finds: the nineteen `EhSurveys.Store` callbacks, the
four mocks implementing it, the ten `EhSurveys.Access` actions, the schema
version, and four numbers this document states about itself — how many traps it
holds, and how many carry each of the three tags. The first four are read out of
the tree, and they are the entries most likely to go quietly stale. The last
four compare this document with itself: they catch an entry appended, or
retagged, without touching the sentence that counts it, and prove nothing about
the code.

Two more things are structural rather than counted. **Every entry carries
exactly one tag**, so a new trap cannot arrive unclassified and an old one
cannot lose its tag to a reflow; which tag is *right* is a judgement, and no
script has one. And **every trap number cited anywhere in the tree resolves to
an entry** — `trap 58` in a comment, `` `docs/traps.md` 108 `` after the path —
which is 105, gated.

**Nothing checks that an entry is still true.** Most of them are about somebody
else's tooling — OTP, Hex, PostgreSQL, Dialyzer, ExUnit — and will outlive this
repository. The ones about this tree will not. If an entry sends you somewhere
that no longer exists, the entry is the defect: fix it, or retire the number.
