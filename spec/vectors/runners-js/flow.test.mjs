// Executes every flow-v1 vector. Red by design: there is no JavaScript
// implementation and there will not be one. See docs/adr/0006.
import { test } from "node:test";
import assert from "node:assert/strict";
import { load, requireModule, ROOT } from "./corpus.mjs";

const vectors = load("flow");

test("the corpus is present and non-empty", () => {
  assert.ok(vectors.length > 0, `no flow vectors found under ${ROOT}`);
});

for (const v of vectors) {
  test(`${v.id}: ${v.description}`, async () => {
    const traverse = await requireModule("./unimplemented/flow.mjs", "traverse", "nobody — see docs/adr/0006");
    const { definition, answers, outcomes } = v.input;

    if (v.expect.error) {
      assert.throws(() => traverse(definition, answers, outcomes), undefined, v.expect.reason);
      return;
    }
    const got = traverse(definition, answers, outcomes);
    assert.deepEqual(got.path, v.expect.path);
    assert.equal(got.terminal, v.expect.terminal);

    // expect.answers is the pruned answer set (flow-v1 §6.4.2), and it is the
    // whole point of the vector that carries it.
    if (v.expect.answers !== undefined) {
      assert.deepEqual(got.answers, v.expect.answers);
    }
  });
}
