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
    // `kind` names the entry point: a payload goes through the function that
    // enforces §6, a value through the one that encodes §3 and §4.
    const isPayload = v.kind === "payload";
    const encode = await requireModule(
      "./unimplemented/canon.mjs",
      isPayload ? "encodePayload" : "encode",
      "nobody — see docs/adr/0006",
    );
    const value = isPayload ? v.input.payload : v.input.value;

    if (v.expect.error) {
      assert.throws(() => encode(value), undefined, v.expect.reason);
      return;
    }
    assert.equal(encode(value), v.expect.bytes);
    assert.equal(await sha256Hex(v.expect.bytes), v.expect.sha256);
  });
}
