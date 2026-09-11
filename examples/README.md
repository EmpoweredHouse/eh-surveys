# examples

Five runnable examples, each starting in one command and **executed in CI**.
They are five *loops* around the same pure functions, because that is the claim
the README makes about this library and the only honest way to check it is to
write them.

| | one command | what you need | what it is for |
|---|---|---|---|
| [`plain/`](plain) | `mix demo` | nothing | the smallest loop: author, publish, fill, seal, verify, render |
| [`branching/`](branching) | `mix demo` | nothing | the graph: guards, `unknown`, rerouting, pages, delta-fill |
| [`headless/`](headless) | `mix demo` | PostgreSQL | the JSON API over real HTTP, with a store behind it |
| [`kiosk/`](kiosk) | `mix demo` | PostgreSQL | a supervised device: a session process, a signature, LiveView |
| [`studio/`](studio) | `mix demo` | PostgreSQL | a form built, filled and checked: all fifteen field types, authored over the JSON API |

Run one:

```bash
cd examples/plain && mix demo
```

`scripts/examples.sh` runs all five the same way, and it is what the `examples`
job in CI executes. Each demo checks its own claims as it goes and exits
non-zero when one does not hold, so a green build means somebody typing that
command gets what the directory's README says they will.

## An example is copied, not depended on

Nothing here is published to hex, nothing in `packages/` may depend on it — a
gate reads that rather than trusting it — and an example is allowed to be
deleted. That is the whole reason the LiveView reference implementation lives
here instead of in a package: as an example it carries no version matrix and no
compatibility promise, and it teaches the same thing. `docs/adr/0016` and
`docs/adr/0032`.

So copy the directory, point the dependency at hex instead of a path, and change
everything. The library's frontend contract is data — a render descriptor and a
JSON API, with no markup, no CSS classes and no framework assumptions — and
every line of markup in here is one example's opinion about a form.
