# plain — the smallest loop

Author a form in code, publish it, fill it in, seal the record, verify it, and
render it as HTML. One dependency, no database, no server, no process.

```bash
mix demo
```

That is the whole setup. `eh_surveys` has zero runtime dependencies at every
assurance level, so this example's dependency tree is one path.

## What it shows

The same three questions are published **twice** — once at `:plain` and once at
`:sealed` — and filled with the same answers. Then the two records are put side
by side, which is the only honest way to say what a rung of the ladder buys:

| | `:plain` | `:sealed` |
|---|---|---|
| the answer is stored | yes | yes |
| canonical bytes | none | 1092 of them |
| a tagged digest | none | `sha256:…` |
| `Submission.verify/1` | `{:error, :not_sealed}` | `:ok` |

`:plain` is not a broken `:sealed`. It is a level that promises an answer was
stored and promises nothing else, and it says so rather than implying more.

Then the sealed record is rendered to HTML by `Plain.Render`, which reads the
record and **never the definition**. Every label and option label on the page
came out of the payload, because `canon-v1` §6.5.1 puts the text the respondent
saw inside the record. Publish a new version tomorrow with different wording and
this page still shows what was actually answered.

## What it does not show

Branching, sections and delta-fill — `examples/branching`. Persistence, HTTP and
authorisation — `examples/headless`. A supervised device and a signature —
`examples/kiosk`.

## Files

    lib/plain/form.ex     the definition: three questions, three edges, a terminal
    lib/plain.ex          the loop, which is four function calls and a `complete/2`
    lib/plain/render.ex   the record as HTML, in about twenty lines
    demo.exs              what `mix demo` runs
    test/plain_test.exs   the refusals a demo cannot show

## Copy it, do not depend on it

Nothing under `examples/` is published and nothing in `packages/` may depend on
it. Copy the directory into your own project, point the dependency at hex, and
change everything. `docs/adr/0032`.
