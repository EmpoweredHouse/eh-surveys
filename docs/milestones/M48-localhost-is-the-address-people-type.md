# M48 — `localhost` is the address people type, so the examples accept it

Phase: 8 · Estimate: 1d · Status: done · Depends on: M31 and M37 for the
two endpoints

> Trap 111 has described this since before the session that opened this
> milestone. The user hit it **twice in one session anyway**, which is the
> evidence this file exists to act on: a hazard that is written down and walked
> into by the person holding the documentation is not documented, it is merely
> recorded.

## The defect, measured on 2026-09-13

Both example endpoints bind `127.0.0.1` and both set `url: [host: "127.0.0.1"]`
in `config/config.exs`. Phoenix's `check_origin` defaults to comparing a
socket's `Origin` header against that `:url`, **as a string**, so a page fetched
from `http://localhost:4042` sends an origin the endpoint refuses — even though
it is the same interface on the same machine.

What the reader sees is the worst possible shape of a failure:

    the page renders perfectly          200, full HTML, every control drawn
    the socket is refused               170 failed WebSocket attempts in one visit
    nothing in the browser says why     a bare WebSocket error in the console
    the server says why, quietly        "Could not check origin for Phoenix.Socket
                                         transport. Origin of the request:
                                         http://localhost:4042"

Measured against the running studio on the same server, seconds apart:

    http://localhost:4042    170 socket failures, no control responds
    http://127.0.0.1:4042    clean console, "Open a fill" moves to /fill/<id>

**The READMEs are already correct** — both say to open `http://127.0.0.1`. That
is the point. The instruction is right, it is written down, the trap is written
down, and the natural thing to type is still `localhost`.

## Why this is a code change and not another paragraph

`docs/traps.md` 111 is a good entry and it did not work. It was in the tree
before this session; it was read aloud during this session, by the assistant,
while diagnosing the first occurrence; and the second occurrence happened
anyway, an hour later, to the same person.

`M46` chose documentation over a gate for the mermaid diagrams and that was
right, because nobody was being hurt by it. Here somebody is, twice, and the
fix is one line per example.

## What is settled

**1. Nothing in `packages/` changes.** `docs/adr/0032`. This is two lines of
example configuration.

**2. `check_origin: false` is not the fix.** That disables the check rather
than widening it, and an example is the worst place to demonstrate turning a
protection off — somebody copies an example.

**3. The READMEs keep saying `127.0.0.1`.** They are true, they match what the
endpoints bind, and a reader following them gets a working page. This milestone
removes a punishment for not following them; it does not make the instruction
wrong.

## Definition of done

Written before the code, in a commit touching this file alone.

**1. Both examples accept both spellings.** `check_origin` names
`//127.0.0.1` and `//localhost` in each example's `config/config.exs`, beside
the `url:` it is derived from, so a reader meets the two facts together.

**2. It is demonstrated in a browser, not asserted.** `http://localhost:4041`
and `http://localhost:4042` each open, connect a socket, and move when a
control is used. The failing half is shown first — the measurement above is
what the fix has to overturn — and both halves are recorded here.

**3. `127.0.0.1` still works.** The obvious way to break this is to widen the
list and typo the entry that was already right.

**4. The widening is loopback only, and the comment says so.** Both endpoints
bind `{127, 0, 0, 1}`, so neither is reachable from another machine and the two
spellings are the same interface. A comment beside the line says that, because
the next reader's question is "is this safe" and the answer is in the `http:`
line of a different file.

**5. Trap 111 is amended rather than deleted.** It stops being true of these
examples and stays true of a host that copies an endpoint config without this
line — which is most hosts, since `url:` is the part people copy. It says what
changed, and points at the configuration that fixed it.

**6. All gates green, locally and in CI**: `mix gates` in every package, then
`neutrality.sh`, `core-only.sh`, `conformance.sh`, `tsa.sh`, `examples.sh`,
`guides.sh`, `docs.sh`, `adopt.sh`, `vector-coverage.py --check` and
`adr-index.py --check`; then `gh run list` and `gh run view <id> --json jobs`,
read job by job. Free 4041 and 4042 first, one `lsof` invocation per port —
trap 112.

**7. `/code-review` over the changes, then CodeRabbit over the same range**,
every finding fixed or answered in writing, with
`{"type":"complete","status":"review_completed"}` checked before a result is
recorded.

**8. The plan goes back to carrying no `→ current`.**

## What this milestone deliberately does not do

**Change what the library does about origins.** It owns no HTTP server and no
endpoint. `EhSurveys.Web` is a router a host mounts, and the host's endpoint is
the host's.

**Make the examples reachable from another machine.** The `http:` line still
binds loopback in both. Widening `check_origin` does not widen what listens.

## Decisions taken

**1. The trigger was evidence, not preference.** `M46` chose documentation
over a gate for the mermaid diagrams, and that was right because nobody was
being hurt. The test for flipping to code is whether the written-down hazard is
losing to the thing people actually do. Here it lost twice in one afternoon,
once to somebody who had just been told about it by name — so the rule this
milestone establishes is that **a hazard walked into by somebody holding its
documentation is not documented**.

**2. The widening is on what is accepted, never on what listens.** Both
endpoints still bind `{127, 0, 0, 1}` in `config/runtime.exs`. The two
spellings name one loopback interface, so nothing became reachable that was not
reachable before, and the comment says so where the question will be asked
rather than in a file a reader would have to go looking for.

**3. `check_origin: false` was refused and the refusal is in the code.** It
would have been shorter and it disables the check rather than widening it. An
example is what people copy, so the wrong shape demonstrated here is the wrong
shape in somebody's production endpoint.

**4. Trap 111 is amended, not deleted.** It stops being true of these examples
and stays true of a host that copies `url:` without `check_origin` — which is
most hosts, because `url:` is the part people copy. Deleting it would have
removed the warning from exactly the reader who still needs it.

## What the two reviews found

**Fixed — the comment overstated its own evidence by roughly 180 times.** It
said *"Trap 111 described that for a year"*. The entry went into the tree on
2026-09-11, two days before this change, in a repository whose first commit is
2026-09-07 — checkable with `git log -S'111. A LiveView served on' --
docs/traps.md`. The claim was duplicated in both example configs, and it was
false in the same breath as arguing that written-down hazards are not enough,
which is the class `CLAUDE.md` says no gate can read.

The same comment credited the reading to the wrong person: the entry was read
aloud by the assistant while diagnosing the first occurrence, not by the person
who then hit it again. Both corrected, and the argument is stronger for it —
**two days of documentation losing twice** is a sharper number than an invented
year.

**CodeRabbit: zero findings, on the second attempt.** The first died in
transport — `{"type":"error","errorType":"connection","message":"Connection
failed: WebSocket closed"}` and no completion marker — which is the failure
that looks exactly like a clean review and is why the marker is checked before
a result is recorded. It is worth noting that the defect this range actually
contained was caught by the local review and not by CodeRabbit, and that a
recorded "clean" from the dead first attempt would have shipped it.
