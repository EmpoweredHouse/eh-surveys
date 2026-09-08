# A reference runner in a second language

The library is Elixir (`docs/adr/0006`). This runner exists for one reason: to
**demonstrate** that the corpus is genuinely executable by an implementation in
another language, rather than asserting it.

It is not a published package, it has no dependencies, and **CI does not run
it** — a suite that can never pass is not a test, and one kept red on purpose in
a build teaches everyone reading that build to expect red. Run it by hand, with
a bare Node installation:

    node --test spec/vectors/runners-js/*.test.mjs

It reads the same files as the Elixir suite — there are no copies — and it is red
for the same reason: nothing is implemented on this side and nothing will be. A
consumer who needs offline operation and writes their own client has this runner
and 83 vectors to prove it correct.
