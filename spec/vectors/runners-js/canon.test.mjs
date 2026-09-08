// Executes every canon-v1 vector. Red by design: there is no JavaScript
// implementation and there will not be one. See docs/adr/0006.
import { test } from "node:test";
import assert from "node:assert/strict";
import { load, requireModule, sha256Hex, ROOT } from "./corpus.mjs";

const vectors = load("canon");

test("the corpus is present and non-empty", () => {
  assert.ok(vectors.length > 0, `no canon vectors found under ${ROOT}`);
});

for (const v of vectors) {
  test(`${v.id}: ${v.description}`, async () => {
    const encode = await requireModule("./unimplemented/canon.mjs", "encode", "nobody — see docs/adr/0006");
    const value = v.kind === "value" ? v.input.value : v.input.payload;

    if (v.expect.error) {
      assert.throws(() => encode(value), undefined, v.expect.reason);
      return;
    }
    assert.equal(encode(value), v.expect.bytes);
    assert.equal(await sha256Hex(v.expect.bytes), v.expect.sha256);
  });
}
