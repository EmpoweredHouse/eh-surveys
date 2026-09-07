// Executes every flow-v1 vector. Red until M05 (JavaScript) / M13 (parity).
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
  });
}
