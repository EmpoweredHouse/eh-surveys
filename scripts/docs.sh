#!/usr/bin/env bash
# The documentation gate.
#
# `M31` made an example run. `M32` made a guide's code run. `README.md` and
# `LEGAL.md` have nothing to run, and they are the documents whose claims have
# been wrong most often — three milestones in a row found an overstated claim in
# prose, and a reviewer found two of those rather than anything in here.
#
# Two checks, and they were chosen because they are unfoolable and need no
# convention in the prose. A marker syntax that every document had to carry
# would be one more thing to forget.
#
#   1. every repository path a document names exists;
#   2. every count in a fixed set matches what the tree has.
#
# Neither covers a sentence that is simply wrong about what something does, and
# no script will. That is why each document names what keeps it honest, and says
# so plainly where the answer is nothing but a reader.
set -euo pipefail
cd "$(dirname "$0")/.."

python3 scripts/docs-check.py "$@"
