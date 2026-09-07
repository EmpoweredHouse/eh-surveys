// Loads the conformance corpus. This is a reference runner in a second
// language, kept to demonstrate that the corpus is executable outside Elixir.
// See runners-js/README.md and docs/adr/0006.
import { readFileSync, readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const HERE = dirname(fileURLToPath(import.meta.url));
export const ROOT = join(HERE, "..");

export function load(group, version = "v1") {
  const dir = join(ROOT, version, group);
  return readdirSync(dir)
    .filter((f) => f.endsWith(".json"))
    .map((f) => {
      const path = join(dir, f);
      try {
        return JSON.parse(readFileSync(path, "utf8"));
      } catch (e) {
        throw new Error(
          `corpus file could not be decoded: ${path}\n\n${e.message}\n\n` +
            `The fixture format is the lowest common denominator of both ` +
            `runtimes' JSON. See spec/vectors/README.md, ` +
            `"What the corpus cannot carry".`,
        );
      }
    })
    .sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
}

// Resolves an entry point, or fails with a message naming what is missing
// rather than an opaque module-resolution error. The corpus is red on purpose
// until the implementation milestones land, and a red run has to say why.
export async function requireModule(specifier, exportName, milestone) {
  let mod;
  try {
    mod = await import(specifier);
  } catch {
    throw new Error(
      `not implemented: ${specifier} (${exportName})\n\n` +
        `Nothing is implemented on this side and nothing will be: the library ` +
        `is Elixir. This runner exists to show the corpus is executable by a ` +
        `second implementation. Implemented by: ${milestone}.\n\n` +
        `Specification: spec/canon-v1.md, spec/flow-v1.md\n` +
        `Current milestone: IMPLEMENTATION.md`,
    );
  }
  if (typeof mod[exportName] !== "function") {
    throw new Error(`not implemented: ${specifier} exports no ${exportName}()`);
  }
  return mod[exportName];
}

export async function sha256Hex(text) {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
